# Nyxian Unified MCP (`nyxian_mcp.py`)

Connects your PC AI agent (Cursor, Claude, Antigravity, etc.) to **NyxianMCP** running on your iPhone, plus PC-side `git` push/pull and optional `pymobiledevice3` system screenshots/syslog.

## 1. Enable on iPhone
1. Open **Nyxian → Settings → MCP Server**.
2. Turn on **Enable MCP Server** (saved automatically across launches).
3. Tap **Endpoint URL** and **Copy Bearer Token**.

*(Over USB, run `iproxy 8377 8377` on your PC and use `http://127.0.0.1:8377/mcp`.)*

## 3. Extra PC Bridge Tools
Alongside all on-device `NyxianMCP` tools (`list_projects`, `build_project`, `doctor`, `clean_cache`, `restart_app`, `reset_app_data`, `uninstall_app`, smart `get_crash_logs` / `read_crash_log`, etc.), `nyxian_mcp.py` also provides:
- `pc_push_project` / `pc_pull_project`: sync a project folder between your PC and iPhone.
- `pc_git_status` / `pc_git_pull` / `pc_git_push`: manage git on PC.
- `device_screenshot` / `device_syslog`: external app screenshots & live syslog via `pymobiledevice3` / `libimobiledevice`.
```json
{
  "mcpServers": {
    "nyxian": {
      "command": "python",
      "args": ["C:/Users/abdo/Documents/Projects/Pending/Nyxian/Nyxian/Tools/nyxian-mcp/nyxian_mcp.py"],
      "env": {
        "NYXIAN_MCP_URL": "http://<IPHONE_IP>:8377/mcp",
        "NYXIAN_MCP_TOKEN": "<PASTE_BEARER_TOKEN>",
        "NYXIAN_REPO_DIR": "C:/Users/abdo/Documents/Projects/Pending/Nyxian/Nyxian"
      }
    }
  }
}
```
