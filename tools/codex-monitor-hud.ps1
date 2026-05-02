# Codex Monitor HUD
# Transparent always-on-top Windows HUD for read-only Windows/Clash monitoring
# and profile operations through a local JSON wrapper only.

[CmdletBinding()]
param(
    [string]$ApiScript = (Join-Path $PSScriptRoot "sample-dashboard-api.ps1"),
    [string]$LogPath = (Join-Path ([System.IO.Path]::GetTempPath()) "codex-monitor-hud.log"),
    [int]$ProxyPort = 7897,
    [string]$TrafficUrl = "http://127.0.0.1:9097/traffic",
    [string]$ProxyProcessName = "verge-mihomo"
)

$ErrorActionPreference = "Continue"

$script:ApiScript = $ApiScript
$script:LogPath = $LogPath
$script:ProxyPort = $ProxyPort
$script:TrafficUrl = $TrafficUrl
$script:ProxyProcessName = $ProxyProcessName
$script:Tick = 0
$script:LastCodexRefresh = [datetime]::MinValue
$script:LastCpuSample = $null
$script:LastClashIoSample = $null
$script:SingleInstanceMutex = $null

if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne [System.Threading.ApartmentState]::STA) {
    $self = $PSCommandPath
    Start-Process -FilePath "powershell.exe" -ArgumentList @(
        "-NoProfile",
        "-STA",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        $self
    ) -WindowStyle Hidden
    return
}

$createdNew = $false
$script:SingleInstanceMutex = New-Object System.Threading.Mutex($true, "Local\CodexMonitorHud", [ref]$createdNew)
if (-not $createdNew) {
    return
}

function Write-HudLog {
    param([string]$Message)

    try {
        $dir = Split-Path -Parent $script:LogPath
        if (-not (Test-Path -LiteralPath $dir)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }
        Add-Content -LiteralPath $script:LogPath -Encoding UTF8 -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $Message"
    }
    catch {
        # HUD logging must never break the overlay.
    }
}

try {
    Add-Type -AssemblyName PresentationFramework
    Add-Type -AssemblyName PresentationCore
    Add-Type -AssemblyName WindowsBase
}
catch {
    Write-HudLog "Failed to load WPF assemblies: $($_.Exception.Message)"
    throw
}

function ConvertTo-ArgumentString {
    param([string[]]$Arguments)

    return ($Arguments | ForEach-Object {
        if ($_ -match '\s|"' ) {
            '"' + ($_ -replace '"', '\"') + '"'
        }
        else {
            $_
        }
    }) -join ' '
}

function Invoke-JsonProcess {
    param(
        [Parameter(Mandatory = $true)][string]$Command,
        [string]$Profile
    )

    if (-not (Test-Path -LiteralPath $script:ApiScript)) {
        return [pscustomobject]@{
            ok = $false
            data = $null
            error = "Missing wrapper: $script:ApiScript"
        }
    }

    $args = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $script:ApiScript, $Command)
    if (-not [string]::IsNullOrWhiteSpace($Profile)) {
        $args += $Profile
    }

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = "powershell.exe"
    $psi.Arguments = ConvertTo-ArgumentString $args
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true

    try {
        $process = [System.Diagnostics.Process]::Start($psi)
        $stdout = $process.StandardOutput.ReadToEnd()
        $stderr = $process.StandardError.ReadToEnd()
        $finished = $process.WaitForExit(60000)

        if (-not $finished) {
            try { $process.Kill() } catch {}
            return [pscustomobject]@{ ok = $false; data = $null; error = "Command timed out: $Command $Profile" }
        }

        if ($process.ExitCode -ne 0) {
            $message = $(if ($stderr.Trim()) { $stderr.Trim() } else { $stdout.Trim() })
            return [pscustomobject]@{ ok = $false; data = $null; error = $message }
        }

        try {
            return ($stdout | ConvertFrom-Json)
        }
        catch {
            return [pscustomobject]@{ ok = $false; data = $null; error = "Invalid JSON from wrapper: $($_.Exception.Message)" }
        }
    }
    catch {
        return [pscustomobject]@{ ok = $false; data = $null; error = $_.Exception.Message }
    }
}

