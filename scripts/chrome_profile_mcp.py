#!/usr/bin/env python3
"""
OpenMausBot 真实 Google Chrome 资料驻留 MCP 伴侣（纯 Python 标准库，零第三方依赖）
--------------------------------------------------------------------------------
用途：
  为只需要在浏览器中工作的 Bot 提供「专属真实 Chrome 资料窗口」与 CDP 协议操控能力。
  所有点击、输入、滚动、读取与截屏均通过 Chrome DevTools Protocol (CDP) 在协议层完成：
    - 0 占用系统物理鼠标指针；
    - 0 抢占 macOS/桌面键盘输入焦点；
    - 窗口被其他软件遮挡时仍可稳定后台运行，多个 Bot 可 100% 并发操控各自的 Chrome 资料；
    - 窗口本身保持正常可见，随时方便你在桌面人工登录账号或接管验证。

安全设计：
  - CDP 调试端口强制仅监听 127.0.0.1 本机回环；
  - 独立 --user-data-dir 隔离存放，绝不修改或锁死日常主 Chrome 目录；
  - 绝不包含任何绕过人机验证（CAPTCHA）逻辑，遇到验证时可提示人工在窗口中完成。

用法：
  python3 scripts/chrome_profile_mcp.py --slot work --port 9321 --label "工作 Chrome"
"""

import argparse
import base64
import hashlib
import json
import os
import platform
import re
import socket
import struct
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from typing import Any, Dict, List, Optional, Tuple


DEFAULT_HOME_ROOT = os.path.expanduser("~/Library/Application Support/openmausbot-chrome-homes")
PROTOCOL_VERSION = "2024-11-05"


def find_chrome_binary() -> str:
    env_bin = os.environ.get("OMB_CHROME_BINARY", "").strip()
    if env_bin and os.path.isfile(env_bin) and os.access(env_bin, os.X_OK):
        return env_bin
    system = platform.system().lower()
    candidates = []
    if system == "darwin":
        candidates = [
            "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
            "/Applications/Google Chrome Canary.app/Contents/MacOS/Google Chrome Canary",
            "/Applications/Chromium.app/Contents/MacOS/Chromium",
            os.path.expanduser("~/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"),
        ]
    elif system == "linux":
        candidates = [
            "/usr/bin/google-chrome",
            "/usr/bin/google-chrome-stable",
            "/usr/bin/chromium",
            "/usr/bin/chromium-browser",
        ]
    for path in candidates:
        if os.path.isfile(path) and os.access(path, os.X_OK):
            return path
    raise FileNotFoundError("未在本机找到 Google Chrome，请先安装 Google Chrome 或通过 OMB_CHROME_BINARY 指定路径。")


def sanitize_slot_id(raw: str) -> str:
    cleaned = re.sub(r"[^a-zA-Z0-9_-]+", "_", raw.strip().lower()).strip("_-")
    if not cleaned:
        return "default"
    if not cleaned[0].isalnum():
        cleaned = "s" + cleaned
    return cleaned[:20]


