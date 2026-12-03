#!/usr/bin/env python3
"""
OpenMausBot 浏览器防抢鼠标 · Chrome 资料驻留与原生多资料管理向导（纯 Python 标准库）
--------------------------------------------------------------------------------
用途：
  帮你在 Mac 本机一键管理两套「零抢物理鼠标」的浏览器隔离方案：
    - 轨道一（原生多资料浏览器）：在 OpenMausBot config.browserProfiles 创建命名资料槽，
      并把指定 Bot 绑定到 computer="browser" + browserProfile，支持手机端实时交互看屏；
    - 轨道二（真实 Google Chrome 资料驻留）：为指定资料注册独立 chrome_home_<slot> stdio MCP，
      使用独立 --user-data-dir 与独立 127.0.0.1 CDP 端口启动可见 Chrome 窗口，
      一键将 Bot 绑定到该槽并自动关闭物理鼠标控制（computer="off"）。

用法示例：
  python3 scripts/setup_chrome_bot_homes.py                  # 启动交互式中文管理向导
  python3 scripts/setup_chrome_bot_homes.py --list           # 查看全部 Bot 隔离状态与资料槽
  python3 scripts/setup_chrome_bot_homes.py --create-slot work --label "工作 Chrome" --launch
  python3 scripts/setup_chrome_bot_homes.py --create-native-profile "研究资料"
  python3 scripts/setup_chrome_bot_homes.py --bind "Bot名称或ID" --slot work
  python3 scripts/setup_chrome_bot_homes.py --bind-native "Bot名称或ID" --profile research
  python3 scripts/setup_chrome_bot_homes.py --unbind "Bot名称或ID" --restore browser
  python3 scripts/setup_chrome_bot_homes.py --launch work
  python3 scripts/setup_chrome_bot_homes.py --delete-slot work
"""

import argparse
import hashlib
import json
import os
import platform
import re
import socket
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from typing import Any, Dict, List, Optional, Tuple


DEFAULT_SERVER_URL = "http://127.0.0.1:8799"
CHROME_HOME_PREFIX = "chrome_home_"
DEFAULT_PORT_START = 9321
DEFAULT_PORT_END = 9399


def script_dir() -> str:
    return os.path.dirname(os.path.abspath(__file__))


def mcp_script_path() -> str:
    return os.path.join(script_dir(), "chrome_profile_mcp.py")


def sanitize_slot_id(raw: str) -> str:
    cleaned = re.sub(r"[^a-zA-Z0-9_-]+", "_", raw.strip().lower()).strip("_-")
    if not cleaned:
        digest = hashlib.sha1(raw.encode("utf-8", "ignore")).hexdigest()[:8]
        return f"p_{digest}"
    if not cleaned[0].isalnum():
        cleaned = "s" + cleaned
    return cleaned[:20]


def sanitize_profile_id(raw: str) -> str:
    cleaned = re.sub(r"[^a-zA-Z0-9_-]+", "-", raw.strip().lower()).strip("-_")
    if not cleaned:
        digest = hashlib.sha1(raw.encode("utf-8", "ignore")).hexdigest()[:8]
        return f"profile-{digest}"
    return cleaned[:32]


def mcp_name_for_slot(slot_id: str) -> str:
    return f"{CHROME_HOME_PREFIX}{sanitize_slot_id(slot_id)}"


def is_port_open(port: int, host: str = "127.0.0.1") -> bool:
    try:
        with socket.create_connection((host, port), timeout=0.35):
            return True
    except OSError:
        return False