function Protect-MaskedKey {
    param([string]$Key)

    if ([string]::IsNullOrWhiteSpace($Key)) {
        return "<missing>"
    }

    if ($Key -match '^\*+') {
        return $Key
    }

    if ($Key.Length -le 4) {
        return "****"
    }

    return "****" + $Key.Substring($Key.Length - 4)
}

function Format-Rate {
    param([double]$Bytes)

    if ($Bytes -lt 0) {
        $Bytes = 0
    }

    if ($Bytes -lt 1024) {
        return ("{0:N0}B/s" -f $Bytes)
    }

    if ($Bytes -lt 1048576) {
        return ("{0:N0}K/s" -f ($Bytes / 1024))
    }

    return ("{0:N1}M/s" -f ($Bytes / 1048576))
}

function New-Brush {
    param([string]$Color)
    return New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString($Color))
}

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Codex Monitor HUD"
        Width="250"
        Height="1500"
        WindowStyle="None"
        ResizeMode="NoResize"
        AllowsTransparency="True"
        Background="Transparent"
        Topmost="True"
        ShowInTaskbar="False"
        FontFamily="Consolas"
        FontWeight="Bold">
  <Window.Resources>
    <SolidColorBrush x:Key="HudGreen" Color="#CC48FF9A"/>
    <SolidColorBrush x:Key="HudGreenStrong" Color="#CC48FF9A"/>
    <SolidColorBrush x:Key="HudGreenDim" Color="#CC48FF9A"/>
    <SolidColorBrush x:Key="HudWhite" Color="#CC48FF9A"/>
    <SolidColorBrush x:Key="HudPink" Color="#CCFF2F92"/>
    <SolidColorBrush x:Key="HudWarn" Color="#CC48FF9A"/>
    <SolidColorBrush x:Key="HudError" Color="#CC48FF9A"/>
    <Style TargetType="{x:Type TextBlock}">
      <Setter Property="FontWeight" Value="Bold"/>
    </Style>
    <Style x:Key="HudButton" TargetType="{x:Type Button}">
      <Setter Property="Foreground" Value="{StaticResource HudGreenStrong}"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderBrush" Value="#CC48FF9A"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="8,3"/>
      <Setter Property="Margin" Value="4,3,0,3"/>
      <Setter Property="MinWidth" Value="70"/>
      <Setter Property="Height" Value="34"/>
      <Setter Property="FontFamily" Value="Consolas"/>
      <Setter Property="FontSize" Value="16"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="{x:Type Button}">
            <Border x:Name="Border"
                    CornerRadius="3"
                    Background="{TemplateBinding Background}"
                    BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}">
              <ContentPresenter HorizontalAlignment="Center"
                                VerticalAlignment="Center"
                                Margin="{TemplateBinding Padding}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Border" Property="Background" Value="Transparent"/>
                <Setter Property="Foreground" Value="#CC48FF9A"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Border" Property="Background" Value="Transparent"/>
                <Setter Property="BorderBrush" Value="#CC48FF9A"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Foreground" Value="#CC48FF9A"/>
                <Setter Property="BorderBrush" Value="#CC48FF9A"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="HudCloseButton" TargetType="{x:Type Button}">
      <Setter Property="Foreground" Value="{StaticResource HudGreenStrong}"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderBrush" Value="#CC48FF9A"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="0"/>
      <Setter Property="Margin" Value="0"/>
      <Setter Property="Width" Value="26"/>
      <Setter Property="Height" Value="26"/>
      <Setter Property="MinWidth" Value="26"/>
      <Setter Property="FontFamily" Value="Consolas"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="{x:Type Button}">
            <Border x:Name="Border"
                    CornerRadius="3"
                    Background="{TemplateBinding Background}"
                    BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Border" Property="Background" Value="Transparent"/>
                <Setter Property="Foreground" Value="#CC48FF9A"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Border" Property="Background" Value="Transparent"/>
                <Setter Property="BorderBrush" Value="#CC48FF9A"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Grid x:Name="Root" Background="Transparent">
    <StackPanel Margin="0" Background="Transparent">
      <Grid x:Name="HeaderBar"
            Margin="0,0,0,8"
            Background="Transparent"
            Cursor="SizeAll">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="64"/>
        </Grid.ColumnDefinitions>
        <TextBlock x:Name="TitleText"
                   Text="Codex Monitor"
                   Foreground="{StaticResource HudPink}"
                   FontSize="26"
                   FontWeight="Bold"
                   LineHeight="30"
                   Cursor="SizeAll"/>
        <StackPanel Grid.Column="1"
                    Orientation="Horizontal"
                    HorizontalAlignment="Right"
                    VerticalAlignment="Top">
          <Button x:Name="MinimizeButton"
                  Content="-"
                  Margin="0,0,4,0"
                  Style="{StaticResource HudCloseButton}"/>
          <Button x:Name="CloseButton"
                Grid.Column="1"
                Content="X"
                Margin="0,0,2,0"
                Style="{StaticResource HudCloseButton}"/>
        </StackPanel>
      </Grid>

      <TextBlock x:Name="ProfileText" Text="profile ..." Foreground="{StaticResource HudGreenStrong}" FontSize="22" FontWeight="Bold" Margin="0,0,0,4"/>
      <TextBlock x:Name="ModelText" Text="model ..." Foreground="{StaticResource HudGreen}" FontSize="20" FontWeight="Bold" Margin="0,0,0,4"/>
      <TextBlock x:Name="KeyText" Text="key ..." Foreground="{StaticResource HudGreen}" FontSize="20" FontWeight="Bold" Margin="0,0,0,4"/>
      <TextBlock x:Name="BaseUrlText" Text="base ..." Foreground="{StaticResource HudGreenDim}" FontSize="15" FontWeight="Bold" TextWrapping="Wrap" Margin="0,0,0,14"/>

      <Border Height="1" Background="{StaticResource HudGreenDim}" Margin="0,0,0,10"/>
      <TextBlock Text="WIN" Foreground="{StaticResource HudGreenStrong}" FontSize="20" FontWeight="Bold" Margin="0,0,0,6"/>
      <TextBlock x:Name="CpuText" Text="CPU --" Foreground="{StaticResource HudPink}" FontSize="24" FontWeight="Bold" Margin="0,0,0,4"/>
      <TextBlock x:Name="MemText" Text="MEM --" Foreground="{StaticResource HudGreenStrong}" FontSize="24" FontWeight="Bold" Margin="0,0,0,4"/>
      <TextBlock x:Name="RamText" Text="RAM --" Foreground="{StaticResource HudGreen}" FontSize="20" FontWeight="Bold" Margin="0,0,0,4"/>
      <TextBlock x:Name="VmText" Text="VM --" Foreground="{StaticResource HudGreenDim}" FontSize="17" FontWeight="Bold" Margin="0,0,0,14"/>

      <Border Height="1" Background="{StaticResource HudGreenDim}" Margin="0,0,0,10"/>
      <TextBlock Text="CLASH" Foreground="{StaticResource HudGreenStrong}" FontSize="20" FontWeight="Bold" Margin="0,0,0,6"/>
      <TextBlock x:Name="ClashStateText" Text="RUN ..." Foreground="{StaticResource HudGreenStrong}" FontSize="20" FontWeight="Bold" Margin="0,0,0,4"/>
      <TextBlock x:Name="UpText" Text="UP --" Foreground="{StaticResource HudGreen}" FontSize="20" FontWeight="Bold" Margin="0,0,0,4"/>
      <TextBlock x:Name="DownText" Text="DOWN --" Foreground="{StaticResource HudPink}" FontSize="24" FontWeight="Bold" Margin="0,0,0,4"/>
      <TextBlock x:Name="ProxyText" Text="proxy ..." Foreground="{StaticResource HudGreenDim}" FontSize="17" FontWeight="Bold" Margin="0,0,0,14"/>

      <Border Height="1" Background="{StaticResource HudGreenDim}" Margin="0,0,0,10"/>
      <TextBlock Text="CODEX" Foreground="{StaticResource HudGreenStrong}" FontSize="20" FontWeight="Bold" Margin="0,0,0,6"/>

      <StackPanel Margin="0,0,0,5">
        <TextBlock x:Name="PrimaryName" Text="primary" Foreground="{StaticResource HudGreen}" FontSize="18" FontWeight="Bold" Margin="0,0,0,3"/>
        <TextBlock x:Name="PrimaryMeta" Text="local fallback" Foreground="{StaticResource HudGreenDim}" FontSize="15" FontWeight="Bold" TextWrapping="Wrap"/>
        <Button x:Name="PrimaryRestoreButton" Content="Restore" HorizontalAlignment="Left" Style="{StaticResource HudButton}"/>
      </StackPanel>

      <StackPanel Margin="0,0,0,5">
        <TextBlock x:Name="RemoteAName" Text="remote-a" Foreground="{StaticResource HudGreen}" FontSize="18" FontWeight="Bold" Margin="0,0,0,3"/>
        <TextBlock x:Name="RemoteAMeta" Text="model ****" Foreground="{StaticResource HudGreenDim}" FontSize="15" FontWeight="Bold" TextWrapping="Wrap"/>
        <WrapPanel>
          <Button x:Name="RemoteASwitchButton" Content="Switch" Style="{StaticResource HudButton}"/>
          <Button x:Name="RemoteATestButton" Content="Test" Style="{StaticResource HudButton}"/>
          <Button x:Name="RemoteACallButton" Content="Call" Style="{StaticResource HudButton}"/>
        </WrapPanel>
      </StackPanel>

      <StackPanel Margin="0,0,0,6">
        <TextBlock x:Name="RemoteBName" Text="remote-b" Foreground="{StaticResource HudGreen}" FontSize="18" FontWeight="Bold" Margin="0,0,0,3"/>
        <TextBlock x:Name="RemoteBMeta" Text="model ****" Foreground="{StaticResource HudGreenDim}" FontSize="15" FontWeight="Bold" TextWrapping="Wrap"/>
        <WrapPanel>
          <Button x:Name="RemoteBSwitchButton" Content="Switch" Style="{StaticResource HudButton}"/>
          <Button x:Name="RemoteBTestButton" Content="Test" Style="{StaticResource HudButton}"/>
          <Button x:Name="RemoteBCallButton" Content="Call" Style="{StaticResource HudButton}"/>
        </WrapPanel>
      </StackPanel>

      <TextBlock x:Name="ActionText" Text="ready" Foreground="{StaticResource HudGreenDim}" FontSize="15" FontWeight="Bold" TextWrapping="Wrap"/>
    </StackPanel>
  </Grid>