class SimpleCDPWebSocket:
    """纯 Python 标准库 RFC 6455 客户端 WebSocket，专用于 127.0.0.1 CDP 通信。"""

    def __init__(self, ws_url: str, timeout: float = 15.0):
        parsed = urllib.parse.urlparse(ws_url)
        host = parsed.hostname or "127.0.0.1"
        port = parsed.port or 80
        path = parsed.path or "/"
        if parsed.query:
            path = f"{path}?{parsed.query}"

        self.sock = socket.create_connection((host, port), timeout=timeout)
        self.sock.settimeout(timeout)
        self._buf = bytearray()
        self._next_id = 1

        key = base64.b64encode(os.urandom(16)).decode("ascii")
        handshake = (
            f"GET {path} HTTP/1.1\r\n"
            f"Host: {host}:{port}\r\n"
            f"Upgrade: websocket\r\n"
            f"Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            f"Sec-WebSocket-Version: 13\r\n\r\n"
        ).encode("ascii")
        self.sock.sendall(handshake)

        header_bytes = self._read_until(b"\r\n\r\n")
        first_line = header_bytes.split(b"\r\n", 1)[0].decode("ascii", "replace")
        if "101" not in first_line:
            self.close()
            raise RuntimeError(f"CDP WebSocket 握手失败: {first_line}")

        expected_accept = base64.b64encode(
            hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode("ascii")).digest()
        ).decode("ascii")
        if expected_accept.encode("ascii") not in header_bytes:
            self.close()
            raise RuntimeError("CDP WebSocket Sec-WebSocket-Accept 校验失败")

    def close(self) -> None:
        try:
            self.sock.close()
        except OSError:
            pass

    def _read_exact(self, n: int) -> bytes:
        while len(self._buf) < n:
            chunk = self.sock.recv(max(4096, n - len(self._buf)))
            if not chunk:
                raise ConnectionError("CDP WebSocket 连接已关闭")
            self._buf.extend(chunk)
        out = bytes(self._buf[:n])
        del self._buf[:n]
        return out

    def _read_until(self, marker: bytes) -> bytes:
        while True:
            idx = self._buf.find(marker)
            if idx != -1:
                end = idx + len(marker)
                out = bytes(self._buf[:end])
                del self._buf[:end]
                return out
            chunk = self.sock.recv(4096)
            if not chunk:
                raise ConnectionError("CDP WebSocket 握手阶段连接中断")
            self._buf.extend(chunk)

    def _send_frame(self, opcode: int, payload: bytes) -> None:
        header = bytearray([0x80 | (opcode & 0x0F)])
        length = len(payload)
        if length < 126:
            header.append(0x80 | length)
        elif length < 65536:
            header.append(0x80 | 126)
            header.extend(struct.pack("!H", length))
        else:
            header.append(0x80 | 127)
            header.extend(struct.pack("!Q", length))
        mask = os.urandom(4)
        header.extend(mask)
        masked = bytes(b ^ mask[i & 3] for i, b in enumerate(payload))
        self.sock.sendall(bytes(header) + masked)

    def _recv_message(self) -> str:
        fragments: List[bytes] = []
        while True:
            b1, b2 = self._read_exact(2)
            fin = (b1 & 0x80) != 0
            opcode = b1 & 0x0F
            masked = (b2 & 0x80) != 0
            length = b2 & 0x7F
            if length == 126:
                length = struct.unpack("!H", self._read_exact(2))[0]
            elif length == 127:
                length = struct.unpack("!Q", self._read_exact(8))[0]
            mask_key = self._read_exact(4) if masked else None
            payload = self._read_exact(length)
            if mask_key:
                payload = bytes(b ^ mask_key[i & 3] for i, b in enumerate(payload))

            if opcode == 0x8:  # close
                raise ConnectionError("CDP 对端主动关闭连接")
            if opcode == 0x9:  # ping
                self._send_frame(0xA, payload)
                continue
            if opcode == 0xA:  # pong
                continue
            if opcode in (0x0, 0x1, 0x2):
                fragments.append(payload)
                if fin:
                    return b"".join(fragments).decode("utf-8", "replace")

    def call(self, method: str, params: Optional[Dict[str, Any]] = None, timeout: float = 20.0) -> Dict[str, Any]:
        req_id = self._next_id
        self._next_id += 1
        body = json.dumps({"id": req_id, "method": method, "params": params or {}}).encode("utf-8")
        self.sock.settimeout(timeout)
        self._send_frame(0x1, body)
        deadline = time.time() + timeout
        while True:
            remaining = deadline - time.time()
            if remaining <= 0:
                raise TimeoutError(f"CDP 调用 {method} 超时")
            self.sock.settimeout(max(0.5, remaining))
            raw = self._recv_message()
            msg = json.loads(raw)
            if msg.get("id") == req_id:
                if "error" in msg:
                    err = msg["error"]
                    raise RuntimeError(f"CDP {method} 失败: {err.get('message', err)}")
                return msg.get("result") or {}


SNAPSHOT_JS = r"""
(() => {
  const MAX_REFS = 90;
  const refs = {};
  const lines = [];
  let idx = 1;

  function isVisible(el) {
    const st = window.getComputedStyle(el);
    if (!st || st.display === 'none' || st.visibility === 'hidden' || parseFloat(st.opacity) === 0) return false;
    const rect = el.getBoundingClientRect();
    return rect.width >= 4 && rect.height >= 4;
  }

  function cleanText(s, maxLen = 80) {
    return String(s || '').replace(/\s+/g, ' ').trim().slice(0, maxLen);
  }

  const selector = [
    'a[href]', 'button', 'input', 'textarea', 'select',
    '[role="button"]', '[role="link"]', '[role="textbox"]',
    '[role="menuitem"]', '[role="tab"]', '[role="checkbox"]',
    '[contenteditable="true"]'
  ].join(',');

  const nodes = Array.from(document.querySelectorAll(selector));
  for (const el of nodes) {
    if (idx > MAX_REFS) break;
    if (!isVisible(el)) continue;
    const rect = el.getBoundingClientRect();
    const tag = el.tagName.toLowerCase();
    const role = el.getAttribute('role') || (tag === 'a' ? 'link' : tag === 'button' ? 'button' : tag);
    const type = el.getAttribute('type') || '';
    const label = cleanText(
      el.getAttribute('aria-label') ||
      el.getAttribute('placeholder') ||
      el.getAttribute('title') ||
      el.innerText ||
      el.value ||
      ''
    );
    const refId = 'e' + idx;
    idx += 1;
    el.setAttribute('data-omb-ref', refId);
    refs[refId] = {
      x: Math.round(rect.left + rect.width / 2),
      y: Math.round(rect.top + rect.height / 2),
      tag,
      role,
      label
    };
    const typePart = type ? `[${type}]` : '';
    const disabledPart = el.disabled ? ' (disabled)' : '';
    lines.push(`@${refId} <${role}${typePart}> ${label || '(无文字)'}${disabledPart}`);
  }

  window.__OMB_REFS__ = refs;
  const bodyText = cleanText(document.body ? document.body.innerText : '', 2800);
  return {
    title: document.title || '',
    url: location.href || '',
    interactiveCount: lines.length,
    elements: lines,
    textExcerpt: bodyText
  };
})()
"""


