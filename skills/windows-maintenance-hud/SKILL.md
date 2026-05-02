---
name: windows-maintenance-hud
description: Use when building, adapting, reviewing, or publishing minimal always-on-top Windows PowerShell/WPF HUDs for local system monitoring, JSON-wrapper profile switching, proxy traffic display, or Clash/mihomo node delay and switching. Use for safe desktop overlays that must not expose secrets or directly edit private config.
---

# Windows Maintenance HUD

## Goal

Build small transparent Windows HUDs that can sit on the desktop, show local status, and trigger only bounded local wrapper operations.

## Safety Rules

- Do not read or publish secrets, auth files, full API keys, subscriptions, or private profile YAML.
- Use a local JSON wrapper for profile status, switching, testing, and call checks.
- Show only masked keys, for example `****1234`.
- Keep real local paths, usernames, node names, and provider URLs out of public examples.
- Do not make the HUD edit Codex, Clash, or system config directly.
- Keep destructive actions out of the HUD. Restart or switch actions must live behind explicit wrapper commands.

## Recommended Structure

Use:

```text
tools/
  codex-monitor-hud.ps1
  clash-us-nodes-hud.ps1
  clash-us-nodes-worker.ps1
  sample-dashboard-api.ps1
docs/
  json-wrapper-contract.md
```

## Workflow

1. Start with a read-only HUD: CPU, memory, virtual memory, process/proxy status.
2. Add model/profile status through a wrapper that returns JSON.
3. Add buttons only for wrapper commands with clear allowlists.
4. For Clash/mihomo node switching, put pipe/API operations in a worker process and let the UI poll a JSON state file.
5. Validate the PowerShell parser before release.
6. Search for local paths, usernames, API keys, tokens, provider URLs, logs, and screenshots before publishing.

## Wrapper Contract

Read `references/json-wrapper-contract.md` when adapting profile status or switch/test/call actions.

## Validation

Run a parser check:

```powershell
$errors = @()
Get-ChildItem .\tools -Filter *.ps1 | ForEach-Object {
  $tokens = $null
  $parseErrors = $null
  [System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$tokens, [ref]$parseErrors) | Out-Null
  if ($parseErrors) { $errors += $parseErrors }
}
if ($errors) { $errors | Format-List; exit 1 }
```

Run the sample wrapper:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\sample-dashboard-api.ps1 status-json
```