</Window>
'@

try {
    $reader = New-Object System.Xml.XmlNodeReader ([xml]$xaml)
    $window = [Windows.Markup.XamlReader]::Load($reader)
}
catch {
    Write-HudLog "Failed to load XAML: $($_.Exception.Message)"
    throw
}

function Get-Control {
    param([string]$Name)
    return $window.FindName($Name)
}

function Set-Text {
    param(
        [string]$Name,
        [string]$Value,
        [string]$Color
    )

    $control = Get-Control $Name
    if ($null -eq $control) {
        return
    }

    $control.Text = $Value
    if (-not [string]::IsNullOrWhiteSpace($Color)) {
        $control.Foreground = New-Brush $Color
    }
}

function Set-Action {
    param(
        [string]$Message,
        [switch]$Error
    )

    Set-Text "ActionText" $Message $(if ($Error) { "#CC48FF9A" } else { "#CC48FF9A" })
}

function Pump-Hud {
    try {
        $callback = [System.Action]{}
        $window.Dispatcher.Invoke(
            $callback,
            [System.Windows.Threading.DispatcherPriority]::Background
        )
    }
    catch {}
}

function Set-HudButtonVisual {
    param(
        [string]$Name,
        [ValidateSet("normal", "working")][string]$State = "normal"
    )

    if ([string]::IsNullOrWhiteSpace($Name)) {
        return
    }

    $button = Get-Control $Name
    if ($null -eq $button) {
        return
    }

    $color = if ($State -eq "working") { "#CCFF2F92" } else { "#CC48FF9A" }
    $button.Foreground = New-Brush $color
    $button.BorderBrush = New-Brush $color
}

