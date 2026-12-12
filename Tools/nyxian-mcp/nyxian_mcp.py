#!/usr/bin/env python3
"""
Unified PC-side MCP (stdio JSON-RPC 2.0) bridge for NyxianMCP.

Proxies all on-device NyxianMCP tools (projects, files, build, diagnostics,
TrollStore install/launch, crash logs, shell, clipboard, in-app screenshot)
and adds PC-side git/gh push/pull + external device screenshot/syslog
(via pymobiledevice3 if installed).
"""

import base64
import json
import os
import shutil
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request

NYXIAN_URL = os.environ.get("NYXIAN_MCP_URL", "http://127.0.0.1:8377/mcp")
NYXIAN_TOKEN = os.environ.get("NYXIAN_MCP_TOKEN", "")
NYXIAN_REPO_DIR = os.environ.get("NYXIAN_REPO_DIR", os.getcwd())


def call_nyxian_mcp(method: str, params: dict | None = None, req_id=1) -> dict:
    payload = json.dumps({"jsonrpc": "2.0", "id": req_id, "method": method, "params": params or {}}).encode("utf-8")
    req = urllib.request.Request(
        NYXIAN_URL,
        data=payload,
        method="POST",
        headers={
            "Content-Type": "application/json",
            "Authorization": f"Bearer {NYXIAN_TOKEN}",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=310) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        body = exc.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"HTTP {exc.code}: {body}") from exc
    except Exception as exc:
        raise RuntimeError(f"Failed to reach NyxianMCP at {NYXIAN_URL}: {exc}") from exc


def run_pc_command(cmd: list[str], cwd: str | None = None) -> tuple[int, str]:
    proc = subprocess.run(cmd, cwd=cwd or NYXIAN_REPO_DIR, capture_output=True, text=True)
    out = (proc.stdout or "") + (("\n" + proc.stderr) if proc.stderr else "")
    return proc.returncode, out.strip()


def pc_tools() -> list[dict]:
    return [
        {
            "name": "pc_git_status",
            "description": "Run git status in NYXIAN_REPO_DIR on the PC.",
            "inputSchema": {"type": "object", "properties": {"repo_dir": {"type": "string"}}},
        },
        {
            "name": "pc_git_pull",
            "description": "Run git pull in NYXIAN_REPO_DIR on the PC.",
            "inputSchema": {"type": "object", "properties": {"repo_dir": {"type": "string"}}},
        },
        {
            "name": "pc_git_push",
            "description": "Stage, commit, and push changes from NYXIAN_REPO_DIR on the PC.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "message": {"type": "string"},
                    "repo_dir": {"type": "string"},
                },
                "required": ["message"],
            },
        },
        {
            "name": "device_screenshot",
            "description": "Take a system-wide iOS screenshot over USB/Wi-Fi using pymobiledevice3 or idevicescreenshot (for external apps).",
            "inputSchema": {"type": "object", "properties": {}},
        },
        {
            "name": "device_syslog",
            "description": "Capture recent iOS system log lines over USB/Wi-Fi using pymobiledevice3 or idevicesyslog.",
            "inputSchema": {
                "type": "object",
                "properties": {"seconds": {"type": "integer", "description": "Capture window in seconds (default 3)"}},
            },
        },
    ]