def discover_local_chrome_profiles() -> List[Dict[str, str]]:
    """动态只读扫描本机 Google Chrome 已有资料名称，仅作命名参考，绝不修改主 Chrome 目录。"""
    system = platform.system().lower()
    if system == "darwin":
        local_state = os.path.expanduser("~/Library/Application Support/Google/Chrome/Local State")
    elif system == "linux":
        local_state = os.path.expanduser("~/.config/google-chrome/Local State")
    else:
        local_state = ""

    if not local_state or not os.path.isfile(local_state):
        return []

    try:
        with open(local_state, "r", encoding="utf-8") as f:
            data = json.load(f)
        info_cache = (data.get("profile") or {}).get("info_cache") or {}
        profiles: List[Dict[str, str]] = []
        for dir_key, meta in sorted(info_cache.items()):
            if not isinstance(meta, dict):
                continue
            name = str(meta.get("name") or dir_key).strip()
            shortcut = str(meta.get("shortcut_name") or "").strip()
            profiles.append({
                "dir": dir_key,
                "name": name or dir_key,
                "shortcut": shortcut,
            })
        return profiles
    except Exception:
        return []


def parse_chrome_home_args(server: Dict[str, Any]) -> Dict[str, Any]:
    name = str(server.get("name") or "")
    args = server.get("args") if isinstance(server.get("args"), list) else []
    slot = name[len(CHROME_HOME_PREFIX):] if name.startswith(CHROME_HOME_PREFIX) else ""
    label = slot
    port: Optional[int] = None
    for idx, token in enumerate(args):
        if token == "--slot" and idx + 1 < len(args):
            slot = str(args[idx + 1])
        elif token == "--label" and idx + 1 < len(args):
            label = str(args[idx + 1])
        elif token == "--port" and idx + 1 < len(args):
            try:
                port = int(args[idx + 1])
            except ValueError:
                pass
    return {
        "name": name,
        "slot": slot,
        "label": label or slot,
        "port": port,
        "enabled": bool(server.get("enabled", True)),
        "running": bool(port and is_port_open(port)),
        "command": server.get("command") or "",
        "args": args,
    }


class OpenMausBotLocalClient:
    def __init__(self, base_url: str = DEFAULT_SERVER_URL):
        self.base_url = base_url.rstrip("/")
        # 严格绕过本机 HTTP 代理，避免 127.0.0.1 被代理拦截
        self._opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))

    def request(self, method: str, path: str, body: Optional[Dict[str, Any]] = None, timeout: float = 10.0) -> Any:
        url = f"{self.base_url}{path}"
        data = None
        headers = {"Accept": "application/json"}
        if body is not None:
            data = json.dumps(body, ensure_ascii=False).encode("utf-8")
            headers["Content-Type"] = "application/json"
        req = urllib.request.Request(url, data=data, headers=headers, method=method)
        try:
            with self._opener.open(req, timeout=timeout) as resp:
                raw = resp.read().decode("utf-8", "replace")
                return json.loads(raw) if raw.strip() else {}
        except urllib.error.HTTPError as exc:
            detail = exc.read().decode("utf-8", "replace")
            try:
                parsed = json.loads(detail)
                msg = parsed.get("error") or parsed.get("message") or detail
            except Exception:
                msg = detail
            raise RuntimeError(f"OpenMausBot 接口 {method} {path} 返回 HTTP {exc.code}: {msg}") from exc
        except urllib.error.URLError as exc:
            raise RuntimeError(
                f"无法连接本机 OpenMausBot 服务（{self.base_url}），请先确认桌面端 OpenMausBot 已打开。详细原因：{exc.reason}"
            ) from exc

    def get_config(self) -> Dict[str, Any]:
        res = self.request("GET", "/api/config")
        return res if isinstance(res, dict) else {}

    def patch_config(self, payload: Dict[str, Any]) -> Dict[str, Any]:
        res = self.request("PATCH", "/api/config", payload)
        return res if isinstance(res, dict) else {}

    def get_bots(self) -> List[Dict[str, Any]]:
        res = self.request("GET", "/api/bots")
        if isinstance(res, list):
            return res
        if isinstance(res, dict) and isinstance(res.get("bots"), list):
            return res["bots"]
        return []

    def patch_bot(self, bot_id: str, payload: Dict[str, Any]) -> Dict[str, Any]:
        encoded = urllib.parse.quote(bot_id, safe="")
        res = self.request("PATCH", f"/api/bots/{encoded}", payload)
        return res if isinstance(res, dict) else {}

    def get_mcp_servers(self) -> List[Dict[str, Any]]:
        res = self.request("GET", "/api/mcp/servers")
        if isinstance(res, dict) and isinstance(res.get("servers"), list):
            return res["servers"]
        return []

    def add_mcp_server(self, name: str, command: str, args: List[str], enabled: bool = True) -> Dict[str, Any]:
        return self.request(
            "POST",
            "/api/mcp/servers",
            {
                "name": name,
                "command": command,
                "args": args,
                "enabled": enabled,
            },
        )

    def delete_mcp_server(self, name: str) -> Dict[str, Any]:
        encoded = urllib.parse.quote(name, safe="")
        return self.request("DELETE", f"/api/mcp/servers/{encoded}")

    def test_mcp_server(self, name: str) -> Dict[str, Any]:
        encoded = urllib.parse.quote(name, safe="")
        return self.request("POST", f"/api/mcp/servers/{encoded}/test", {}, timeout=20.0)


