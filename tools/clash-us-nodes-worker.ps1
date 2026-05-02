# Clash US Nodes HUD worker.
# Performs Clash named-pipe operations and writes safe UI state only.

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("check", "switch")]
    [string]$Operation,

    [int]$Index = -1,

    [string]$OperationId = "",

    [string]$ConfigPath = (Join-Path $env:APPDATA "io.github.clash-verge-rev.clash-verge-rev\clash-verge.yaml"),

    [string]$PipeName = "verge-mihomo",

    [string]$DelayUrl = "https://www.gstatic.com/generate_204",

    [int]$DelayTimeout = 5000,

    [string]$StatePath = (Join-Path ([System.IO.Path]::GetTempPath()) "clash-us-nodes-hud-state.json"),

    [string]$LogPath = (Join-Path ([System.IO.Path]::GetTempPath()) "clash-us-nodes-hud-worker.log")
)

$ErrorActionPreference = "Stop"

$script:ConfigPath = $ConfigPath
$script:PipeName = $PipeName
$script:DelayUrl = $DelayUrl
$script:DelayTimeout = $DelayTimeout
$script:StatePath = $StatePath
$script:LogPath = $LogPath

function Write-WorkerLog {
    param([string]$Message)

    try {
        $dir = Split-Path -Parent $script:LogPath
        if (-not (Test-Path -LiteralPath $dir)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }
        Add-Content -LiteralPath $script:LogPath -Encoding UTF8 -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $Message"
    }
    catch {}
}

function Get-DefaultDelays {
    return @("-- ms", "-- ms", "-- ms", "-- ms", "-- ms")
}

function Get-DefaultRegions {
    return @("US", "US", "US", "US", "US")
}

function Read-ExistingDelays {
    try {
        if (Test-Path -LiteralPath $script:StatePath) {
            $state = Get-Content -LiteralPath $script:StatePath -Raw -Encoding UTF8 | ConvertFrom-Json
            $delays = @($state.delays)
            if ($delays.Count -eq 5) {
                return $delays
            }
        }
    }
    catch {}

    return Get-DefaultDelays
}

function Read-ExistingRegions {
    try {
        if (Test-Path -LiteralPath $script:StatePath) {
            $state = Get-Content -LiteralPath $script:StatePath -Raw -Encoding UTF8 | ConvertFrom-Json
            $regions = @($state.regions)
            if ($regions.Count -eq 5) {
                return $regions
            }
        }
    }
    catch {}

    return Get-DefaultRegions
}

function Write-State {
    param(
        [string]$Status,
        [string]$Message,
        [int]$SelectedIndex = -1,
        [object[]]$Delays = $(Get-DefaultDelays),
        [object[]]$Regions = $(Get-DefaultRegions),
        [int]$TargetIndex = -1
    )

    $dir = Split-Path -Parent $script:StatePath
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }

    [pscustomobject]@{
        version = 1
        updatedAt = (Get-Date).ToString("o")
        operationId = $OperationId
        operation = $Operation
        status = $Status
        message = $Message
        selectedIndex = $SelectedIndex
        targetIndex = $TargetIndex
        delays = @($Delays)
        regions = @($Regions)
    } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $script:StatePath -Encoding UTF8
}

function Unquote-ConfigValue {
    param([string]$Value)

    if ($null -eq $Value) {
        return ""
    }

    return $Value.Trim().Trim([char]39).Trim([char]34)
}

function Get-UsNodes {
    if (-not (Test-Path -LiteralPath $script:ConfigPath)) {
        throw "missing config"
    }

    $lines = Get-Content -LiteralPath $script:ConfigPath -Encoding UTF8
    $pattern = '(?i)(\u7F8E\u56FD|\u7F8E\u570B|United\s*States|USA|US|\bU\.S\.?\b)'
    $nodes = New-Object System.Collections.Generic.List[string]
    $inProxies = $false

    foreach ($line in $lines) {
        if ($line -match '^proxies:\s*$') {
            $inProxies = $true
            continue
        }

        if ($inProxies -and $line -match '^[A-Za-z0-9_-]+:\s*') {
            break
        }

        if ($inProxies -and $line -match '^\s*-\s+name:\s*(.+?)\s*$') {
            $name = Unquote-ConfigValue $Matches[1]
            if ($name -match $pattern) {
                $nodes.Add($name)
            }
        }
    }

    return @($nodes | Select-Object -First 5)
}

