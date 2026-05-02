# Clash US Nodes HUD
# Transparent always-on-top HUD. The UI never calls Clash directly; it starts
# a background worker and polls a safe JSON state file.

[CmdletBinding()]
param(
    [string]$WorkerScript = (Join-Path $PSScriptRoot "clash-us-nodes-worker.ps1"),
    [string]$StatePath = (Join-Path ([System.IO.Path]::GetTempPath()) "clash-us-nodes-hud-state.json"),
    [string]$LogPath = (Join-Path ([System.IO.Path]::GetTempPath()) "clash-us-nodes-hud.log")
)

$ErrorActionPreference = "Continue"

$script:WorkerScript = $WorkerScript
$script:StatePath = $StatePath
$script:LogPath = $LogPath
$script:NodeCards = @{}
$script:LastStateWriteTimeUtc = [datetime]::MinValue
$script:SingleInstanceMutex = $null
$script:CurrentOperationId = ""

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
$script:SingleInstanceMutex = New-Object System.Threading.Mutex($true, "Local\ClashUsNodesHud", [ref]$createdNew)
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
    catch {}
}

try {
    Add-Type -AssemblyName PresentationFramework
    Add-Type -AssemblyName PresentationCore
    Add-Type -AssemblyName WindowsBase
}
catch {
    Write-HudLog "Failed to load WPF assemblies."
    throw
}

function New-Brush {
    param([string]$Color)
    return New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString($Color))
}

function Get-Control {
    param([string]$Name)
    return $window.FindName($Name)
}

function Set-Status {
    param([string]$Message)

    $status = Get-Control "StatusText"
    if ($null -ne $status) {
        $status.Text = $Message
    }
}

function Set-NodeVisual {
    param(
        [int]$Index,
        [string]$State,
        [string]$DelayText
    )

    if (-not $script:NodeCards.ContainsKey($Index)) {
        return
    }

    $entry = $script:NodeCards[$Index]
    $green = "#CC48FF9A"
    $pink = "#CCFF2F92"
    $color = $(if ($State -eq "selected" -or $State -eq "working") { $pink } else { $green })

    $entry.Button.BorderBrush = New-Brush $color
    $entry.Name.Foreground = New-Brush $color
    $entry.Delay.Foreground = New-Brush $color
    if (-not [string]::IsNullOrWhiteSpace($DelayText)) {
        $entry.Delay.Text = $DelayText
    }
}

function Set-AllCardsEnabled {
    param([bool]$Enabled)

    foreach ($entry in $script:NodeCards.Values) {
        $entry.Button.IsEnabled = $Enabled
    }

    $check = Get-Control "CheckAllButton"
    if ($null -ne $check) {
        $check.IsEnabled = $Enabled
    }
}

function Set-CheckButtonVisual {
    param([string]$State)

    $check = Get-Control "CheckAllButton"
    if ($null -eq $check) {
        return
    }

    $color = $(if ($State -eq "working") { "#CCFF2F92" } else { "#CC48FF9A" })
    $check.Foreground = New-Brush $color
    $check.BorderBrush = New-Brush $color
}

function Get-DefaultDelays {
    return @("-- ms", "-- ms", "-- ms", "-- ms", "-- ms")
}

function Get-CurrentDelays {
    $delays = @()
    for ($i = 0; $i -lt 5; $i++) {
        if ($script:NodeCards.ContainsKey($i)) {
            $text = [string]$script:NodeCards[$i].Delay.Text
            if ([string]::IsNullOrWhiteSpace($text)) {
                $text = "-- ms"
            }
            $delays += $text
        }
        else {
            $delays += "-- ms"
        }
    }

    return $delays
}