def pick_free_cdp_port(existing_slots: List[Dict[str, Any]], preferred: Optional[int] = None) -> int:
    used = {slot["port"] for slot in existing_slots if slot.get("port")}
    if preferred is not None:
        if preferred in used:
            raise ValueError(f"端口 {preferred} 已被其他 Chrome 驻留槽占用，请换一个端口。")
        if is_port_open(preferred):
            raise ValueError(f"本机端口 {preferred} 当前已被占用，请换一个端口。")
        return preferred
    for port in range(DEFAULT_PORT_START, DEFAULT_PORT_END + 1):
        if port not in used and not is_port_open(port):
            return port
    raise RuntimeError(f"端口段 {DEFAULT_PORT_START}-{DEFAULT_PORT_END} 已全满，请手动通过 --port 指定空闲端口。")


def resolve_bot(bots: List[Dict[str, Any]], query: str) -> Dict[str, Any]:
    q = query.strip()
    for bot in bots:
        if str(bot.get("id") or "") == q:
            return bot
    lowered = q.lower()
    exact_name = [b for b in bots if str(b.get("name") or "").strip().lower() == lowered]
    if len(exact_name) == 1:
        return exact_name[0]
    if len(exact_name) > 1:
        ids = ", ".join(str(b.get("id")) for b in exact_name)
        raise ValueError(f"找到多个同名 Bot「{q}」，请改用 Bot ID 指定：{ids}")
    raise ValueError(f"未找到 Bot「{q}」，请先运行 --list 查看准确的 Bot 名称或 ID。")


def list_chrome_slots(client: OpenMausBotLocalClient) -> List[Dict[str, Any]]:
    servers = client.get_mcp_servers()
    out = []
    for srv in servers:
        name = str(srv.get("name") or "")
        args = srv.get("args") if isinstance(srv.get("args"), list) else []
        if name.startswith(CHROME_HOME_PREFIX) or any("chrome_profile_mcp.py" in str(a) for a in args):
            out.append(parse_chrome_home_args(srv))
    return out


def launch_slot_window(slot_info: Dict[str, Any]) -> None:
    cmd = [
        sys.executable or "/usr/bin/python3",
        mcp_script_path(),
        "--slot",
        str(slot_info["slot"]),
        "--port",
        str(slot_info["port"]),
        "--label",
        str(slot_info["label"]),
        "--launch-only",
    ]
    res = subprocess.run(cmd, capture_output=True, text=True, timeout=25)
    if res.returncode != 0:
        raise RuntimeError(f"启动专属 Chrome 窗口失败：{res.stderr.strip() or res.stdout.strip()}")