function Get-RegionLabel {
    param([string]$NodeName)

    $text = $NodeName.ToLowerInvariant()
    $rules = @(
        @{ label = "SF Bay"; text = @("san jose", "sanjose", "santa clara", "fremont", "silicon", "bay area"); regex = @('\u6E7E\u533A', '\u7063\u5340', '\u5723\u4F55\u585E', '\u8056\u8377\u897F', '\u5F17\u91CC\u8499\u7279', '\u7845\u8C37') },
        @{ label = "LA"; text = @("los angeles", "losangeles", "la-", "la ", "lax"); regex = @('\u6D1B\u6749\u77F6', '\u6D1B\u6749\u78EF') },
        @{ label = "NY"; text = @("new york", "newyork", "ny-", "ny ", "nyc"); regex = @('\u7EBD\u7EA6', '\u7D10\u7D04') },
        @{ label = "SEA"; text = @("seattle", "sea-", "sea "); regex = @('\u897F\u96C5\u56FE', '\u897F\u96C5\u5716') },
        @{ label = "CHI"; text = @("chicago", "chi-", "chi "); regex = @('\u829D\u52A0\u54E5') },
        @{ label = "DAL"; text = @("dallas", "dal-", "dal "); regex = @('\u8FBE\u62C9\u65AF', '\u9054\u62C9\u65AF') },
        @{ label = "HOU"; text = @("houston", "hou-", "hou "); regex = @('\u4F11\u65AF\u987F', '\u4F11\u58EB\u987F', '\u4F11\u58EB\u9813') },
        @{ label = "MIA"; text = @("miami", "mia-", "mia "); regex = @('\u8FC8\u963F\u5BC6', '\u9081\u963F\u5BC6') },
        @{ label = "ATL"; text = @("atlanta", "atl-", "atl "); regex = @('\u4E9A\u7279\u5170\u5927', '\u4E9E\u7279\u862D\u5927') },
        @{ label = "VA"; text = @("ashburn", "virginia", "va-", "va "); regex = @('\u963F\u4EC0\u672C', '\u5F17\u5409\u5C3C\u4E9A', '\u5F17\u5409\u5C3C\u4E9E') },
        @{ label = "NJ"; text = @("new jersey", "newjersey", "secaucus", "nj-", "nj "); regex = @('\u65B0\u6CFD\u897F', '\u65B0\u6FA4\u897F') },
        @{ label = "PHX"; text = @("phoenix", "phx"); regex = @('\u51E4\u51F0\u57CE', '\u9CF3\u51F0\u57CE') },
        @{ label = "DEN"; text = @("denver", "den-", "den "); regex = @('\u4E39\u4F5B') },
        @{ label = "PDX"; text = @("portland", "pdx"); regex = @('\u6CE2\u7279\u5170', '\u6CE2\u7279\u862D') },
        @{ label = "LAS"; text = @("las vegas", "lasvegas", "las-", "las "); regex = @('\u62C9\u65AF\u7EF4\u52A0\u65AF', '\u62C9\u65AF\u7DAD\u52A0\u65AF') },
        @{ label = "SD"; text = @("san diego", "sandiego"); regex = @('\u5723\u5730\u4E9A\u54E5', '\u8056\u5730\u7259\u54E5') },
        @{ label = "BOS"; text = @("boston", "bos-", "bos "); regex = @('\u6CE2\u58EB\u987F', '\u6CE2\u58EB\u9813') }
    )

    foreach ($rule in $rules) {
        foreach ($pattern in $rule.text) {
            if ($text.Contains($pattern.ToLowerInvariant())) {
                return $rule.label
            }
        }
        foreach ($pattern in $rule.regex) {
            if ($NodeName -match $pattern) {
                return $rule.label
            }
        }
    }

    if ($text -match '\b(ca|california)\b') { return "CA" }
    if ($text -match '\b(tx|texas)\b') { return "TX" }
    if ($text -match '\b(fl|florida)\b') { return "FL" }
    if ($text -match '\b(wa|washington)\b') { return "WA" }

    return "US"
}

function Get-RegionLabels {
    param([string[]]$Nodes)

    $regions = @()
    foreach ($node in $Nodes) {
        $regions += (Get-RegionLabel -NodeName $node)
    }

    while ($regions.Count -lt 5) {
        $regions += "US"
    }

    return @($regions | Select-Object -First 5)
}

