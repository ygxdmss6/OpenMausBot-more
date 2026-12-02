#!/usr/bin/env python3
"""
OpenMausBot 本机 Mac 桌面只读实时投屏伴侣（零第三方依赖）
--------------------------------------------------------
用途：在不改动 /Applications/OpenMausBot.app 的前提下，为手机端 OpenMausBot
      提供安全的「这台 Mac」实时桌面画面只读接口（GET /api/host-screen）。

安全设计：
  - 仅提供只读屏幕画面（不暴露任何鼠标点击、键盘输入或系统命令接口）；
  - 强制要求 Bearer Token 鉴权（未指定 --token 时自动在本地生成并持久化 32 字节高熵口令）；
  - 内置 650ms 帧缓存与单飞行锁，无人查看时 0% CPU 占用。

用法：
  python3 scripts/mac_screen_bridge.py
  python3 scripts/mac_screen_bridge.py --port 8801 --token <自定义口令>
"""

import argparse
import base64
import hmac
import json
import os
import platform
import secrets
import socket
import subprocess
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import List, Optional
from urllib.parse import parse_qs, urlparse


class ScreenCaptureEngine:
    def __init__(self, cache_ttl_sec: float = 0.65):
        self._lock = threading.Lock()
        self._cache_ttl = cache_ttl_sec
        self._last_at = 0.0
        self._last_key = None
        self._last_jpeg = None

    def capture_jpeg(self, max_width: int = 1280, quality: int = 68):
        max_width = max(480, min(int(max_width), 2560))
        quality = max(35, min(int(quality), 92))
        now = time.time()
        key = (max_width, quality)

        with self._lock:
            if (
                self._last_jpeg is not None
                and self._last_key == key
                and (now - self._last_at) < self._cache_ttl
            ):
                return self._last_jpeg, int(self._last_at * 1000)

            fd_raw, raw_path = tempfile.mkstemp(prefix="omb_screen_", suffix=".jpg")
            os.close(fd_raw)
            fd_out, out_path = tempfile.mkstemp(prefix="omb_screen_out_", suffix=".jpg")
            os.close(fd_out)
            try:
                cap = subprocess.run(
                    ["/usr/sbin/screencapture", "-x", "-t", "jpg", raw_path],
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    timeout=8,
                )
                if cap.returncode != 0 or not os.path.exists(raw_path) or os.path.getsize(raw_path) == 0:
                    err = cap.stderr.decode("utf-8", "replace").strip()
                    raise PermissionError(
                        "macOS 未授予屏幕录制权限：请在「系统设置 → 隐私与安全性 → 录屏与系统录音」勾选当前终端并重启此脚本"
                        + (f"（{err}）" if err else "")
                    )

                # 使用 macOS 原生 sips 缩放并控制 JPEG 体积，保证手机端毫秒级流畅加载
                resized = subprocess.run(
                    [
                        "/usr/bin/sips",
                        "-Z",
                        str(max_width),
                        "-s",
                        "format",
                        "jpeg",
                        "-s",
                        "formatOptions",
                        str(quality),
                        raw_path,
                        "--out",
                        out_path,
                    ],
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    timeout=8,
                )
                final_path = out_path if (resized.returncode == 0 and os.path.exists(out_path) and os.path.getsize(out_path) > 0) else raw_path
                with open(final_path, "rb") as fh:
                    jpeg_bytes = fh.read()

                self._last_at = time.time()
                self._last_key = key
                self._last_jpeg = jpeg_bytes
                return jpeg_bytes, int(self._last_at * 1000)
            finally:
                for p in (raw_path, out_path):
                    try:
                        if os.path.exists(p):
                            os.remove(p)
                    except OSError:
                        pass