def create_chrome_slot(
    client: OpenMausBotLocalClient,
    slot_raw: str,
    label: Optional[str] = None,
    port: Optional[int] = None,
    launch: bool = False,
    verify_mcp: bool = False,
) -> Dict[str, Any]:
    slot_id = sanitize_slot_id(slot_raw)
    mcp_name = mcp_name_for_slot(slot_id)
    display_label = (label or "").strip() or slot_raw.strip() or slot_id

    existing = list_chrome_slots(client)
    for item in existing:
        if item["name"] == mcp_name:
            if launch and item.get("port"):
                launch_slot_window(item)
                item["running"] = True
            return item

    chosen_port = pick_free_cdp_port(existing, preferred=port)
    python_bin = "/usr/bin/python3" if os.path.isfile("/usr/bin/python3") else (sys.executable or "python3")
    args = [
        mcp_script_path(),
        "--slot",
        slot_id,
        "--port",
        str(chosen_port),
        "--label",
        display_label,
    ]
    client.add_mcp_server(name=mcp_name, command=python_bin, args=args, enabled=True)
    created = {
        "name": mcp_name,
        "slot": slot_id,
        "label": display_label,
        "port": chosen_port,
        "enabled": True,
        "running": False,
        "command": python_bin,
        "args": args,
    }
    if launch:
        launch_slot_window(created)
        created["running"] = True
    if verify_mcp:
        client.test_mcp_server(mcp_name)
    return created


def create_native_browser_profile(
    client: OpenMausBotLocalClient,
    name: str,
    profile_id: Optional[str] = None,
) -> Dict[str, Any]:
    clean_name = name.strip()
    if not clean_name:
        raise ValueError("资料名称不能为空")
    cfg = client.get_config()
    existing = cfg.get("browserProfiles")
    profiles = list(existing) if isinstance(existing, list) else []

    pid = sanitize_profile_id(profile_id or clean_name)
    for item in profiles:
        if isinstance(item, dict) and item.get("id") == pid:
            return item

    entry = {"id": pid, "name": clean_name}
    profiles.append(entry)
    client.patch_config({"browserProfiles": profiles})
    return entry


def bind_bot_to_chrome_slot(
    client: OpenMausBotLocalClient,
    bot_query: str,
    slot_raw: str,
    label: Optional[str] = None,
    launch: bool = False,
) -> Tuple[Dict[str, Any], Dict[str, Any]]:
    bots = client.get_bots()
    bot = resolve_bot(bots, bot_query)
    slot_info = create_chrome_slot(client, slot_raw, label=label, launch=launch)
    mcp_name = slot_info["name"]

    current_mcps = bot.get("mcpServers")
    kept: List[str] = []
    if isinstance(current_mcps, list):
        for item in current_mcps:
            if isinstance(item, str) and not item.startswith(CHROME_HOME_PREFIX):
                kept.append(item)
    if mcp_name not in kept:
        kept.append(mcp_name)

    # 关键：同时关闭该 Bot 的物理鼠标控制（computer="off"），避免与用 Mac 桌面的 Bot 抢鼠标
    updated = client.patch_bot(
        str(bot["id"]),
        {
            "computer": "off",
            "mcpServers": kept,
        },
    )
    return updated, slot_info


def bind_bot_to_native_profile(
    client: OpenMausBotLocalClient,
    bot_query: str,
    profile_id: str,
) -> Dict[str, Any]:
    bots = client.get_bots()
    bot = resolve_bot(bots, bot_query)
    clean_pid = profile_id.strip()
    return client.patch_bot(
        str(bot["id"]),
        {
            "computer": "browser",
            "browser": True,
            "browserProfile": clean_pid if clean_pid else None,
        },
    )


def unbind_bot_chrome_slot(
    client: OpenMausBotLocalClient,
    bot_query: str,
    restore_computer: str = "auto",
) -> Dict[str, Any]:
    bots = client.get_bots()
    bot = resolve_bot(bots, bot_query)
    current_mcps = bot.get("mcpServers")
    remaining: Optional[List[str]] = None
    if isinstance(current_mcps, list):
        filtered = [m for m in current_mcps if isinstance(m, str) and not m.startswith(CHROME_HOME_PREFIX)]
        remaining = filtered if filtered else None

    computer_val: Optional[str] = None if restore_computer == "auto" else restore_computer
    return client.patch_bot(
        str(bot["id"]),
        {
            "computer": computer_val,
            "mcpServers": remaining,
        },
    )