class ChromeHomeController:
    """管理单个隔离 Chrome 资料槽（可见独立窗口 + 仅 127.0.0.1 CDP 静默协议操作）。"""

    def __init__(self, slot_id: str, port: int, label: str, user_data_dir: Optional[str] = None, start_url: str = "about:blank"):
        self.slot_id = sanitize_slot_id(slot_id)
        self.port = int(port)
        self.label = label.strip() or self.slot_id
        self.user_data_dir = os.path.abspath(
            os.path.expanduser(user_data_dir) if user_data_dir else os.path.join(DEFAULT_HOME_ROOT, self.slot_id)
        )
        self.start_url = start_url
        self.active_target_id: Optional[str] = None

    @property
    def http_base(self) -> str:
        return f"http://127.0.0.1:{self.port}"

    def _http_json(self, path: str, method: str = "GET", timeout: float = 4.0) -> Any:
        req = urllib.request.Request(f"{self.http_base}{path}", method=method)
        # 严格绕过本机可能存在的 HTTP 代理访问 127.0.0.1
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        with opener.open(req, timeout=timeout) as resp:
            raw = resp.read().decode("utf-8", "replace")
            return json.loads(raw) if raw.strip() else {}

    def is_running(self) -> bool:
        try:
            ver = self._http_json("/json/version", timeout=1.5)
            return isinstance(ver, dict) and bool(ver.get("webSocketDebuggerUrl"))
        except Exception:
            return False

    def ensure_launched(self) -> Dict[str, Any]:
        if self.is_running():
            return self._http_json("/json/version", timeout=2.0)

        chrome_bin = find_chrome_binary()
        os.makedirs(self.user_data_dir, mode=0o700, exist_ok=True)
        cmd = [
            chrome_bin,
            f"--user-data-dir={self.user_data_dir}",
            f"--remote-debugging-port={self.port}",
            "--remote-debugging-address=127.0.0.1",
            "--no-first-run",
            "--no-default-browser-check",
            "--window-size=1280,860",
            "--disable-background-timer-throttling",
            "--disable-backgrounding-occluded-windows",
            "--disable-renderer-backgrounding",
            self.start_url,
        ]
        subprocess.Popen(
            cmd,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        for _ in range(40):
            time.sleep(0.25)
            if self.is_running():
                return self._http_json("/json/version", timeout=2.0)
        raise RuntimeError(f"等待专属 Chrome 资料窗口（端口 {self.port}）启动超时，请检查端口是否被占用。")

    def list_tabs(self) -> List[Dict[str, Any]]:
        self.ensure_launched()
        items = self._http_json("/json/list", timeout=4.0)
        pages = [t for t in items if isinstance(t, dict) and t.get("type") == "page" and t.get("webSocketDebuggerUrl")]
        if not pages:
            created = self._http_json(f"/json/new?{urllib.parse.quote(self.start_url, safe='')}", method="PUT", timeout=4.0)
            if isinstance(created, dict) and created.get("webSocketDebuggerUrl"):
                pages = [created]
        return pages

    def pick_tab(self, tab_id: Optional[str] = None) -> Dict[str, Any]:
        pages = self.list_tabs()
        if not pages:
            raise RuntimeError("该专属 Chrome 窗口中暂无可用标签页。")
        want = tab_id or self.active_target_id
        if want:
            for p in pages:
                if p.get("id") == want:
                    self.active_target_id = p["id"]
                    return p
        self.active_target_id = pages[0]["id"]
        return pages[0]

    def _with_cdp(self, fn, tab_id: Optional[str] = None):
        tab = self.pick_tab(tab_id=tab_id)
        ws = SimpleCDPWebSocket(tab["webSocketDebuggerUrl"], timeout=20.0)
        try:
            return fn(ws, tab)
        finally:
            ws.close()

    def status(self) -> Dict[str, Any]:
        running = self.is_running()
        tabs = self.list_tabs() if running else []
        return {
            "slot": self.slot_id,
            "label": self.label,
            "port": self.port,
            "userDataDir": self.user_data_dir,
            "running": running,
            "activeTabId": self.active_target_id or (tabs[0]["id"] if tabs else None),
            "tabs": [
                {"id": t.get("id"), "title": t.get("title", ""), "url": t.get("url", "")}
                for t in tabs
            ],
        }

    def open_url(self, url: str, new_tab: bool = False, wait_sec: float = 1.6) -> Dict[str, Any]:
        target_url = url.strip()
        if not target_url:
            raise ValueError("url 不能为空")
        if not re.match(r"^(?:[a-zA-Z][a-zA-Z0-9+.-]*://|about:|data:|chrome:|file:)", target_url):
            target_url = "https://" + target_url
        self.ensure_launched()

        if new_tab:
            created = self._http_json(f"/json/new?{urllib.parse.quote(target_url, safe='')}", method="PUT", timeout=5.0)
            if isinstance(created, dict) and created.get("id"):
                self.active_target_id = created["id"]
            time.sleep(min(max(wait_sec, 0.3), 8.0))
            return self.snapshot()

        def run(ws: SimpleCDPWebSocket, _tab: Dict[str, Any]):
            ws.call("Page.enable")
            ws.call("Page.navigate", {"url": target_url})
            time.sleep(min(max(wait_sec, 0.3), 8.0))
            return self._eval_snapshot(ws)

        return self._with_cdp(run)

    def _eval_snapshot(self, ws: SimpleCDPWebSocket) -> Dict[str, Any]:
        ws.call("Runtime.enable")
        res = ws.call("Runtime.evaluate", {"expression": SNAPSHOT_JS, "returnByValue": True})
        val = (res.get("result") or {}).get("value")
        return val if isinstance(val, dict) else {"title": "", "url": "", "elements": [], "textExcerpt": ""}

    def snapshot(self, tab_id: Optional[str] = None) -> Dict[str, Any]:
        return self._with_cdp(lambda ws, _tab: self._eval_snapshot(ws), tab_id=tab_id)

    def _resolve_element_coords(self, ws: SimpleCDPWebSocket, ref: Optional[str], selector: Optional[str]) -> Tuple[float, float, str]:
        ws.call("Runtime.enable")
        if ref:
            clean_ref = ref.lstrip("@").strip()
            js = f"""(() => {{
              const el = document.querySelector('[data-omb-ref="{clean_ref}"]');
              if (!el) return null;
              el.scrollIntoView({{ block: 'center', inline: 'center' }});
              const r = el.getBoundingClientRect();
              return {{ x: r.left + r.width / 2, y: r.top + r.height / 2, desc: el.tagName }};
            }})()"""
        elif selector:
            sel_json = json.dumps(selector)
            js = f"""(() => {{
              const el = document.querySelector({sel_json});
              if (!el) return null;
              el.scrollIntoView({{ block: 'center', inline: 'center' }});
              const r = el.getBoundingClientRect();
              return {{ x: r.left + r.width / 2, y: r.top + r.height / 2, desc: el.tagName }};
            }})()"""
        else:
            raise ValueError("必须提供 ref、selector 或 x/y 坐标之一")

        res = ws.call("Runtime.evaluate", {"expression": js, "returnByValue": True})
        val = (res.get("result") or {}).get("value")
        if not isinstance(val, dict):
            raise RuntimeError(f"未找到目标元素（ref={ref}, selector={selector}），请先调用 chrome_snapshot 刷新编号。")
        return float(val["x"]), float(val["y"]), str(val.get("desc", ""))

    def click(self, ref: Optional[str] = None, selector: Optional[str] = None, x: Optional[float] = None, y: Optional[float] = None, double_click: bool = False) -> Dict[str, Any]:
        def run(ws: SimpleCDPWebSocket, _tab: Dict[str, Any]):
            if x is not None and y is not None:
                cx, cy, desc = float(x), float(y), "point"
            else:
                cx, cy, desc = self._resolve_element_coords(ws, ref, selector)
            clicks = 2 if double_click else 1
            ws.call("Input.dispatchMouseEvent", {"type": "mouseMoved", "x": cx, "y": cy})
            ws.call("Input.dispatchMouseEvent", {"type": "mousePressed", "x": cx, "y": cy, "button": "left", "clickCount": clicks})
            ws.call("Input.dispatchMouseEvent", {"type": "mouseReleased", "x": cx, "y": cy, "button": "left", "clickCount": clicks})
            time.sleep(0.45)
            snap = self._eval_snapshot(ws)
            snap["clicked"] = {"x": round(cx, 1), "y": round(cy, 1), "target": desc}
            return snap

        return self._with_cdp(run)

    def type_text(self, text: str, ref: Optional[str] = None, selector: Optional[str] = None, clear_first: bool = False, press_enter: bool = False) -> Dict[str, Any]:
        def run(ws: SimpleCDPWebSocket, _tab: Dict[str, Any]):
            if ref or selector:
                cx, cy, _ = self._resolve_element_coords(ws, ref, selector)
                ws.call("Input.dispatchMouseEvent", {"type": "mousePressed", "x": cx, "y": cy, "button": "left", "clickCount": 1})
                ws.call("Input.dispatchMouseEvent", {"type": "mouseReleased", "x": cx, "y": cy, "button": "left", "clickCount": 1})
                if clear_first:
                    if ref:
                        clean_ref = ref.lstrip("@").strip()
                        clear_js = f"(() => {{ const el = document.querySelector('[data-omb-ref=\"{clean_ref}\"]'); if (el && 'value' in el) {{ el.value=''; el.dispatchEvent(new Event('input', {{bubbles:true}})); }} }})()"
                    else:
                        clear_js = f"(() => {{ const el = document.querySelector({json.dumps(selector)}); if (el && 'value' in el) {{ el.value=''; el.dispatchEvent(new Event('input', {{bubbles:true}})); }} }})()"
                    ws.call("Runtime.evaluate", {"expression": clear_js})
            ws.call("Input.insertText", {"text": text})
            if press_enter:
                ws.call("Input.dispatchKeyEvent", {"type": "keyDown", "key": "Enter", "code": "Enter", "windowsVirtualKeyCode": 13})
                ws.call("Input.dispatchKeyEvent", {"type": "keyUp", "key": "Enter", "code": "Enter", "windowsVirtualKeyCode": 13})
            time.sleep(0.35)
            return self._eval_snapshot(ws)

        return self._with_cdp(run)

    def press_key(self, key: str) -> Dict[str, Any]:
        key_codes = {
            "Enter": ("Enter", 13),
            "Escape": ("Escape", 27),
            "Tab": ("Tab", 9),
            "Backspace": ("Backspace", 8),
            "ArrowDown": ("ArrowDown", 40),
            "ArrowUp": ("ArrowUp", 38),
            "ArrowLeft": ("ArrowLeft", 37),
            "ArrowRight": ("ArrowRight", 39),
            "PageDown": ("PageDown", 34),
            "PageUp": ("PageUp", 33),
            "Space": ("Space", 32),
        }
        code, vk = key_codes.get(key, (key, 0))

        def run(ws: SimpleCDPWebSocket, _tab: Dict[str, Any]):
            ws.call("Input.dispatchKeyEvent", {"type": "keyDown", "key": key, "code": code, "windowsVirtualKeyCode": vk})
            ws.call("Input.dispatchKeyEvent", {"type": "keyUp", "key": key, "code": code, "windowsVirtualKeyCode": vk})
            time.sleep(0.25)
            return {"ok": True, "key": key}

        return self._with_cdp(run)

    def scroll(self, delta_y: float = 520.0, delta_x: float = 0.0) -> Dict[str, Any]:
        def run(ws: SimpleCDPWebSocket, _tab: Dict[str, Any]):
            ws.call("Runtime.enable")
            ws.call("Runtime.evaluate", {"expression": f"window.scrollBy({float(delta_x)}, {float(delta_y)})"})
            time.sleep(0.25)
            return self._eval_snapshot(ws)

        return self._with_cdp(run)

    def read_text(self, selector: Optional[str] = None, max_chars: int = 8000) -> Dict[str, Any]:
        limit = max(500, min(int(max_chars), 30000))

        def run(ws: SimpleCDPWebSocket, _tab: Dict[str, Any]):
            ws.call("Runtime.enable")
            if selector:
                js = f"(() => {{ const el = document.querySelector({json.dumps(selector)}); return {{ title: document.title, url: location.href, text: (el ? el.innerText : '').slice(0, {limit}) }}; }})()"
            else:
                js = f"(() => ({{ title: document.title, url: location.href, text: (document.body ? document.body.innerText : '').slice(0, {limit}) }}))()"
            res = ws.call("Runtime.evaluate", {"expression": js, "returnByValue": True})
            val = (res.get("result") or {}).get("value")
            return val if isinstance(val, dict) else {"text": ""}

        return self._with_cdp(run)

    def eval_js(self, expression: str) -> Dict[str, Any]:
        def run(ws: SimpleCDPWebSocket, _tab: Dict[str, Any]):
            ws.call("Runtime.enable")
            res = ws.call("Runtime.evaluate", {"expression": expression, "returnByValue": True, "awaitPromise": True})
            if "exceptionDetails" in res:
                return {"ok": False, "exception": res["exceptionDetails"]}
            return {"ok": True, "value": (res.get("result") or {}).get("value")}

        return self._with_cdp(run)

    def screenshot_jpeg(self, quality: int = 72) -> Tuple[str, str]:
        q = max(35, min(int(quality), 92))

        def run(ws: SimpleCDPWebSocket, tab: Dict[str, Any]):
            ws.call("Page.enable")
            res = ws.call("Page.captureScreenshot", {"format": "jpeg", "quality": q})
            b64 = res.get("data") or ""
            return b64, f"{tab.get('title', '')} ({tab.get('url', '')})"

        return self._with_cdp(run)

    def switch_or_manage_tab(self, action: str, tab_id: Optional[str] = None, url: Optional[str] = None) -> Dict[str, Any]:
        self.ensure_launched()
        if action == "list":
            return self.status()
        if action == "new":
            return self.open_url(url or "about:blank", new_tab=True, wait_sec=0.8)
        if action == "activate":
            if not tab_id:
                raise ValueError("activate 需要提供 tab_id")
            self._http_json(f"/json/activate/{urllib.parse.quote(tab_id, safe='')}", timeout=4.0)
            self.active_target_id = tab_id
            return self.snapshot(tab_id=tab_id)
        if action == "close":
            target = tab_id or self.active_target_id
            if not target:
                raise ValueError("close 需要提供 tab_id")
            self._http_json(f"/json/close/{urllib.parse.quote(target, safe='')}", timeout=4.0)
            if self.active_target_id == target:
                self.active_target_id = None
            return self.status()
        raise ValueError(f"不支持的 tab action: {action}")

    def bring_to_front(self) -> Dict[str, Any]:
        def run(ws: SimpleCDPWebSocket, tab: Dict[str, Any]):
            ws.call("Page.bringToFront")
            return {"ok": True, "message": f"已将专属 Chrome 资料窗口「{self.label}」置前，方便人工接管操作。", "url": tab.get("url", "")}

        return self._with_cdp(run)


def build_tool_definitions(label: str, slot: str) -> List[Dict[str, Any]]:
    prefix = f"【专属 Chrome 资料「{label}」({slot}) · 零抢物理鼠标】"
    return [
        {
            "name": "chrome_status",
            "description": f"{prefix} 查看并唤醒当前 Bot 专属的真实 Chrome 资料窗口，列出全部标签页与当前地址（完全不碰物理鼠标）。",
            "inputSchema": {"type": "object", "properties": {}},
        },
        {
            "name": "chrome_open",
            "description": f"{prefix} 在专属 Chrome 窗口中打开网页并返回可交互元素快照（@e1/@e2 编号）。",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "url": {"type": "string", "description": "要打开的网址"},
                    "new_tab": {"type": "boolean", "description": "是否在新标签页打开（默认 false）"},
                    "wait_sec": {"type": "number", "description": "加载等待秒数（默认 1.6）"},
                },
                "required": ["url"],
            },
        },
        {
            "name": "chrome_snapshot",
            "description": f"{prefix} 获取当前网页的轻量 DOM 可交互元素树（含 @e1/@e2 编号）与页面文本摘要。",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "tab_id": {"type": "string", "description": "可选，指定标签页 ID"},
                },
            },
        },
        {
            "name": "chrome_click",
            "description": f"{prefix} 通过 CDP 协议静默点击元素（支持 @eN 编号、CSS 选择器或坐标），绝不移动物理鼠标。",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "ref": {"type": "string", "description": "chrome_snapshot 返回的 @eN 编号"},
                    "selector": {"type": "string", "description": "CSS 选择器"},
                    "x": {"type": "number", "description": "可选页面 X 坐标"},
                    "y": {"type": "number", "description": "可选页面 Y 坐标"},
                    "double_click": {"type": "boolean", "description": "是否双击"},
                },
            },
        },
        {
            "name": "chrome_type",
            "description": f"{prefix} 通过 CDP 协议向输入框静默键入文本（原生支持中文），绝不抢占系统键盘焦点。",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "text": {"type": "string", "description": "要输入的文本"},
                    "ref": {"type": "string", "description": "目标输入框的 @eN 编号"},
                    "selector": {"type": "string", "description": "目标输入框的 CSS 选择器"},
                    "clear_first": {"type": "boolean", "description": "输入前是否先清空原值"},
                    "press_enter": {"type": "boolean", "description": "输入后是否按回车提交"},
                },
                "required": ["text"],
            },
        },
        {
            "name": "chrome_press_key",
            "description": f"{prefix} 向当前页面发送按键（如 Enter、Escape、Tab、Backspace、PageDown）。",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "key": {"type": "string", "description": "按键名"},
                },
                "required": ["key"],
            },
        },
        {
            "name": "chrome_scroll",
            "description": f"{prefix} 静默滚动当前页面（delta_y 正数向下滚，负数向上滚）。",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "delta_y": {"type": "number", "description": "垂直滚动像素（默认 520）"},
                    "delta_x": {"type": "number", "description": "水平滚动像素（默认 0）"},
                },
            },
        },
        {
            "name": "chrome_read",
            "description": f"{prefix} 读取当前页面或指定 CSS 区域的完整纯文本。",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "selector": {"type": "string", "description": "可选 CSS 选择器"},
                    "max_chars": {"type": "integer", "description": "最大字符数（默认 8000）"},
                },
            },
        },
        {
            "name": "chrome_eval",
            "description": f"{prefix} 在当前标签页上下文中执行 JavaScript 并返回 JSON 结果。",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "expression": {"type": "string", "description": "要执行的 JS 表达式"},
                },
                "required": ["expression"],
            },
        },
        {
            "name": "chrome_screenshot",
            "description": f"{prefix} 静默截取当前专属 Chrome 标签页的实时画面（即使窗口被其他应用盖住也能清晰截图）。",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "quality": {"type": "integer", "description": "JPEG 质量 35-92（默认 72）"},
                },
            },
        },
        {
            "name": "chrome_tabs",
            "description": f"{prefix} 管理专属 Chrome 窗口内的标签页（list / new / activate / close）。",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "action": {"type": "string", "enum": ["list", "new", "activate", "close"]},
                    "tab_id": {"type": "string", "description": "activate/close 时的目标标签页 ID"},
                    "url": {"type": "string", "description": "new 时要打开的网址"},
                },
                "required": ["action"],
            },
        },
        {
            "name": "chrome_bring_to_front",
            "description": f"{prefix} 将该专属 Chrome 窗口提到前台（仅在需要人工接管登录或人机验证时调用）。",
            "inputSchema": {"type": "object", "properties": {}},
        },
    ]