def load_or_create_token(explicit_token: Optional[str]) -> str:
    if explicit_token and explicit_token.strip():
        return explicit_token.strip()
    env_token = os.environ.get("OMB_SCREEN_BRIDGE_TOKEN", "").strip()
    if env_token:
        return env_token
    token_dir = os.path.expanduser("~/Library/Application Support/openmausbot-screen-bridge")
    os.makedirs(token_dir, mode=0o700, exist_ok=True)
    token_file = os.path.join(token_dir, "token")
    if os.path.exists(token_file):
        existing = open(token_file, "r", encoding="utf-8").read().strip()
        if len(existing) >= 16:
            return existing
    fresh = secrets.token_urlsafe(24)
    fd = os.open(token_file, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        fh.write(fresh + "\n")
    return fresh


def local_lan_ips() -> List[str]:
    ips = []
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        if ip and not ip.startswith("127."):
            ips.append(ip)
    except OSError:
        pass
    return ips


def make_handler(expected_token: str, engine: ScreenCaptureEngine):
    host_name = socket.gethostname()

    class BridgeHandler(BaseHTTPRequestHandler):
        def log_message(self, fmt, *args):
            # 保持终端清爽，仅输出错误
            pass

        def _send_json(self, code: int, payload: dict):
            raw = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Cache-Control", "private, no-store")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)

        def _authorized(self) -> bool:
            auth = self.headers.get("Authorization", "")
            if auth.startswith("Bearer "):
                candidate = auth[7:].strip()
                if hmac.compare_digest(candidate, expected_token):
                    return True
            return False

        def do_GET(self):
            parsed = urlparse(self.path)
            path = parsed.path.rstrip("/") or "/"
            qs = parse_qs(parsed.query)

            if path == "/api/host-screen/health":
                if not self._authorized():
                    self._send_json(401, {"error": "unauthorized: invalid or missing Bearer token"})
                    return
                self._send_json(
                    200,
                    {
                        "ok": True,
                        "host": host_name,
                        "platform": platform.system().lower(),
                        "mode": "read-only",
                    },
                )
                return

            if path == "/api/host-screen":
                if not self._authorized():
                    self._send_json(401, {"error": "unauthorized: invalid or missing Bearer token"})
                    return
                try:
                    max_width = int(qs.get("maxWidth", ["1280"])[0])
                except ValueError:
                    max_width = 1280
                try:
                    quality = int(qs.get("quality", ["68"])[0])
                except ValueError:
                    quality = 68
                fmt = qs.get("format", ["json"])[0].lower()

                try:
                    jpeg_bytes, at_ms = engine.capture_jpeg(max_width=max_width, quality=quality)
                except PermissionError as exc:
                    self._send_json(403, {"error": str(exc)})
                    return
                except Exception as exc:
                    self._send_json(500, {"error": f"屏幕采集失败：{exc}"})
                    return

                if fmt == "jpeg" or fmt == "jpg" or fmt == "raw":
                    self.send_response(200)
                    self.send_header("Content-Type", "image/jpeg")
                    self.send_header("Cache-Control", "private, no-store")
                    self.send_header("Content-Length", str(len(jpeg_bytes)))
                    self.end_headers()
                    self.wfile.write(jpeg_bytes)
                else:
                    self._send_json(
                        200,
                        {
                            "png": base64.b64encode(jpeg_bytes).decode("ascii"),
                            "mime": "image/jpeg",
                            "at": at_ms,
                            "host": host_name,
                        },
                    )
                return

            self._send_json(404, {"error": "not found"})

    return BridgeHandler


def main():
    parser = argparse.ArgumentParser(description="OpenMausBot Mac 只读桌面投屏伴侣")
    parser.add_argument("--host", default="0.0.0.0", help="监听地址（默认 0.0.0.0）")
    parser.add_argument("--port", type=int, default=8801, help="监听端口（默认 8801）")
    parser.add_argument("--token", default=None, help="鉴权口令（不填则自动生成并保存）")
    args = parser.parse_args()

    token = load_or_create_token(args.token)
    engine = ScreenCaptureEngine()
    server = ThreadingHTTPServer((args.host, args.port), make_handler(token, engine))

    ips = local_lan_ips()
    print("=" * 60)
    print(" OpenMausBot Mac 桌面只读投屏伴侣已启动")
    print("=" * 60)
    print(f" 监听地址 : http://{args.host}:{args.port}")
    for ip in ips:
        print(f" 局域网地址: http://{ip}:{args.port}")
    print(f" 鉴权口令 : {token}")
    print("")
    print(" 使用方式：打开手机端 OpenMausBot → 点右上角电脑图标 → 投屏设置")
    print("          填入上方地址与口令即可实时查看这台 Mac 的工作桌面。")
    print(" 首次使用若提示无权限，请在「系统设置 → 隐私与安全性 → 录屏与系统录音」")
    print("          勾选「终端」并重启本窗口。")
    print(" 按 Ctrl+C 即可随时停止。")
    print("=" * 60, flush=True)

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\n已停止 Mac 桌面投屏伴侣。")
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