def print_overview(client: OpenMausBotLocalClient) -> None:
    cfg = client.get_config()
    bots = client.get_bots()
    slots = list_chrome_slots(client)
    native_profiles = cfg.get("browserProfiles") if isinstance(cfg.get("browserProfiles"), list) else []
    local_chrome = discover_local_chrome_profiles()

    slot_map = {s["name"]: s for s in slots}
    profile_map = {
        str(p.get("id")): str(p.get("name") or p.get("id"))
        for p in native_profiles
        if isinstance(p, dict) and p.get("id")
    }

    print("=" * 72)
    print("OpenMausBot 浏览器防抢鼠标 · Chrome 资料驻留总览")
    print("=" * 72)

    local_mouse_bots = [b for b in bots if b.get("computer") == "local"]
    if len(local_mouse_bots) > 1:
        names = "、".join(str(b.get("name") or b.get("id")) for b in local_mouse_bots)
        print(f"[警告] 当前有 {len(local_mouse_bots)} 个 Bot 共用这台 Mac 物理鼠标：{names}")
        print("       建议将只需操控网页的 Bot 住进「真实 Chrome 资料槽」或「原生内置浏览器」。\n")
    else:
        print(f"[状态] 当前物理 Mac 桌面（local）Bot 数量：{len(local_mouse_bots)} 个。\n")

    print("1. 轨道二 · 已注册的真实 Chrome 资料驻留槽（零抢物理鼠标）:")
    if not slots:
        print("   （暂无，使用 --create-slot <槽位ID> --label <名称> 创建）")
    else:
        for s in slots:
            residents = [
                str(b.get("name") or b.get("id"))
                for b in bots
                if isinstance(b.get("mcpServers"), list) and s["name"] in b.get("mcpServers")
            ]
            run_tag = "运行中" if s["running"] else "待唤醒"
            res_text = "、".join(residents) if residents else "暂无 Bot 住入"
            print(f"   - {s['name']} | 名称: {s['label']} | 端口: 127.0.0.1:{s['port']} | {run_tag} | 住户: {res_text}")

    print("\n2. 轨道一 · OpenMausBot 原生命名浏览器资料（支持手机实时点屏看浏览器）:")
    if not native_profiles:
        print("   （暂无，使用 --create-native-profile <名称> 创建）")
    else:
        for p in native_profiles:
            if not isinstance(p, dict):
                continue
            pid = str(p.get("id") or "")
            pname = str(p.get("name") or pid)
            residents = [
                str(b.get("name") or b.get("id"))
                for b in bots
                if b.get("computer") == "browser" and b.get("browserProfile") == pid
            ]
            res_text = "、".join(residents) if residents else "暂无 Bot 绑定"
            print(f"   - {pid} | 名称: {pname} | 绑定 Bot: {res_text}")

    print("\n3. 全部 Bot 隔离状态:")
    for idx, b in enumerate(bots, 1):
        bid = str(b.get("id") or "")
        bname = str(b.get("name") or bid)
        comp = b.get("computer")
        bprof = b.get("browserProfile")
        mcps = b.get("mcpServers") if isinstance(b.get("mcpServers"), list) else []
        chrome_mcps = [m for m in mcps if isinstance(m, str) and m.startswith(CHROME_HOME_PREFIX)]

        if chrome_mcps:
            slot_desc = "、".join(
                f"{slot_map[m]['label']}({m})" if m in slot_map else m
                for m in chrome_mcps
            )
            mode = f"[真实 Chrome 驻留 · 零抢鼠标] {slot_desc}"
            if comp == "local":
                mode += "  (注意: 仍开了 local 物理鼠标，建议设为 off)"
        elif comp == "browser":
            pname = profile_map.get(str(bprof or ""), "默认独立槽") if bprof else "默认独立槽"
            mode = f"[原生内置浏览器 · 零抢鼠标] 资料: {pname}"
        elif comp == "local":
            mode = "[物理 Mac 桌面 · 共享鼠标]"
        elif comp == "off":
            mode = "[仅对话（关闭桌面控制）]"
        elif comp in ("cloud", "vm"):
            mode = f"[云电脑 ({comp})]"
        else:
            mode = "[自动分配 (auto)]"
        print(f"   {idx:2d}. {bname} ({bid}) -> {mode}")

    if local_chrome:
        print("\n4. 检测到本机 Google Chrome 已有资料名（仅供参考命名，不会改动主 Chrome 目录）:")
        preview = "、".join(p["name"] for p in local_chrome)
        print(f"   {preview}")
    print("=" * 72)