class MCPStdioServer:
    def __init__(self, controller: ChromeHomeController):
        self.ctrl = controller
        self.tools = build_tool_definitions(controller.label, controller.slot_id)

    def _write(self, obj: Dict[str, Any]) -> None:
        line = json.dumps(obj, ensure_ascii=False)
        sys.stdout.write(line + "\n")
        sys.stdout.flush()

    def _call_tool(self, name: str, args: Dict[str, Any]) -> Dict[str, Any]:
        if name == "chrome_status":
            res = self.ctrl.status()
            return {"content": [{"type": "text", "text": json.dumps(res, ensure_ascii=False, indent=2)}]}
        if name == "chrome_open":
            res = self.ctrl.open_url(
                url=str(args.get("url", "")),
                new_tab=bool(args.get("new_tab", False)),
                wait_sec=float(args.get("wait_sec", 1.6)),
            )
            return {"content": [{"type": "text", "text": json.dumps(res, ensure_ascii=False, indent=2)}]}
        if name == "chrome_snapshot":
            res = self.ctrl.snapshot(tab_id=args.get("tab_id"))
            return {"content": [{"type": "text", "text": json.dumps(res, ensure_ascii=False, indent=2)}]}
        if name == "chrome_click":
            res = self.ctrl.click(
                ref=args.get("ref"),
                selector=args.get("selector"),
                x=args.get("x"),
                y=args.get("y"),
                double_click=bool(args.get("double_click", False)),
            )
            return {"content": [{"type": "text", "text": json.dumps(res, ensure_ascii=False, indent=2)}]}
        if name == "chrome_type":
            res = self.ctrl.type_text(
                text=str(args.get("text", "")),
                ref=args.get("ref"),
                selector=args.get("selector"),
                clear_first=bool(args.get("clear_first", False)),
                press_enter=bool(args.get("press_enter", False)),
            )
            return {"content": [{"type": "text", "text": json.dumps(res, ensure_ascii=False, indent=2)}]}
        if name == "chrome_press_key":
            res = self.ctrl.press_key(str(args.get("key", "Enter")))
            return {"content": [{"type": "text", "text": json.dumps(res, ensure_ascii=False)}]}
        if name == "chrome_scroll":
            res = self.ctrl.scroll(
                delta_y=float(args.get("delta_y", 520.0)),
                delta_x=float(args.get("delta_x", 0.0)),
            )
            return {"content": [{"type": "text", "text": json.dumps(res, ensure_ascii=False, indent=2)}]}
        if name == "chrome_read":
            res = self.ctrl.read_text(
                selector=args.get("selector"),
                max_chars=int(args.get("max_chars", 8000)),
            )
            return {"content": [{"type": "text", "text": json.dumps(res, ensure_ascii=False, indent=2)}]}
        if name == "chrome_eval":
            res = self.ctrl.eval_js(str(args.get("expression", "null")))
            return {"content": [{"type": "text", "text": json.dumps(res, ensure_ascii=False, indent=2)}]}
        if name == "chrome_screenshot":
            b64, desc = self.ctrl.screenshot_jpeg(quality=int(args.get("quality", 72)))
            return {
                "content": [
                    {"type": "text", "text": f"已静默截取专属 Chrome 资料「{self.ctrl.label}」画面：{desc}"},
                    {"type": "image", "data": b64, "mimeType": "image/jpeg"},
                ]
            }
        if name == "chrome_tabs":
            res = self.ctrl.switch_or_manage_tab(
                action=str(args.get("action", "list")),
                tab_id=args.get("tab_id"),
                url=args.get("url"),
            )
            return {"content": [{"type": "text", "text": json.dumps(res, ensure_ascii=False, indent=2)}]}
        if name == "chrome_bring_to_front":
            res = self.ctrl.bring_to_front()
            return {"content": [{"type": "text", "text": json.dumps(res, ensure_ascii=False)}]}
        raise ValueError(f"未知工具: {name}")

    def serve_forever(self) -> None:
        for raw_line in sys.stdin:
            line = raw_line.strip()
            if not line:
                continue
            try:
                msg = json.loads(line)
            except json.JSONDecodeError:
                continue

            req_id = msg.get("id")
            method = msg.get("method")
            params = msg.get("params") or {}

            if method == "notifications/initialized":
                continue
            if req_id is None:
                continue

            try:
                if method == "initialize":
                    client_proto = params.get("protocolVersion")
                    proto = client_proto if isinstance(client_proto, str) and client_proto.strip() else PROTOCOL_VERSION
                    result = {
                        "protocolVersion": proto,
                        "capabilities": {"tools": {"listChanged": False}},
                        "serverInfo": {
                            "name": f"openmausbot-chrome-home-{self.ctrl.slot_id}",
                            "version": "1.0.0",
                        },
                    }
                    self._write({"jsonrpc": "2.0", "id": req_id, "result": result})
                elif method == "ping":
                    self._write({"jsonrpc": "2.0", "id": req_id, "result": {}})
                elif method == "tools/list":
                    self._write({"jsonrpc": "2.0", "id": req_id, "result": {"tools": self.tools}})
                elif method == "tools/call":
                    tool_name = str(params.get("name", ""))
                    tool_args = params.get("arguments") or {}
                    tool_result = self._call_tool(tool_name, tool_args)
                    self._write({"jsonrpc": "2.0", "id": req_id, "result": tool_result})
                else:
                    self._write({
                        "jsonrpc": "2.0",
                        "id": req_id,
                        "error": {"code": -32601, "message": f"Method not found: {method}"},
                    })
            except Exception as exc:
                if method == "tools/call":
                    self._write({
                        "jsonrpc": "2.0",
                        "id": req_id,
                        "result": {
                            "isError": True,
                            "content": [{"type": "text", "text": f"Chrome 资料槽「{self.ctrl.label}」执行失败：{exc}"}],
                        },
                    })
                else:
                    self._write({
                        "jsonrpc": "2.0",
                        "id": req_id,
                        "error": {"code": -32000, "message": str(exc)},
                    })


