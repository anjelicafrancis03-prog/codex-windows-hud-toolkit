# Start the local maintenance HUDs without opening duplicate windows.

$ErrorActionPreference = "Stop"

$scripts = @(
    (Join-Path $PSScriptRoot "codex-monitor-hud.ps1"),
    (Join-Path $PSScriptRoot "clash-us-nodes-hud.ps1")
)

function Test-ScriptRunning {
    param([string]$ScriptPath)

    $needle = $ScriptPath.ToLowerInvariant()
    $fileName = [System.IO.Path]::GetFileName($ScriptPath).ToLowerInvariant()
    $processes = Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe' OR Name = 'pwsh.exe'" -ErrorAction SilentlyContinue
    foreach ($process in $processes) {
        $commandLine = ([string]$process.CommandLine).ToLowerInvariant()
        if ($commandLine -notmatch '(^|\s)-file(\s|$)') {
            continue
        }

        $normalizedCommand = $commandLine.Replace('"', '').Replace("'", '')
        if ($normalizedCommand.Contains($needle) -or $normalizedCommand.Contains($fileName)) {
            return $true
        }
    }

    return $false
}

foreach ($script in $scripts) {
    if (-not (Test-Path -LiteralPath $script)) {
        throw "Missing HUD script: $script"
    }

    if (Test-ScriptRunning -ScriptPath $script) {
        continue
    }

    Start-Process -FilePath "powershell.exe" -ArgumentList @(
        "-NoProfile",
        "-STA",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        $script
    ) -WindowStyle Hidden -WorkingDirectory $PSScriptRoot
}