function Get-WindowsMetrics {
    try {
        $now = Get-Date
        $cpuCount = [Environment]::ProcessorCount
        $totalProcessCpu = 0.0
        try {
            $totalProcessCpu = [double]((Get-Process -ErrorAction Stop | Measure-Object -Property CPU -Sum).Sum)
        }
        catch {
            $totalProcessCpu = 0.0
        }

        $cpu = $null
        if ($null -ne $script:LastCpuSample -and $cpuCount -gt 0) {
            $elapsed = ($now - $script:LastCpuSample.Time).TotalSeconds
            $cpuDelta = $totalProcessCpu - $script:LastCpuSample.TotalCpu
            if ($elapsed -gt 0 -and $cpuDelta -ge 0) {
                $cpu = [math]::Round([math]::Min(100, [math]::Max(0, ($cpuDelta / ($elapsed * $cpuCount)) * 100)), 0)
            }
        }
        $script:LastCpuSample = [pscustomobject]@{
            Time = $now
            TotalCpu = $totalProcessCpu
        }

        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        $totalGb = [double]$os.TotalVisibleMemorySize / 1MB
        $freeGb = [double]$os.FreePhysicalMemory / 1MB
        $usedPct = 0
        if ($totalGb -gt 0) {
            $usedPct = [math]::Round((($totalGb - $freeGb) / $totalGb) * 100, 0)
        }

        $freeVirtualGb = [double]$os.FreeVirtualMemory / 1MB
        $vmState = $(if ($freeVirtualGb -lt 2) { "LOW" } elseif ($freeVirtualGb -lt 5) { "WATCH" } else { "OK" })

        return [ordered]@{
            ok = $true
            cpu = $cpu
            mem = $usedPct
            freeRam = $freeGb
            freeVirtual = $freeVirtualGb
            vmState = $vmState
        }
    }
    catch {
        return [ordered]@{ ok = $false; error = $_.Exception.Message }
    }
}