def handle_pc_tool(name: str, args: dict) -> dict:
    repo_dir = args.get("repo_dir") or NYXIAN_REPO_DIR
    if name == "pc_git_status":
        rc, out = run_pc_command(["git", "status", "-sb"], cwd=repo_dir)
        return {"content": [{"type": "text", "text": out}], "isError": rc != 0}

    if name == "pc_git_pull":
        rc, out = run_pc_command(["git", "pull"], cwd=repo_dir)
        return {"content": [{"type": "text", "text": out}], "isError": rc != 0}

    if name == "pc_git_push":
        msg = args.get("message", "").strip()
        if not msg:
            return {"content": [{"type": "text", "text": "Missing commit message"}], "isError": True}
        rc1, out1 = run_pc_command(["git", "add", "-A"], cwd=repo_dir)
        if rc1 != 0:
            return {"content": [{"type": "text", "text": out1}], "isError": True}
        rc2, out2 = run_pc_command(["git", "commit", "-m", msg], cwd=repo_dir)
        if rc2 != 0:
            return {"content": [{"type": "text", "text": out2}], "isError": True}
        rc3, out3 = run_pc_command(["git", "push"], cwd=repo_dir)
        return {"content": [{"type": "text", "text": f"{out2}\n{out3}".strip()}], "isError": rc3 != 0}

    if name == "device_screenshot":
        tmp = tempfile.NamedTemporaryFile(suffix=".png", delete=False)
        tmp.close()
        try:
            if shutil.which("pymobiledevice3"):
                rc, out = run_pc_command(["pymobiledevice3", "developer", "dvt", "screenshot", tmp.name])
            elif shutil.which("idevicescreenshot"):
                rc, out = run_pc_command(["idevicescreenshot", tmp.name])
            else:
                return {
                    "content": [{"type": "text", "text": "Neither pymobiledevice3 nor idevicescreenshot is installed on PC; use Nyxian's in-app screenshot tool instead."}],
                    "isError": True,
                }
            if rc != 0 or not os.path.exists(tmp.name) or os.path.getsize(tmp.name) == 0:
                return {"content": [{"type": "text", "text": f"Screenshot failed: {out}"}], "isError": True}
            with open(tmp.name, "rb") as fh:
                b64 = base64.b64encode(fh.read()).decode("ascii")
            return {"content": [{"type": "image", "data": b64, "mimeType": "image/png"}], "isError": False}
        finally:
            try:
                os.unlink(tmp.name)
            except OSError:
                pass

    if name == "device_syslog":
        secs = max(1, min(15, int(args.get("seconds", 3))))
        cmd = None
        if shutil.which("pymobiledevice3"):
            cmd = ["pymobiledevice3", "syslog", "live"]
        elif shutil.which("idevicesyslog"):
            cmd = ["idevicesyslog"]
        if not cmd:
            return {"content": [{"type": "text", "text": "Neither pymobiledevice3 nor idevicesyslog found on PC."}], "isError": True}
        try:
            proc = subprocess.run(cmd, capture_output=True, text=True, timeout=secs)
            text = proc.stdout[-16384:] if proc.stdout else "(no output)"
        except subprocess.TimeoutExpired as exc:
            out = exc.stdout.decode("utf-8", errors="replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")
            text = out[-16384:] if out else "(no output)"
        return {"content": [{"type": "text", "text": text}], "isError": False}

    return {"content": [{"type": "text", "text": f"Unknown PC tool: {name}"}], "isError": True}


def write_msg(obj: dict) -> None:
    sys.stdout.write(json.dumps(obj) + "\n")
    sys.stdout.flush()


def main() -> None:
    pc_names = {t["name"] for t in pc_tools()}
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except json.JSONDecodeError:
            continue

        req_id = req.get("id")
        method = req.get("method", "")
        params = req.get("params") or {}

        if method == "initialize":
            write_msg({
                "jsonrpc": "2.0",
                "id": req_id,
                "result": {
                    "protocolVersion": "2024-11-05",
                    "capabilities": {"tools": {}},
                    "serverInfo": {"name": "nyxian-mcp", "version": "1.0.0"},
                },
            })
        elif method == "notifications/initialized":
            continue
        elif method == "ping":
            write_msg({"jsonrpc": "2.0", "id": req_id, "result": {}})
        elif method == "tools/list":
            tools = list(pc_tools())
            try:
                remote = call_nyxian_mcp("tools/list", {}, req_id=req_id or 1)
                tools.extend(remote.get("result", {}).get("tools", []))
            except Exception:
                pass
            write_msg({"jsonrpc": "2.0", "id": req_id, "result": {"tools": tools}})
        elif method == "tools/call":
            name = params.get("name", "")
            args = params.get("arguments") or {}
            try:
                if name in pc_names:
                    res = handle_pc_tool(name, args)
                else:
                    remote = call_nyxian_mcp("tools/call", {"name": name, "arguments": args}, req_id=req_id or 1)
                    if "error" in remote:
                        res = {"content": [{"type": "text", "text": str(remote["error"])}], "isError": True}
                    else:
                        res = remote.get("result", {})
                write_msg({"jsonrpc": "2.0", "id": req_id, "result": res})
            except Exception as exc:
                write_msg({"jsonrpc": "2.0", "id": req_id, "result": {"content": [{"type": "text", "text": str(exc)}], "isError": True}})
        elif req_id is not None:
            write_msg({"jsonrpc": "2.0", "id": req_id, "error": {"code": -32601, "message": f"Method not found: {method}"}})


if __name__ == "__main__":
    main()
