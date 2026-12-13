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
        {
            "name": "pc_push_project",
            "description": "Push all UTF-8 source/config files from a local PC directory to a Nyxian project on iPhone.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "local_dir": {"type": "string"},
                    "project": {"type": "string", "description": "Target project name, UUID, or bundle_id"},
                    "allow_config": {"type": "boolean", "description": "Also sync Config/ files (default false)"},
                },
                "required": ["local_dir", "project"],
            },
        },
        {
            "name": "pc_pull_project",
            "description": "Pull all UTF-8 source/config files from a Nyxian project on iPhone into a local PC directory.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "project": {"type": "string", "description": "Source project name, UUID, or bundle_id"},
                    "local_dir": {"type": "string"},
                },
                "required": ["project", "local_dir"],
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

    if name == "pc_push_project":
        local_dir = os.path.abspath(args.get("local_dir", ""))
        project = args.get("project", "")
        allow_config = bool(args.get("allow_config", False))
        if not os.path.isdir(local_dir) or not project:
            return {"content": [{"type": "text", "text": "Invalid local_dir or project"}], "isError": True}
        skip_dirs = {".git", ".cache", "Cache", "build", ".DS_Store", "__MACOSX"}
        pushed = 0
        errors = []
        for root, dirs, files in os.walk(local_dir):
            dirs[:] = [d for d in dirs if d not in skip_dirs]
            for fn in files:
                if fn in skip_dirs:
                    continue
                full = os.path.join(root, fn)
                rel = os.path.relpath(full, local_dir).replace("\\", "/")
                if not allow_config and (rel == "Config" or rel.startswith("Config/")):
                    continue
                try:
                    with open(full, "r", encoding="utf-8") as fh:
                        content = fh.read()
                except (UnicodeDecodeError, OSError):
                    continue
                res = call_nyxian_mcp("tools/call", {
                    "name": "write_file",
                    "arguments": {"project": project, "path": rel, "content": content, "allow_config": allow_config},
                })
                if res.get("result", {}).get("isError"):
                    errors.append(f"{rel}: {res['result']['content']}")
                else:
                    pushed += 1
        return {"content": [{"type": "text", "text": json.dumps({"ok": len(errors) == 0, "pushed": pushed, "errors": errors}, indent=2)}], "isError": len(errors) > 0}

    if name == "pc_pull_project":
        project = args.get("project", "")
        local_dir = os.path.abspath(args.get("local_dir", ""))
        if not project or not local_dir:
            return {"content": [{"type": "text", "text": "Invalid project or local_dir"}], "isError": True}
        os.makedirs(local_dir, exist_ok=True)
        listed = call_nyxian_mcp("tools/call", {"name": "list_files", "arguments": {"project": project}})
        if listed.get("result", {}).get("isError"):
            return listed["result"]
        files = json.loads(listed["result"]["content"][0]["text"]).get("files", [])
        pulled = 0
        for entry in files:
            if entry.get("is_dir"):
                continue
            rel = entry.get("path", "")
            if not rel:
                continue
            read_res = call_nyxian_mcp("tools/call", {"name": "read_file", "arguments": {"project": project, "path": rel}})
            if read_res.get("result", {}).get("isError"):
                continue
            text = read_res["result"]["content"][0]["text"]
            dst = os.path.join(local_dir, rel.replace("/", os.sep))
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            with open(dst, "w", encoding="utf-8", newline="\n") as fh:
                fh.write(text)
            pulled += 1
        return {"content": [{"type": "text", "text": json.dumps({"ok": True, "pulled": pulled, "local_dir": local_dir}, indent=2)}], "isError": False}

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