function Get-ClashTraffic {
    $running = $false
    $proxyListen = $false
    $up = $null
    $down = $null
    $source = "none"
    $errorMessage = ""

    try {
        $running = $null -ne (Get-Process -Name "clash-verge", $script:ProxyProcessName -ErrorAction SilentlyContinue | Select-Object -First 1)
    }
    catch {}

    try {
        $proxyListen = $null -ne (Get-NetTCPConnection -State Listen -LocalPort $script:ProxyPort -ErrorAction SilentlyContinue | Select-Object -First 1)
    }
    catch {}

    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = "curl.exe"
        $psi.Arguments = "--silent --no-buffer --max-time 1 $script:TrafficUrl"
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true

        $process = [System.Diagnostics.Process]::Start($psi)
        $stdout = $process.StandardOutput.ReadToEnd()
        $stderr = $process.StandardError.ReadToEnd()
        $finished = $process.WaitForExit(1500)
        if (-not $finished) {
            try { $process.Kill() } catch {}
        }

        $lines = @($stdout -split "`r?`n" | Where-Object { $_ -match '^\s*\{' })
        if ($lines.Count -gt 0) {
            $sample = $lines[$lines.Count - 1] | ConvertFrom-Json
            $up = [double]$sample.up
            $down = [double]$sample.down
            $source = "api"
        }
        elseif (-not [string]::IsNullOrWhiteSpace($stderr)) {
            $errorMessage = $stderr.Trim()
        }
    }
    catch {
        $errorMessage = $_.Exception.Message
    }

    if ($null -eq $up -or $null -eq $down) {
        try {
            $proc = Get-CimInstance Win32_Process -Filter "Name = '$($script:ProxyProcessName).exe'" -ErrorAction Stop | Select-Object -First 1
            if ($null -ne $proc) {
                $now = Get-Date
                $read = [double]$proc.ReadTransferCount
                $write = [double]$proc.WriteTransferCount

                if ($null -ne $script:LastClashIoSample) {
                    $elapsed = ($now - $script:LastClashIoSample.Time).TotalSeconds
                    if ($elapsed -gt 0) {
                        $readDelta = $read - $script:LastClashIoSample.Read
                        $writeDelta = $write - $script:LastClashIoSample.Write
                        $down = [math]::Max(0, $readDelta / $elapsed)
                        $up = [math]::Max(0, $writeDelta / $elapsed)
                        $source = "io"
                    }
                }

                $script:LastClashIoSample = [pscustomobject]@{
                    Time = $now
                    Read = $read
                    Write = $write
                }
            }
        }
        catch {
            if ([string]::IsNullOrWhiteSpace($errorMessage)) {
                $errorMessage = $_.Exception.Message
            }
        }
    }

    return [ordered]@{
        running = $running
        proxyListen = $proxyListen
        up = $up
        down = $down
        source = $source
        error = $errorMessage
    }
}