function Write-LocalState {
    param(
        [string]$Operation,
        [string]$Status,
        [string]$Message,
        [int]$SelectedIndex,
        [object[]]$Delays
    )

    try {
        $dir = Split-Path -Parent $script:StatePath
        if (-not (Test-Path -LiteralPath $dir)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }

        [pscustomobject]@{
            version = 1
            updatedAt = (Get-Date).ToString("o")
            operationId = $script:CurrentOperationId
            operation = $Operation
            status = $Status
            message = $Message
            selectedIndex = $SelectedIndex
            delays = @($Delays)
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $script:StatePath -Encoding UTF8
    }
    catch {
        Write-HudLog "Failed to write local state."
    }
}

function Apply-HudState {
    param([object]$State)

    if ($null -eq $State) {
        return
    }

    $delays = @($State.delays)
    if ($delays.Count -lt 5) {
        $delays = Get-DefaultDelays
    }

    for ($i = 0; $i -lt 5; $i++) {
        $cardState = "normal"
        if ([int]$State.selectedIndex -eq $i) {
            $cardState = "selected"
        }
        if ($State.status -eq "running" -and $State.operation -eq "switch" -and [int]$State.targetIndex -eq $i) {
            $cardState = "working"
        }
        Set-NodeVisual -Index $i -State $cardState -DelayText ([string]$delays[$i])
    }

    Set-Status ([string]$State.message)
    Set-CheckButtonVisual $(if ($State.status -eq "running" -and $State.operation -eq "check") { "working" } else { "normal" })
    Set-AllCardsEnabled ($State.status -ne "running")
}

function Poll-HudState {
    try {
        if (-not (Test-Path -LiteralPath $script:StatePath)) {
            return
        }

        $item = Get-Item -LiteralPath $script:StatePath
        if ($item.LastWriteTimeUtc -le $script:LastStateWriteTimeUtc) {
            return
        }

        $script:LastStateWriteTimeUtc = $item.LastWriteTimeUtc
        $state = Get-Content -LiteralPath $script:StatePath -Raw -Encoding UTF8 | ConvertFrom-Json
        Apply-HudState -State $state
    }
    catch {
        Set-Status "state read failed"
        Write-HudLog "State read failed."
    }
}

function Start-HudOperation {
    param(
        [Parameter(Mandatory = $true)][ValidateSet("check", "switch")][string]$Operation,
        [int]$Index = -1
    )

    if (-not (Test-Path -LiteralPath $script:WorkerScript)) {
        Set-Status "missing worker"
        Write-HudLog "Missing worker script."
        return
    }

    $script:CurrentOperationId = [guid]::NewGuid().ToString("N")
    $delays = @(Get-CurrentDelays)
    $message = $(if ($Operation -eq "check") { "checking..." } else { "switching..." })

    if ($Operation -eq "check") {
        Set-CheckButtonVisual "working"
        for ($i = 0; $i -lt 5; $i++) {
            $delays[$i] = "..."
            Set-NodeVisual -Index $i -State "working" -DelayText "..."
        }
    }
    elseif ($Index -ge 0 -and $Index -lt 5) {
        Set-CheckButtonVisual "normal"
        Set-NodeVisual -Index $Index -State "working" -DelayText $delays[$Index]
    }

    Set-Status $message
    Set-AllCardsEnabled $false
    Write-LocalState -Operation $Operation -Status "running" -Message $message -SelectedIndex -1 -Delays $delays
    Write-HudLog "Operation started: $Operation"

    $args = @(
        "-NoProfile",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        $script:WorkerScript,
        "-Operation",
        $Operation,
        "-Index",
        [string]$Index,
        "-OperationId",
        $script:CurrentOperationId,
        "-StatePath",
        $script:StatePath
    )

    try {
        Start-Process -FilePath "powershell.exe" -ArgumentList $args -WindowStyle Hidden -WorkingDirectory $PSScriptRoot | Out-Null
    }
    catch {
        Set-AllCardsEnabled $true
        Set-Status "worker start failed"
        Write-HudLog "Worker start failed."
    }
}

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="US Nodes HUD"
        Width="250"
        SizeToContent="Height"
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
    <SolidColorBrush x:Key="HudPink" Color="#CCFF2F92"/>
    <Style TargetType="{x:Type TextBlock}">
      <Setter Property="FontWeight" Value="Bold"/>
    </Style>
    <Style x:Key="HudButton" TargetType="{x:Type Button}">
      <Setter Property="Foreground" Value="{StaticResource HudGreen}"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderBrush" Value="#CC48FF9A"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="8,3"/>
      <Setter Property="Margin" Value="4,3,0,3"/>
      <Setter Property="MinWidth" Value="70"/>
      <Setter Property="Height" Value="34"/>
      <Setter Property="FontFamily" Value="Consolas"/>
      <Setter Property="FontSize" Value="16"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="{x:Type Button}">
            <Border x:Name="Border" CornerRadius="3" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="{TemplateBinding Padding}"/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="HudCloseButton" TargetType="{x:Type Button}">
      <Setter Property="Foreground" Value="{StaticResource HudGreen}"/>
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
            <Border CornerRadius="3" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="NodeCardButton" TargetType="{x:Type Button}">
      <Setter Property="Foreground" Value="{StaticResource HudGreen}"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderBrush" Value="#CC48FF9A"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="0"/>
      <Setter Property="Margin" Value="3"/>
      <Setter Property="Width" Value="74"/>
      <Setter Property="Height" Value="58"/>
      <Setter Property="FontFamily" Value="Consolas"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="{x:Type Button}">
            <Border CornerRadius="3" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Grid Background="Transparent">
    <StackPanel Background="Transparent">
      <Grid Margin="0,0,0,8">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="64"/>
        </Grid.ColumnDefinitions>
        <TextBlock x:Name="TitleText" Text="US Nodes" Foreground="{StaticResource HudPink}" FontSize="26" FontWeight="Bold" LineHeight="30" Cursor="SizeAll"/>
        <StackPanel Grid.Column="1" Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Top">
          <Button x:Name="MinimizeButton" Content="-" Margin="0,0,4,0" Style="{StaticResource HudCloseButton}"/>
          <Button x:Name="CloseButton" Content="X" Margin="0,0,2,0" Style="{StaticResource HudCloseButton}"/>
        </StackPanel>
      </Grid>
      <Button x:Name="CheckAllButton" Content="Check All" HorizontalAlignment="Left" Style="{StaticResource HudButton}"/>
      <UniformGrid x:Name="NodesGrid" Columns="3" Rows="2" Margin="0,8,0,6"/>
      <TextBlock x:Name="StatusText" Text="ready" Foreground="{StaticResource HudGreen}" FontSize="15" FontWeight="Bold" TextWrapping="Wrap"/>
    </StackPanel>
  </Grid>
</Window>
'@

try {
    $reader = New-Object System.Xml.XmlNodeReader ([xml]$xaml)
    $window = [Windows.Markup.XamlReader]::Load($reader)
}
catch {
    Write-HudLog "Failed to load XAML."
    throw
}

function New-NodeCard {
    param([int]$Index)

    $button = New-Object System.Windows.Controls.Button
    $button.Style = $window.Resources["NodeCardButton"]

    $stack = New-Object System.Windows.Controls.StackPanel
    $stack.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    $stack.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Center

    $name = New-Object System.Windows.Controls.TextBlock
    $name.Text = "US-$($Index + 1)"
    $name.Foreground = New-Brush "#CC48FF9A"
    $name.FontFamily = "Consolas"
    $name.FontSize = 18
    $name.FontWeight = [System.Windows.FontWeights]::Bold
    $name.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Center

    $delay = New-Object System.Windows.Controls.TextBlock
    $delay.Text = "-- ms"
    $delay.Foreground = New-Brush "#CC48FF9A"
    $delay.FontFamily = "Consolas"
    $delay.FontSize = 15
    $delay.FontWeight = [System.Windows.FontWeights]::Bold
    $delay.HorizontalAlignment = [System.Windows.HorizontalAlignment]::Center

    $stack.Children.Add($name) | Out-Null
    $stack.Children.Add($delay) | Out-Null
    $button.Content = $stack
    $button.Add_Click({ param($sender, $eventArgs) Start-HudOperation -Operation "switch" -Index $Index }.GetNewClosure())

    $script:NodeCards[$Index] = [pscustomobject]@{
        Button = $button
        Name = $name
        Delay = $delay
    }

    return $button
}

$nodesGrid = Get-Control "NodesGrid"
for ($i = 0; $i -lt 5; $i++) {
    $nodesGrid.Children.Add((New-NodeCard -Index $i)) | Out-Null
}

(Get-Control "MinimizeButton").Add_Click({ $window.WindowState = [System.Windows.WindowState]::Minimized })
(Get-Control "CloseButton").Add_Click({ $window.Close() })
(Get-Control "CheckAllButton").Add_Click({ Start-HudOperation -Operation "check" })
(Get-Control "TitleText").Add_MouseLeftButtonDown({ try { $window.DragMove() } catch {} })

$window.Add_SourceInitialized({
    try {
        $workArea = [System.Windows.SystemParameters]::WorkArea
        $window.Left = $workArea.Right - 250 - 286
        $window.Top = $workArea.Top + 88
    }
    catch {}
})

for ($i = 0; $i -lt 5; $i++) {
    Set-NodeVisual -Index $i -State "normal" -DelayText "-- ms"
}
Set-Status "ready"
Poll-HudState

$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(500)
$timer.Add_Tick({ Poll-HudState })
$timer.Start()

Write-HudLog "US nodes HUD started"
[void]$window.ShowDialog()
Write-HudLog "US nodes HUD stopped"
try {
    $script:SingleInstanceMutex.ReleaseMutex()
    $script:SingleInstanceMutex.Dispose()
}
catch {}