def interactive_wizard(client: OpenMausBotLocalClient) -> None:
    while True:
        print("")
        print_overview(client)
        print("\n请选择操作：")
        print("  1) 新建「真实 Chrome 资料驻留槽」（并自动弹出专属可见窗口方便登录）")
        print("  2) 把指定 Bot 住进「真实 Chrome 资料槽」（自动关闭物理鼠标，防抢鼠标）")
        print("  3) 新建「原生内置浏览器资料槽」（支持手机端实时看屏与点屏）")
        print("  4) 把指定 Bot 切到「原生内置浏览器资料」")
        print("  5) 唤起某个专属 Chrome 窗口（人工登录 / 处理验证）")
        print("  6) 解除某个 Bot 的 Chrome 资料驻留")
        print("  7) 删除一个 Chrome 资料驻留 MCP 注册")
        print("  0) 退出")
        choice = input("\n输入序号并回车: ").strip()

        try:
            if choice == "0" or choice.lower() in ("q", "quit", "exit"):
                print("已退出。")
                return
            elif choice == "1":
                local_chrome = discover_local_chrome_profiles()
                if local_chrome:
                    print("\n本机 Chrome 现有资料名参考：")
                    for i, p in enumerate(local_chrome, 1):
                        print(f"  {i}) {p['name']} ({p['dir']})")
                label = input("请输入新资料槽显示名称（如 工作 Chrome / 资料A）: ").strip()
                if not label:
                    print("已取消。")
                    continue
                default_slot = sanitize_slot_id(label)
                slot_in = input(f"请输入英文槽位 ID（直接回车使用 {default_slot}）: ").strip() or default_slot
                created = create_chrome_slot(client, slot_in, label=label, launch=True)
                print(
                    f"\n[成功] 已注册 {created['name']}（端口 127.0.0.1:{created['port']}）并打开专属 Chrome 窗口！"
                    "\n       你现在可以在弹出的 Chrome 窗口里登录账号，以后 Bot 会一直在里面静默干活，绝不抢鼠标。"
                )
            elif choice == "2":
                bots = client.get_bots()
                slots = list_chrome_slots(client)
                if not slots:
                    print("\n请先选 1 创建一个真实 Chrome 资料驻留槽。")
                    continue
                print("\n选择要住进 Chrome 的 Bot：")
                for i, b in enumerate(bots, 1):
                    print(f"  {i}) {b.get('name')} ({b.get('id')}) [当前: {b.get('computer') or 'auto'}]")
                b_idx = int(input("输入 Bot 序号: ").strip()) - 1
                bot = bots[b_idx]

                print("\n选择目标真实 Chrome 资料槽：")
                for i, s in enumerate(slots, 1):
                    print(f"  {i}) {s['label']} ({s['name']} · 端口 {s['port']})")
                s_idx = int(input("输入资料槽序号: ").strip()) - 1
                slot = slots[s_idx]

                _, info = bind_bot_to_chrome_slot(client, str(bot["id"]), slot["slot"], label=slot["label"], launch=True)
                print(
                    f"\n[成功] 「{bot.get('name')}」已住进专属 Chrome「{info['label']}」（{info['name']}），"
                    "并已自动关闭其物理鼠标控制（computer=off）！"
                )
            elif choice == "3":
                name = input("请输入原生浏览器资料名称（如 研究专用 / 运营资料）: ").strip()
                if not name:
                    continue
                entry = create_native_browser_profile(client, name)
                print(f"\n[成功] 已创建原生浏览器资料「{entry['name']}」(id={entry['id']})，手机端刷新即可直接选择！")
            elif choice == "4":
                bots = client.get_bots()
                cfg = client.get_config()
                profiles = cfg.get("browserProfiles") if isinstance(cfg.get("browserProfiles"), list) else []
                print("\n选择 Bot：")
                for i, b in enumerate(bots, 1):
                    print(f"  {i}) {b.get('name')} ({b.get('id')})")
                bot = bots[int(input("输入 Bot 序号: ").strip()) - 1]
                print("\n选择原生浏览器资料：")
                print("  0) 默认独立槽")
                for i, p in enumerate(profiles, 1):
                    print(f"  {i}) {p.get('name')} ({p.get('id')})")
                p_idx = int(input("输入资料序号: ").strip())
                pid = "" if p_idx == 0 else str(profiles[p_idx - 1].get("id") or "")
                bind_bot_to_native_profile(client, str(bot["id"]), pid)
                print(f"\n[成功] 「{bot.get('name')}」已切换至原生内置浏览器（零抢物理鼠标）！")
            elif choice == "5":
                slots = list_chrome_slots(client)
                if not slots:
                    print("\n暂无已注册的 Chrome 驻留槽。")
                    continue
                for i, s in enumerate(slots, 1):
                    print(f"  {i}) {s['label']} ({s['name']} · 端口 {s['port']})")
                slot = slots[int(input("输入要唤起的资料槽序号: ").strip()) - 1]
                launch_slot_window(slot)
                print(f"\n[成功] 已唤起专属 Chrome 窗口「{slot['label']}」。")
            elif choice == "6":
                bots = client.get_bots()
                for i, b in enumerate(bots, 1):
                    print(f"  {i}) {b.get('name')} ({b.get('id')})")
                bot = bots[int(input("输入要解绑的 Bot 序号: ").strip()) - 1]
                restore = input("解绑后恢复的工作位置（auto / browser / local / off，回车默认 auto）: ").strip() or "auto"
                unbind_bot_chrome_slot(client, str(bot["id"]), restore_computer=restore)
                print(f"\n[成功] 已解除「{bot.get('name')}」的 Chrome 驻留，当前工作位置：{restore}。")
            elif choice == "7":
                slots = list_chrome_slots(client)
                if not slots:
                    print("\n暂无已注册的 Chrome 驻留槽。")
                    continue
                for i, s in enumerate(slots, 1):
                    print(f"  {i}) {s['label']} ({s['name']} · 端口 {s['port']})")
                slot = slots[int(input("输入要删除的资料槽序号: ").strip()) - 1]
                client.delete_mcp_server(slot["name"])
                print(f"\n[成功] 已移除 MCP 注册 {slot['name']}（本机资料目录已保留，登录态不会丢失）。")
            else:
                print("无效序号，请重新选择。")
        except Exception as exc:
            print(f"\n[错误] {exc}")


