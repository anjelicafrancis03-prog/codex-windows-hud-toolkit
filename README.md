# Codex Windows HUD Toolkit

Minimal always-on-top Windows HUD templates for local maintenance dashboards.

## Article

- [中文发布文章：把本地维护状态做成一个透明 Windows HUD](docs/articles/codex-windows-hud-toolkit-release.md)

This package contains two PowerShell/WPF overlays:

- `codex-monitor-hud.ps1`: transparent desktop HUD for Windows CPU/memory, proxy traffic, and JSON-wrapper profile actions.
- `clash-us-nodes-hud.ps1` + `clash-us-nodes-worker.ps1`: transparent node-delay HUD that checks and switches the first five matching US Clash/mihomo nodes through a named pipe.

The scripts are designed to keep secrets outside the UI. Model/provider status is read through a local JSON wrapper. Full API keys should never be displayed; only masked keys should be returned by the wrapper.

## Requirements

- Windows 10/11
- Windows PowerShell 5.1
- WPF assemblies available
- Optional: Clash Verge Rev / mihomo for node and traffic features

## Quick Start

Run the sample wrapper version:

```powershell
powershell -NoProfile -STA -ExecutionPolicy Bypass -File .\tools\codex-monitor-hud.ps1
```

Run the pair of HUDs:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\start-maintenance-huds.ps1
```

To integrate with a real profile switcher, provide a wrapper compatible with `docs/json-wrapper-contract.md` and pass it to the HUD:

```powershell
powershell -NoProfile -STA -ExecutionPolicy Bypass -File .\tools\codex-monitor-hud.ps1 -ApiScript .\tools\sample-dashboard-api.ps1
```

Validate the bundled PowerShell scripts:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\validate.ps1
```

## Safety Model

- The HUD never reads private config files directly for model keys.
- The HUD expects JSON wrapper commands such as `status-json`, `list-json`, `switch-json`, `test-json`, and `call-json`.
- The UI should show only masked keys such as `****1234`.
- Primary/local fallback profiles should not expose a real call button unless the wrapper implements one safely.
- Clash node switching is isolated in the worker process and reports safe state through a JSON state file.

## Files

```text
skills/windows-maintenance-hud/
  SKILL.md
  agents/openai.yaml
  references/json-wrapper-contract.md
tools/
  codex-monitor-hud.ps1
  clash-us-nodes-hud.ps1
  clash-us-nodes-worker.ps1
  sample-dashboard-api.ps1
  start-maintenance-huds.ps1
  validate.ps1
docs/
  json-wrapper-contract.md
```

## Do Not Publish Private Local Data

Do not publish:

- real API keys or unmasked key suffixes tied to a user
- private API base URLs
- local usernames or absolute local paths
- real Clash subscriptions, node names, provider YAMLs, or profile dumps
- logs, screenshots, or generated state files

## License

MIT.