function Find-ByteCrlf {
    param([byte[]]$Bytes, [int]$Start)

    for ($i = $Start; $i -lt ($Bytes.Length - 1); $i++) {
        if ($Bytes[$i] -eq 13 -and $Bytes[$i + 1] -eq 10) {
            return $i
        }
    }

    return -1
}

function Find-HttpHeaderEnd {
    param([byte[]]$Bytes)

    for ($i = 0; $i -lt ($Bytes.Length - 3); $i++) {
        if ($Bytes[$i] -eq 13 -and $Bytes[$i + 1] -eq 10 -and $Bytes[$i + 2] -eq 13 -and $Bytes[$i + 3] -eq 10) {
            return $i
        }
    }

    return -1
}

function ConvertFrom-ChunkedBytes {
    param([byte[]]$Bytes)

    $position = 0
    $stream = New-Object System.IO.MemoryStream

    while ($position -lt $Bytes.Length) {
        $lineEnd = Find-ByteCrlf -Bytes $Bytes -Start $position
        if ($lineEnd -lt 0) {
            break
        }

        $sizeLine = [System.Text.Encoding]::ASCII.GetString($Bytes, $position, $lineEnd - $position)
        $sizeText = $sizeLine.Split(";")[0].Trim()
        if ([string]::IsNullOrWhiteSpace($sizeText)) {
            break
        }

        $size = [Convert]::ToInt32($sizeText, 16)
        $position = $lineEnd + 2
        if ($size -eq 0) {
            break
        }
        if ($position + $size -gt $Bytes.Length) {
            break
        }

        $stream.Write($Bytes, $position, $size)
        $position += $size
        if ($position + 1 -lt $Bytes.Length -and $Bytes[$position] -eq 13 -and $Bytes[$position + 1] -eq 10) {
            $position += 2
        }
    }

    return $stream.ToArray()
}

function Invoke-ClashPipeApi {
    param(
        [Parameter(Mandatory = $true)][string]$Method,
        [Parameter(Mandatory = $true)][string]$Path,
        [object]$Body
    )

    $pipe = New-Object System.IO.Pipes.NamedPipeClientStream(
        ".",
        $script:PipeName,
        [System.IO.Pipes.PipeDirection]::InOut,
        [System.IO.Pipes.PipeOptions]::None
    )

    try {
        $pipe.Connect(5000)

        $bodyText = ""
        if ($null -ne $Body) {
            $bodyText = $Body | ConvertTo-Json -Compress
        }
        $bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($bodyText)

        $headers = @(
            "$Method $Path HTTP/1.1",
            "Host: pipe",
            "Connection: close"
        )
        if ($bodyBytes.Length -gt 0) {
            $headers += "Content-Type: application/json"
            $headers += "Content-Length: $($bodyBytes.Length)"
        }

        $requestBytes = [System.Text.Encoding]::ASCII.GetBytes((($headers -join "`r`n") + "`r`n`r`n"))
        $pipe.Write($requestBytes, 0, $requestBytes.Length)
        if ($bodyBytes.Length -gt 0) {
            $pipe.Write($bodyBytes, 0, $bodyBytes.Length)
        }
        $pipe.Flush()

        $responseStream = New-Object System.IO.MemoryStream
        $buffer = New-Object byte[] 8192
        do {
            $read = $pipe.Read($buffer, 0, $buffer.Length)
            if ($read -gt 0) {
                $responseStream.Write($buffer, 0, $read)
            }
        } while ($read -gt 0)

        $responseBytes = $responseStream.ToArray()
        $headerEnd = Find-HttpHeaderEnd -Bytes $responseBytes
        if ($headerEnd -lt 0) {
            throw "bad pipe response"
        }

        $headerText = [System.Text.Encoding]::ASCII.GetString($responseBytes, 0, $headerEnd)
        $statusLine = ($headerText -split "`r`n" | Select-Object -First 1)
        if ($statusLine -notmatch '^HTTP/\d\.\d\s+2\d\d\b') {
            throw "pipe status failed"
        }

        $bodyStart = $headerEnd + 4
        $bodyLength = $responseBytes.Length - $bodyStart
        if ($bodyLength -le 0) {
            return [pscustomobject]@{}
        }

        $responseBody = New-Object byte[] $bodyLength
        [Array]::Copy($responseBytes, $bodyStart, $responseBody, 0, $bodyLength)
        if ($headerText -match '(?i)transfer-encoding:\s*chunked') {
            $responseBody = ConvertFrom-ChunkedBytes -Bytes $responseBody
        }

        $text = [System.Text.Encoding]::UTF8.GetString($responseBody)
        if ([string]::IsNullOrWhiteSpace($text)) {
            return [pscustomobject]@{}
        }

        return ($text | ConvertFrom-Json)
    }
    finally {
        try { $pipe.Dispose() } catch {}
    }
}