function Update-WindowsPanel {
    $metrics = Get-WindowsMetrics
    if (-not $metrics.ok) {
        Set-Text "CpuText" "CPU ERR" "#CCFF2F92"
        Set-Text "MemText" "MEM ERR" "#CC48FF9A"
        Set-Text "RamText" "RAM --" "#CC48FF9A"
        Set-Text "VmText" "VM --" "#CC48FF9A"
        return
    }

    if ($null -eq $metrics.cpu) {
        Set-Text "CpuText" "CPU ..." "#CCFF2F92"
    }
    else {
        Set-Text "CpuText" ("CPU {0}%" -f $metrics.cpu) "#CCFF2F92"
    }
    Set-Text "MemText" ("MEM {0}%" -f $metrics.mem) "#CC48FF9A"
    Set-Text "RamText" ("RAM {0:N1}G" -f $metrics.freeRam) "#CC48FF9A"
    Set-Text "VmText" ("VM {0} {1:N1}G" -f $metrics.vmState, $metrics.freeVirtual) "#CC48FF9A"
}

function Update-ClashPanel {
    $traffic = Get-ClashTraffic
    $runText = $(if ($traffic.running) { "RUN" } else { "OFF" })
    $listenText = $(if ($traffic.proxyListen) { ("{0} ON" -f $script:ProxyPort) } else { ("{0} OFF" -f $script:ProxyPort) })

    Set-Text "ClashStateText" $runText "#CC48FF9A"
    Set-Text "ProxyText" $listenText "#CC48FF9A"

    if ($null -ne $traffic.up -and $null -ne $traffic.down) {
        Set-Text "UpText" ("UP {0}" -f (Format-Rate $traffic.up)) "#CC48FF9A"
        Set-Text "DownText" ("DOWN {0}" -f (Format-Rate $traffic.down)) "#CCFF2F92"
    }
    else {
        Set-Text "UpText" "UP --" "#CC48FF9A"
        Set-Text "DownText" "DOWN --" "#CCFF2F92"
    }

    if ($traffic.source -eq "io") {
        Set-Text "ProxyText" ($listenText + " IO") "#CC48FF9A"
    }
    elseif ($traffic.source -eq "api") {
        Set-Text "ProxyText" ($listenText + " API") "#CC48FF9A"
    }
}

function Set-ProfileHighlight {
    param([string]$EffectiveProfile)

    $map = @{
        primary = "PrimaryName"
        "remote-a" = "RemoteAName"
        "remote-b" = "RemoteBName"
    }

    foreach ($key in $map.Keys) {
        $name = $map[$key]
        $color = $(if ($key -eq $EffectiveProfile) { "#CCFF2F92" } else { "#CC48FF9A" })
        Set-Text $name $key $color
    }
}

function Update-ProfileMeta {
    param($Profiles)

    foreach ($profile in @($Profiles)) {
        $key = Protect-MaskedKey ([string]$profile.openAIKey)
        $model = [string]$profile.model
        if ([string]::IsNullOrWhiteSpace($model)) {
            $model = "local"
        }
        $meta = ("{0} {1}" -f $model, $key)

        switch ([string]$profile.name) {
            "primary" { Set-Text "PrimaryMeta" $meta "#CC48FF9A" }
            "remote-a" { Set-Text "RemoteAMeta" $meta "#CC48FF9A" }
            "remote-b" { Set-Text "RemoteBMeta" $meta "#CC48FF9A" }
        }
    }
}

function Refresh-CodexPanel {
    $status = Invoke-JsonProcess -Command "status-json"
    if (-not $status.ok) {
        Set-Action ("status error: {0}" -f $status.error) -Error
        return
    }

    $data = $status.data
    $effective = [string]$data.effectiveProfile
    $model = [string]$data.model
    $baseUrl = [string]$data.baseUrl
    $key = Protect-MaskedKey ([string]$data.openAIKey)

    Set-Text "ProfileText" $effective $(if ($effective -eq "remote-a") { "#CCFF2F92" } else { "#CC48FF9A" })
    Set-Text "ModelText" $model "#CC48FF9A"
    Set-Text "KeyText" $key "#CC48FF9A"
    Set-Text "BaseUrlText" $baseUrl "#CC48FF9A"
    Set-ProfileHighlight $effective

    $list = Invoke-JsonProcess -Command "list-json"
    if ($list.ok) {
        Update-ProfileMeta $list.data.profiles
    }
    else {
        Set-Action ("list error: {0}" -f $list.error) -Error
    }

    $script:LastCodexRefresh = Get-Date
}