def main() -> None:
    parser = argparse.ArgumentParser(description="OpenMausBot 真实 Chrome 资料驻留与防抢鼠标管理工具")
    parser.add_argument("--server", default=DEFAULT_SERVER_URL, help="本机 OpenMausBot 地址（默认 http://127.0.0.1:8799）")
    parser.add_argument("--list", action="store_true", help="查看所有 Bot 隔离状态与资料槽")
    parser.add_argument("--create-slot", metavar="SLOT", help="创建并注册一个真实 Chrome 资料驻留槽")
    parser.add_argument("--label", default="", help="资料槽中文显示名称")
    parser.add_argument("--port", type=int, default=None, help="指定本机 CDP 端口（默认自动从 9321 递增分配）")
    parser.add_argument("--verify", action="store_true", help="创建后自动调用服务端 /test 验证 MCP 联通")
    parser.add_argument("--create-native-profile", metavar="NAME", help="在 OpenMausBot config 中新建原生多资料浏览器槽")
    parser.add_argument("--profile-id", default="", help="可选原生资料 ID")
    parser.add_argument("--bind", metavar="BOT", help="将指定 Bot（名称或 ID）住进 --slot 指定的真实 Chrome 资料槽")
    parser.add_argument("--slot", default="", help="配合 --bind 使用的目标 Chrome 资料槽 ID")
    parser.add_argument("--bind-native", metavar="BOT", help="将指定 Bot 切到原生多资料浏览器（配合 --profile 使用）")
    parser.add_argument("--profile", default="", help="配合 --bind-native 使用的原生资料 ID（留空表示默认独立槽）")
    parser.add_argument("--unbind", metavar="BOT", help="解除指定 Bot 的 Chrome 资料驻留")
    parser.add_argument("--restore", default="auto", choices=["auto", "browser", "local", "off"], help="解绑后恢复的 computer 模式")
    parser.add_argument("--launch", nargs="?", const="__CURRENT__", default=None, help="启动指定槽位的专属可见 Chrome 窗口")
    parser.add_argument("--delete-slot", metavar="SLOT", help="移除指定 Chrome 资料槽的 MCP 注册")
    args = parser.parse_args()

    client = OpenMausBotLocalClient(args.server)

    has_action = any([
        args.list,
        args.create_slot,
        args.create_native_profile,
        args.bind,
        args.bind_native,
        args.unbind,
        args.delete_slot,
        args.launch not in (None, "__CURRENT__"),
    ])

    if not has_action:
        interactive_wizard(client)
        return

    if args.create_slot:
        info = create_chrome_slot(
            client,
            args.create_slot,
            label=args.label or None,
            port=args.port,
            launch=(args.launch == "__CURRENT__"),
            verify_mcp=args.verify,
        )
        print(json.dumps({"ok": True, "action": "create_slot", "slot": info}, ensure_ascii=False, indent=2))

    if args.create_native_profile:
        entry = create_native_browser_profile(client, args.create_native_profile, profile_id=args.profile_id or None)
        print(json.dumps({"ok": True, "action": "create_native_profile", "profile": entry}, ensure_ascii=False, indent=2))

    if args.bind:
        if not args.slot:
            raise SystemExit("错误：使用 --bind 时必须同时传入 --slot <槽位ID>。")
        updated, info = bind_bot_to_chrome_slot(
            client,
            args.bind,
            args.slot,
            label=args.label or None,
            launch=(args.launch == "__CURRENT__"),
        )
        print(json.dumps({"ok": True, "action": "bind", "bot": updated.get("id"), "slot": info}, ensure_ascii=False, indent=2))

    if args.bind_native:
        updated = bind_bot_to_native_profile(client, args.bind_native, args.profile)
        print(json.dumps({"ok": True, "action": "bind_native", "bot": updated.get("id"), "profile": args.profile or None}, ensure_ascii=False, indent=2))

    if args.unbind:
        updated = unbind_bot_chrome_slot(client, args.unbind, restore_computer=args.restore)
        print(json.dumps({"ok": True, "action": "unbind", "bot": updated.get("id"), "computer": updated.get("computer")}, ensure_ascii=False, indent=2))

    if args.launch and args.launch != "__CURRENT__":
        target_name = mcp_name_for_slot(args.launch)
        slots = list_chrome_slots(client)
        matched = next((s for s in slots if s["name"] == target_name or s["slot"] == args.launch), None)
        if not matched:
            raise SystemExit(f"错误：未找到已注册的 Chrome 资料槽「{args.launch}」。")
        launch_slot_window(matched)
        print(json.dumps({"ok": True, "action": "launch", "slot": matched}, ensure_ascii=False, indent=2))

    if args.delete_slot:
        target_name = args.delete_slot if args.delete_slot.startswith(CHROME_HOME_PREFIX) else mcp_name_for_slot(args.delete_slot)
        client.delete_mcp_server(target_name)
        print(json.dumps({"ok": True, "action": "delete_slot", "name": target_name}, ensure_ascii=False, indent=2))

    if args.list:
        print_overview(client)


if __name__ == "__main__":
    main()