function Get-Selector {
    param([string[]]$Nodes)

    $data = Invoke-ClashPipeApi -Method "GET" -Path "/proxies"
    $best = $null

    foreach ($property in $data.proxies.PSObject.Properties) {
        $value = $property.Value
        if ([string]$value.type -notmatch '(?i)selector|select') {
            continue
        }

        $all = @($value.all)
        $matchCount = @($all | Where-Object { $Nodes -contains $_ }).Count
        if ($matchCount -le 0) {
            continue
        }

        if ($null -eq $best -or $matchCount -gt $best.Count) {
            $best = [pscustomobject]@{
                Name = $property.Name
                Count = $matchCount
                Now = [string]$value.now
            }
        }
    }

    if ($null -eq $best) {
        throw "no selector"
    }

    return $best
}

function Get-SelectedIndex {
    param(
        [string[]]$Nodes,
        [string]$CurrentNode
    )

    for ($i = 0; $i -lt $Nodes.Count; $i++) {
        if ($Nodes[$i] -eq $CurrentNode) {
            return $i
        }
    }

    return -1
}

function Test-NodeDelay {
    param([string]$NodeName)

    try {
        $path = "/proxies/" + [System.Uri]::EscapeDataString($NodeName) + "/delay?timeout=$script:DelayTimeout&url=" + [System.Uri]::EscapeDataString($script:DelayUrl)
        $result = Invoke-ClashPipeApi -Method "GET" -Path $path
        if ($null -ne $result.delay) {
            return ("{0} ms" -f [int]$result.delay)
        }
    }
    catch {}

    return "timeout"
}

try {
    Write-WorkerLog "Operation started: $Operation"
    $nodes = @(Get-UsNodes)
    if ($nodes.Count -ne 5) {
        throw "nodes: $($nodes.Count)"
    }

    $selector = Get-Selector -Nodes $nodes
    $selectedIndex = Get-SelectedIndex -Nodes $nodes -CurrentNode $selector.Now
    $delays = Read-ExistingDelays
    $regions = Get-RegionLabels -Nodes $nodes

    if ($Operation -eq "check") {
        for ($i = 0; $i -lt 5; $i++) {
            $delays[$i] = "..."
        }
        Write-State -Status "running" -Message "checking..." -SelectedIndex $selectedIndex -Delays $delays -Regions $regions

        for ($i = 0; $i -lt 5; $i++) {
            $delays[$i] = Test-NodeDelay -NodeName $nodes[$i]
            Write-State -Status "running" -Message ("checked {0}/5" -f ($i + 1)) -SelectedIndex $selectedIndex -Delays $delays -Regions $regions
        }

        $selector = Get-Selector -Nodes $nodes
        $selectedIndex = Get-SelectedIndex -Nodes $nodes -CurrentNode $selector.Now
        Write-State -Status "ok" -Message "ready" -SelectedIndex $selectedIndex -Delays $delays -Regions $regions
    }
    elseif ($Operation -eq "switch") {
        if ($Index -lt 0 -or $Index -ge $nodes.Count) {
            throw "bad index"
        }

        Write-State -Status "running" -Message "switching..." -SelectedIndex $selectedIndex -Delays $delays -Regions $regions -TargetIndex $Index
        $path = "/proxies/" + [System.Uri]::EscapeDataString($selector.Name)
        Invoke-ClashPipeApi -Method "PUT" -Path $path -Body @{ name = $nodes[$Index] } | Out-Null
        Start-Sleep -Milliseconds 300
        $selector = Get-Selector -Nodes $nodes
        $selectedIndex = Get-SelectedIndex -Nodes $nodes -CurrentNode $selector.Now
        Write-State -Status "ok" -Message ("US-{0} selected" -f ($Index + 1)) -SelectedIndex $selectedIndex -Delays $delays -Regions $regions
    }

    Write-WorkerLog "Operation completed: $Operation"
}
catch {
    $delays = Read-ExistingDelays
    $regions = Read-ExistingRegions
    Write-State -Status "error" -Message $_.Exception.Message -SelectedIndex -1 -Delays $delays -Regions $regions -TargetIndex $Index
    Write-WorkerLog "Operation failed: $Operation"
    exit 1
}