def main() -> None:
    parser = argparse.ArgumentParser(description="OpenMausBot 真实 Chrome 资料驻留 MCP 服务（零抢物理鼠标）")
    parser.add_argument("--slot", required=True, help="资料槽唯一标识（如 work / research / ops，最长 20 字符）")
    parser.add_argument("--port", type=int, required=True, help="仅 127.0.0.1 监听的专属 CDP 端口（如 9321）")
    parser.add_argument("--label", default="", help="显示名称（如 Chrome · 工作）")
    parser.add_argument("--user-data-dir", default=None, help="可选自定义 Chrome 资料目录")
    parser.add_argument("--start-url", default="about:blank", help="首次启动打开的初始网址")
    parser.add_argument("--launch-only", action="store_true", help="仅启动/唤起对应专属 Chrome 窗口并退出")
    args = parser.parse_args()

    ctrl = ChromeHomeController(
        slot_id=args.slot,
        port=args.port,
        label=args.label or args.slot,
        user_data_dir=args.user_data_dir,
        start_url=args.start_url,
    )
    if args.launch_only:
        ctrl.ensure_launched()
        print(json.dumps(ctrl.status(), ensure_ascii=False, indent=2))
        return

    MCPStdioServer(ctrl).serve_forever()


if __name__ == "__main__":
    main()