function Run-CodexAction {
    param(
        [Parameter(Mandatory = $true)][string]$Command,
        [Parameter(Mandatory = $true)][string]$Profile,
        [string]$ButtonName = ""
    )

    Set-HudButtonVisual -Name $ButtonName -State "working"
    Set-Action ("{0} {1} ..." -f $Command.Replace("-json", ""), $Profile)
    Write-HudLog "Codex action started: $Command $Profile"
    Pump-Hud

    $result = Invoke-JsonProcess -Command $Command -Profile $Profile
    if ($result.ok) {
        Set-Action ("ok: {0} {1}" -f $Command.Replace("-json", ""), $Profile)
        Write-HudLog "Codex action ok: $Command $Profile"
    }
    else {
        Set-Action ("error: {0}" -f $result.error) -Error
        Write-HudLog "Codex action failed: $Command $Profile"
    }

    Refresh-CodexPanel
    Set-HudButtonVisual -Name $ButtonName -State "normal"
    Pump-Hud
}

(Get-Control "MinimizeButton").Add_Click({ $window.WindowState = [System.Windows.WindowState]::Minimized })
(Get-Control "CloseButton").Add_Click({ $window.Close() })
(Get-Control "PrimaryRestoreButton").Add_Click({ Run-CodexAction -Command "switch-json" -Profile "primary" -ButtonName "PrimaryRestoreButton" })
(Get-Control "RemoteASwitchButton").Add_Click({ Run-CodexAction -Command "switch-json" -Profile "remote-a" -ButtonName "RemoteASwitchButton" })
(Get-Control "RemoteATestButton").Add_Click({ Run-CodexAction -Command "test-json" -Profile "remote-a" -ButtonName "RemoteATestButton" })
(Get-Control "RemoteACallButton").Add_Click({ Run-CodexAction -Command "call-json" -Profile "remote-a" -ButtonName "RemoteACallButton" })
(Get-Control "RemoteBSwitchButton").Add_Click({ Run-CodexAction -Command "switch-json" -Profile "remote-b" -ButtonName "RemoteBSwitchButton" })
(Get-Control "RemoteBTestButton").Add_Click({ Run-CodexAction -Command "test-json" -Profile "remote-b" -ButtonName "RemoteBTestButton" })
(Get-Control "RemoteBCallButton").Add_Click({ Run-CodexAction -Command "call-json" -Profile "remote-b" -ButtonName "RemoteBCallButton" })

function Test-IsButtonSource {
    param($Source)

    $current = $Source
    while ($null -ne $current) {
        if ($current -is [System.Windows.Controls.Button]) {
            return $true
        }

        try {
            $current = [System.Windows.Media.VisualTreeHelper]::GetParent($current)
        }
        catch {
            return $false
        }
    }

    return $false
}

function Start-HeaderDrag {
    param($Sender, $Args)

    if ($null -ne $Args -and (Test-IsButtonSource $Args.OriginalSource)) {
        return
    }

    try {
        $window.DragMove()
    }
    catch {}
}

(Get-Control "HeaderBar").Add_MouseLeftButtonDown({
    param($sender, $eventArgs)
    Start-HeaderDrag -Sender $sender -Args $eventArgs
})

$window.Add_MouseRightButtonUp({
    $window.Close()
})

$window.Add_SourceInitialized({
    try {
        $workArea = [System.Windows.SystemParameters]::WorkArea
        $window.Left = $workArea.Right - $window.Width - 18
        $window.Top = $workArea.Top + 88
    }
    catch {}
})

$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(2)
$timer.Add_Tick({
    try {
        Update-WindowsPanel
        if (($script:Tick % 2) -eq 0) {
            Update-ClashPanel
        }
        if (((Get-Date) - $script:LastCodexRefresh).TotalSeconds -gt 20) {
            Refresh-CodexPanel
        }
        $script:Tick++
    }
    catch {
        Set-Action ("tick error: {0}" -f $_.Exception.Message) -Error
        Write-HudLog "Tick error: $($_.Exception.Message)"
    }
})

Update-WindowsPanel
Update-ClashPanel
Refresh-CodexPanel
$timer.Start()

Write-HudLog "HUD started"
[void]$window.ShowDialog()
Write-HudLog "HUD stopped"
try {
    $script:SingleInstanceMutex.ReleaseMutex()
    $script:SingleInstanceMutex.Dispose()
}
catch {}
