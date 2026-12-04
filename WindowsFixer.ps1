<#
    WindowsFixer - a lightweight Windows 10/11 debloater with a GUI.
    Uses only what ships with Windows (PowerShell 5.1 + WPF). No downloads.

    Switches:
      -DryRun         Log what would change without changing anything.
      -NoElevate      Open without admin rights (preview only, nothing can be applied).
      -Theme X        Auto (follow Windows), Light or Dark.
      -Screenshot X   Render the window to PNG file X and exit (for testing). Use -Page to pick the page.
      -SelfTest       With -Screenshot: pick the Recommended preset and run a full dry-run apply first.
      -Showcase       With -Screenshot: render as a normal admin session (for README images; nothing is applied).
      -Scale N        With -Screenshot: render at N times the size, e.g. 2 for sharp images.
#>
param(
    [switch]$DryRun,
    [switch]$NoElevate,
    [switch]$SelfTest,
    [switch]$Showcase,
    [ValidateRange(1, 4)][double]$Scale = 1,
    [string]$Screenshot,
    [ValidateSet('Apps', 'Privacy', 'Simplify', 'Performance', 'Startup', 'Cleanup', 'Backups')][string]$Page = 'Apps',
    [ValidateSet('Auto', 'Light', 'Dark')][string]$Theme = 'Auto'
)

$ErrorActionPreference = 'Continue'
$Script:WFRoot = $PSScriptRoot
$Script:WFDryRun = [bool]$DryRun -or [bool]$SelfTest
$Script:WFVersion = try { (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'VERSION') -TotalCount 1 -ErrorAction Stop).Trim() } catch { 'dev' }
. (Join-Path $PSScriptRoot 'src\Catalog.ps1')
. (Join-Path $PSScriptRoot 'src\Engine.ps1')

# ------------------------------------------------------------------ elevation
$Script:IsAdmin = Test-WFAdmin
if (-not $Script:IsAdmin -and -not $NoElevate -and -not $Screenshot) {
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', "`"$PSCommandPath`"")
    if ($DryRun) { $argList += '-DryRun' }
    if ($Theme -ne 'Auto') { $argList += '-Theme', $Theme }
    try {
        Start-Process -FilePath "$PSHOME\powershell.exe" -Verb RunAs -WindowStyle Hidden -ArgumentList $argList -ErrorAction Stop
    } catch {
        Add-Type -AssemblyName PresentationFramework
        [Windows.MessageBox]::Show("WindowsFixer needs administrator rights to change system settings.`n`nRun it again and choose Yes on the permission prompt.", 'WindowsFixer', 'OK', 'Warning') | Out-Null
    }
    exit
}
$Script:CanApply = $Script:IsAdmin -or $Script:WFDryRun   # a dry run only reads, so it is allowed without admin
if ($Screenshot -and $Showcase) { $Script:IsAdmin = $true; $Script:CanApply = $true }   # render-only: the window closes before anything can run

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

# ------------------------------------------------------------------ theme
if ($Theme -eq 'Auto') {
    $light = (Get-WFRegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'AppsUseLightTheme')
    $Theme = if ($light.Exists -and $light.Value -eq 0) { 'Dark' } else { 'Light' }
}
$Script:Dark = $Theme -eq 'Dark'
$Script:Palettes = @{
    Light = @{
        Bg = '#F6F7F9'; Nav = '#EEF1F5'; NavHover = '#E3E7ED'; NavSel = '#FFFFFF'; Card = '#FFFFFF'; Border = '#E5E7EB'; BorderStrong = '#C9CED6'
        Text = '#111827'; Text2 = '#374151'; Muted = '#6B7280'; Hint = '#9CA3AF'; Accent = '#2563EB'; OnAccent = '#FFFFFF'
        InfoBg = '#EFF6FF'; InfoBorder = '#BFDBFE'; InfoText = '#1E3A8A'; WarnBg = '#FEF3C7'; WarnBorder = '#FCD34D'; WarnText = '#78350F'
        LogBg = '#111827'; LogText = '#D1D5DB'; Scroll = '#C4C9D2'; CheckBg = '#FFFFFF'; Good = '#15803D'; Bad = '#B91C1C'
        RecBg = '#DCFCE7'; RecFg = '#166534'; CauBg = '#FEF3C7'; CauFg = '#92400E'; AppBg = '#DBEAFE'; AppFg = '#1E40AF'
        GrayBg = '#F3F4F6'; GrayFg = '#4B5563'; DanBg = '#FEE2E2'; DanFg = '#991B1B'
    }
    Dark = @{
        Bg = '#17181C'; Nav = '#1E2026'; NavHover = '#2A2D35'; NavSel = '#2C3039'; Card = '#22252C'; Border = '#30343D'; BorderStrong = '#4A505C'
        Text = '#F3F4F6'; Text2 = '#D1D5DB'; Muted = '#9CA3AF'; Hint = '#6B7280'; Accent = '#3B82F6'; OnAccent = '#FFFFFF'
        InfoBg = '#16213A'; InfoBorder = '#1E3A8A'; InfoText = '#BFDBFE'; WarnBg = '#3A2A0A'; WarnBorder = '#A16207'; WarnText = '#FDE68A'
        LogBg = '#0E0F12'; LogText = '#C9CDD4'; Scroll = '#4A505C'; CheckBg = '#1A1C21'; Good = '#4ADE80'; Bad = '#F87171'
        RecBg = '#123321'; RecFg = '#86EFAC'; CauBg = '#3A2A0A'; CauFg = '#FCD34D'; AppBg = '#172554'; AppFg = '#93C5FD'
        GrayBg = '#2E323A'; GrayFg = '#C9CDD4'; DanBg = '#3B1212'; DanFg = '#FCA5A5'
    }
}
$Script:Pal = $Script:Palettes[$Theme]

# ------------------------------------------------------------------ window layout ({{Name}} = palette colour)
$xamlText = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="WindowsFixer" Width="1120" Height="800" MinWidth="940" MinHeight="620"
        WindowStartupLocation="CenterScreen" Background="{{Bg}}"
        FontFamily="Segoe UI" FontSize="13" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Background" Value="{{Card}}"/>
      <Setter Property="Foreground" Value="{{Text}}"/>
      <Setter Property="BorderBrush" Value="{{BorderStrong}}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="14,7"/>
      <Setter Property="Margin" Value="0,0,8,0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="{{Accent}}"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.45"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="PrimaryBtn" TargetType="Button" BasedOn="{StaticResource Btn}">
      <Setter Property="Background" Value="{{Accent}}"/>
      <Setter Property="BorderBrush" Value="{{Accent}}"/>
      <Setter Property="Foreground" Value="{{OnAccent}}"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Padding" Value="20,8"/>
    </Style>
    <Style x:Key="SmallBtn" TargetType="Button" BasedOn="{StaticResource Btn}">
      <Setter Property="Padding" Value="10,4"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Margin" Value="0"/>
    </Style>
    <Style x:Key="MenuBtn" TargetType="Button">
      <Setter Property="Foreground" Value="{{Text}}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="Transparent" CornerRadius="6" Padding="12,8">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="{{NavHover}}"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="Foreground" Value="{{Text2}}"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Margin" Value="10,1"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="b" Background="Transparent" CornerRadius="6" Padding="14,9">
              <Grid>
                <Border x:Name="bar" Width="3" HorizontalAlignment="Left" Margin="-14,3,0,3" CornerRadius="2"
                        Background="{{Accent}}" Visibility="Collapsed"/>
                <ContentPresenter/>
              </Grid>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="{{NavHover}}"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="b" Property="Background" Value="{{NavSel}}"/>
                <Setter TargetName="bar" Property="Visibility" Value="Visible"/>
                <Setter Property="FontWeight" Value="SemiBold"/>
                <Setter Property="Foreground" Value="{{Text}}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="{{Text}}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Grid Background="Transparent">
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="*"/>
              </Grid.ColumnDefinitions>
              <Border x:Name="box" Width="18" Height="18" CornerRadius="4" BorderThickness="1.5" Margin="0,1,0,0"
                      BorderBrush="{{BorderStrong}}" Background="{{CheckBg}}" VerticalAlignment="Top">
                <Path x:Name="mark" Data="M 3 8 L 6.5 11.5 L 12.5 4.5" Stroke="{{OnAccent}}" StrokeThickness="2"
                      StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" Visibility="Collapsed"/>
              </Border>
              <ContentPresenter Grid.Column="1" Margin="10,0,0,0" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="box" Property="BorderBrush" Value="{{Accent}}"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="box" Property="Background" Value="{{Accent}}"/>
                <Setter TargetName="box" Property="BorderBrush" Value="{{Accent}}"/>
                <Setter TargetName="mark" Property="Visibility" Value="Visible"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="TextBox">
      <Setter Property="Background" Value="{{Card}}"/>
      <Setter Property="Foreground" Value="{{Text}}"/>
      <Setter Property="BorderBrush" Value="{{BorderStrong}}"/>
      <Setter Property="CaretBrush" Value="{{Text}}"/>
    </Style>
    <Style TargetType="ScrollBar">
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Vertical">
          <Setter Property="Width" Value="12"/>
          <Setter Property="MinWidth" Value="12"/>
          <Setter Property="Template">
            <Setter.Value>
              <ControlTemplate TargetType="ScrollBar">
                <Track x:Name="PART_Track" IsDirectionReversed="True">
                  <Track.DecreaseRepeatButton><RepeatButton Command="ScrollBar.PageUpCommand" Opacity="0" Focusable="False"/></Track.DecreaseRepeatButton>
                  <Track.IncreaseRepeatButton><RepeatButton Command="ScrollBar.PageDownCommand" Opacity="0" Focusable="False"/></Track.IncreaseRepeatButton>
                  <Track.Thumb>
                    <Thumb>
                      <Thumb.Template>
                        <ControlTemplate TargetType="Thumb"><Border CornerRadius="4" Background="{{Scroll}}" Margin="3,2"/></ControlTemplate>
                      </Thumb.Template>
                    </Thumb>
                  </Track.Thumb>
                </Track>
              </ControlTemplate>
            </Setter.Value>
          </Setter>
        </Trigger>
      </Style.Triggers>
    </Style>
  </Window.Resources>

  <Grid Background="{{Bg}}">
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="230"/>
      <ColumnDefinition Width="*"/>
    </Grid.ColumnDefinitions>

    <!-- navigation -->
    <Border Background="{{Nav}}" BorderBrush="{{Border}}" BorderThickness="0,0,1,0">
      <DockPanel>
        <StackPanel DockPanel.Dock="Top" Margin="24,24,12,20">
          <TextBlock Text="WindowsFixer" FontSize="20" FontWeight="Bold" Foreground="{{Text}}"/>
          <TextBlock Text="Debloat and simplify Windows" Foreground="{{Muted}}" Margin="0,2,0,0"/>
        </StackPanel>
        <TextBlock x:Name="SysInfo" DockPanel.Dock="Bottom" Margin="24,10,12,18" Foreground="{{Muted}}"
                   FontSize="11" TextWrapping="Wrap"/>
        <StackPanel>
          <RadioButton x:Name="NavApps"        Style="{StaticResource Nav}" GroupName="nav" Content="Apps"/>
          <RadioButton x:Name="NavPrivacy"     Style="{StaticResource Nav}" GroupName="nav" Content="Privacy &amp; ads"/>
          <RadioButton x:Name="NavSimplify"    Style="{StaticResource Nav}" GroupName="nav" Content="Simplify"/>
          <RadioButton x:Name="NavPerformance" Style="{StaticResource Nav}" GroupName="nav" Content="Background &amp; services"/>
          <RadioButton x:Name="NavStartup"     Style="{StaticResource Nav}" GroupName="nav" Content="Startup apps"/>
          <RadioButton x:Name="NavCleanup"     Style="{StaticResource Nav}" GroupName="nav" Content="Disk cleanup"/>
          <RadioButton x:Name="NavBackups"     Style="{StaticResource Nav}" GroupName="nav" Content="Backups &amp; tools"/>
        </StackPanel>
      </DockPanel>
    </Border>

    <!-- content -->
    <Grid Grid.Column="1">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>

      <StackPanel Margin="32,24,32,12">
        <TextBlock x:Name="PageTitle" FontSize="22" FontWeight="SemiBold" Foreground="{{Text}}"/>
        <TextBlock x:Name="PageDesc" Foreground="{{Muted}}" TextWrapping="Wrap" Margin="0,4,0,0"/>
      </StackPanel>

      <Border x:Name="Banner" Grid.Row="1" Visibility="Collapsed" Margin="32,0,32,10" Background="{{WarnBg}}"
              BorderBrush="{{WarnBorder}}" BorderThickness="1" CornerRadius="6" Padding="12,8">
        <TextBlock x:Name="BannerText" TextWrapping="Wrap" Foreground="{{WarnText}}"/>
      </Border>

      <Border x:Name="DriftBanner" Grid.Row="2" Visibility="Collapsed" Margin="32,0,32,10" Background="{{InfoBg}}"
              BorderBrush="{{InfoBorder}}" BorderThickness="1" CornerRadius="6" Padding="12,8">
        <DockPanel>
          <Button x:Name="BtnDriftIgnore" DockPanel.Dock="Right" Style="{StaticResource SmallBtn}" Content="Ignore" Margin="8,0,0,0" VerticalAlignment="Center"/>
          <Button x:Name="BtnDriftApply" DockPanel.Dock="Right" Style="{StaticResource SmallBtn}" Content="Re-apply" Margin="12,0,0,0" VerticalAlignment="Center"/>
          <TextBlock x:Name="DriftText" TextWrapping="Wrap" Foreground="{{InfoText}}" VerticalAlignment="Center"/>
        </DockPanel>
      </Border>

      <ScrollViewer x:Name="Scroller" Grid.Row="3" VerticalScrollBarVisibility="Auto" Padding="32,0,24,16">
        <Grid x:Name="Pages"/>
      </ScrollViewer>

      <Border x:Name="Footer" Grid.Row="4" Background="{{Card}}" BorderBrush="{{Border}}" BorderThickness="0,1,0,0" Padding="32,12">
        <Grid>
          <DockPanel LastChildFill="False">
            <Button x:Name="BtnApply" DockPanel.Dock="Right" Style="{StaticResource PrimaryBtn}" Margin="0" Content="Apply"/>
            <CheckBox x:Name="ChkRestore" DockPanel.Dock="Right" IsChecked="True" VerticalAlignment="Center"
                      Margin="0,0,18,0" Content="Restore point first"/>
            <CheckBox x:Name="ChkNewUsers" DockPanel.Dock="Right" IsChecked="False" VerticalAlignment="Center"
                      Margin="0,0,18,0" Content="Also for new user accounts"/>
            <Button x:Name="BtnPresets" DockPanel.Dock="Left" Style="{StaticResource Btn}" Content="Presets &#x25BE;"/>
            <Button x:Name="BtnClear" DockPanel.Dock="Left" Style="{StaticResource Btn}" Content="Clear"/>
          </DockPanel>
          <Popup x:Name="PresetPopup" PlacementTarget="{Binding ElementName=BtnPresets}" Placement="Top"
                 StaysOpen="False" AllowsTransparency="True" VerticalOffset="-6">
            <Border Background="{{Card}}" BorderBrush="{{BorderStrong}}" BorderThickness="1" CornerRadius="8" Padding="6" Width="360">
              <StackPanel x:Name="PresetMenu"/>
            </Border>
          </Popup>
        </Grid>
      </Border>

      <Border Grid.Row="5" Background="{{LogBg}}">
        <Grid>
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="96"/>
          </Grid.RowDefinitions>
          <ProgressBar x:Name="Progress" Height="3" Minimum="0" Maximum="100" Value="0" BorderThickness="0"
                       Background="{{LogBg}}" Foreground="{{Accent}}"/>
          <TextBox x:Name="LogBox" Grid.Row="1" IsReadOnly="True" Background="{{LogBg}}" Foreground="{{LogText}}"
                   BorderThickness="0" FontFamily="Consolas" FontSize="11.5" Padding="28,8"
                   VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" TextWrapping="Wrap"/>
        </Grid>
      </Border>
    </Grid>
  </Grid>
</Window>
'@
foreach ($k in $Script:Pal.Keys) { $xamlText = $xamlText.Replace("{{$k}}", $Script:Pal[$k]) }
[xml]$xaml = $xamlText

$Script:Window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$Script:UI = @{}
$Script:NavNames = 'NavApps', 'NavPrivacy', 'NavSimplify', 'NavPerformance', 'NavStartup', 'NavCleanup', 'NavBackups'
foreach ($n in @('SysInfo', 'PageTitle', 'PageDesc', 'Banner', 'BannerText', 'DriftBanner', 'DriftText', 'BtnDriftApply', 'BtnDriftIgnore',
                 'Scroller', 'Pages', 'Footer', 'BtnApply', 'ChkRestore', 'ChkNewUsers', 'BtnPresets', 'BtnClear', 'PresetPopup',
                 'PresetMenu', 'Progress', 'LogBox') + $Script:NavNames) {
    $Script:UI[$n] = $Script:Window.FindName($n)
}

$Script:IconPath = Join-Path $Script:WFRoot 'assets\WindowsFixer.ico'
if (Test-Path -LiteralPath $Script:IconPath) {
    try { $Script:Window.Icon = [Windows.Media.Imaging.BitmapFrame]::Create((New-Object Uri $Script:IconPath)) } catch { }
}
if ($Script:Dark -and -not $Screenshot) {
    # Dark title bar (Windows 10 20H1+ / 11).
    try {
        Add-Type -Namespace WF -Name Dwm -MemberDefinition '[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);' -ErrorAction Stop
        $Script:Window.Add_SourceInitialized({
            $h = (New-Object Windows.Interop.WindowInteropHelper $Script:Window).Handle
            $v = 1; [void][WF.Dwm]::DwmSetWindowAttribute($h, 20, [ref]$v, 4)
        })
    } catch { }
}

# ------------------------------------------------------------------ small UI helpers
$Script:Brushes = @{}
function B([string]$Color) {
    $hex = if ($Color.StartsWith('#')) { $Color } else { $Script:Pal[$Color] }
    if (-not $Script:Brushes[$hex]) {
        $b = New-Object Windows.Media.SolidColorBrush ([Windows.Media.ColorConverter]::ConvertFromString($hex))
        $b.Freeze(); $Script:Brushes[$hex] = $b
    }
    $Script:Brushes[$hex]
}

function New-Text([string]$Text, [double]$Size = 13, [string]$Color = 'Text', [string]$Weight = 'Normal', [string]$Margin = '0') {
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $Text; $t.FontSize = $Size; $t.Foreground = B $Color; $t.TextWrapping = 'Wrap'
    $t.FontWeight = [Windows.FontWeights]::$Weight; $t.Margin = $Margin
    $t
}

function New-Badge([string]$Text, [string]$Kind) {
    $c = @{ Rec = 'RecBg', 'RecFg'; Caution = 'CauBg', 'CauFg'; Applied = 'AppBg', 'AppFg'; Gray = 'GrayBg', 'GrayFg'; Danger = 'DanBg', 'DanFg' }[$Kind]
    $b = New-Object Windows.Controls.Border
    $b.Background = B $c[0]; $b.CornerRadius = 4; $b.Padding = '6,1'; $b.Margin = '8,1,0,0'; $b.VerticalAlignment = 'Center'
    $b.Child = New-Text $Text 11 $c[1] 'SemiBold'
    $b
}

function New-Header([string]$Text) { New-Text $Text 15 'Text' 'SemiBold' '2,18,0,8' }

function New-Card([string]$Kind = 'Card') {
    $b = New-Object Windows.Controls.Border
    if ($Kind -eq 'Info') { $b.Background = B 'InfoBg'; $b.BorderBrush = B 'InfoBorder' } else { $b.Background = B 'Card'; $b.BorderBrush = B 'Border' }
    $b.BorderThickness = 1; $b.CornerRadius = 8; $b.Padding = '14,11'; $b.Margin = '0,0,0,6'
    $b
}

function New-Button([string]$Text, [string]$Style = 'Btn') {
    $b = New-Object Windows.Controls.Button
    $b.Content = $Text
    $b.Style = $Script:Window.FindResource($Style)
    $b
}

function New-Row {
    param([string]$Title, [string]$Desc, [object[]]$Badges = @(), [bool]$Enabled = $true, [bool]$Checked = $false,
          [object[]]$Buttons = @(), [switch]$NoCheck)
    $titleRow = New-Object Windows.Controls.WrapPanel
    [void]$titleRow.Children.Add((New-Text $Title 13.5 'Text' 'SemiBold'))
    foreach ($b in $Badges) { [void]$titleRow.Children.Add($b) }
    $sp = New-Object Windows.Controls.StackPanel
    [void]$sp.Children.Add($titleRow)
    if ($Desc) { [void]$sp.Children.Add((New-Text $Desc 12.5 'Muted' 'Normal' '0,3,0,0')) }

    $dock = New-Object Windows.Controls.DockPanel
    foreach ($btn in $Buttons) {
        [Windows.Controls.DockPanel]::SetDock($btn, 'Right'); $btn.Margin = '8,0,0,0'; $btn.VerticalAlignment = 'Center'
        [void]$dock.Children.Add($btn)
    }
    $cb = $null
    if ($NoCheck) { [void]$dock.Children.Add($sp) }
    else {
        $cb = New-Object Windows.Controls.CheckBox
        $cb.Content = $sp; $cb.VerticalContentAlignment = 'Top'; $cb.IsEnabled = $Enabled; $cb.IsChecked = $Checked
        [void]$dock.Children.Add($cb)
    }
    $border = New-Card
    $border.Child = $dock
    if (-not $Enabled) { $border.Opacity = 0.6 }
    [pscustomobject]@{ Border = $border; CheckBox = $cb }
}

function Confirm-WF([string]$Message) { [Windows.MessageBox]::Show($Message, 'WindowsFixer', 'YesNo', 'Question') -eq 'Yes' }

# ------------------------------------------------------------------ logging into the UI
$Script:Sync = [hashtable]::Synchronized(@{
    Queue = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
    Progress = 0; Done = $true; Result = $null; Error = $null
})
$Script:WFLogSink = { param($line, $level) $Script:Sync.Queue.Enqueue($line) }

function Flush-Log {
    $line = $null; $added = $false
    while ($Script:Sync.Queue.TryDequeue([ref]$line)) {
        $Script:UI.LogBox.AppendText($(if ($Script:UI.LogBox.Text.Length) { "`r`n$line" } else { $line })); $added = $true
    }
    if ($added) { $Script:UI.LogBox.ScrollToEnd() }
}

# ------------------------------------------------------------------ background jobs (keep the window responsive)
$Script:Job = $null
$Script:Timer = New-Object Windows.Threading.DispatcherTimer
$Script:Timer.Interval = [TimeSpan]::FromMilliseconds(120)
$Script:Timer.Add_Tick({
    Flush-Log
    $Script:UI.Progress.Value = $Script:Sync.Progress
    if ($Script:Sync.Done -and $Script:Job) {
        $Script:Timer.Stop()
        try { $Script:Job.PS.EndInvoke($Script:Job.Handle) | Out-Null } catch { }
        $Script:Job.PS.Dispose(); $Script:Job.RS.Dispose()
        $onDone = $Script:Job.OnDone; $Script:Job = $null
        Flush-Log
        Set-Busy $false
        if ($Script:Sync.Error) { Write-WFLog "Error: $($Script:Sync.Error)" Error; Flush-Log }
        if ($onDone) { & $onDone $Script:Sync.Result }
    }
})

function Start-WFJob([string]$Work, [hashtable]$Params, [scriptblock]$OnDone) {
    if ($Script:Job) { return }
    $Script:Sync.Done = $false; $Script:Sync.Result = $null; $Script:Sync.Error = $null; $Script:Sync.Progress = 0
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $rs.SessionStateProxy.SetVariable('Sync', $Script:Sync)
    $rs.SessionStateProxy.SetVariable('JobParams', $Params)
    $rs.SessionStateProxy.SetVariable('WFRootPath', $Script:WFRoot)
    $rs.SessionStateProxy.SetVariable('DryRunFlag', $Script:WFDryRun)
    $rs.SessionStateProxy.SetVariable('InsiderFlag', $Script:Insider)
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $script = @'
$Script:WFRoot = $WFRootPath
$Script:WFDryRun = $DryRunFlag
. (Join-Path $WFRootPath 'src\Catalog.ps1')
. (Join-Path $WFRootPath 'src\Engine.ps1')
if ($InsiderFlag) { ($Script:Tweaks | Where-Object Id -eq 'telemetry').Rec = $false }
$Script:WFLogSink = { param($line, $level) $Sync.Queue.Enqueue($line) }
$SetProgress = { param($d, $t) $Sync.Progress = [int](100 * $d / [math]::Max(1, $t)) }
try {
'@ + "`n" + $Work + "`n" + @'
} catch {
    $Sync.Error = $_.Exception.Message
} finally {
    $Sync.Progress = 100
    $Sync.Done = $true
}
'@
    [void]$ps.AddScript($script)
    Set-Busy $true
    $Script:Job = @{ PS = $ps; RS = $rs; Handle = $ps.BeginInvoke(); OnDone = $OnDone }
    $Script:Timer.Start()
}

function Set-Busy([bool]$Busy) {
    foreach ($c in @($Script:UI.Pages, $Script:UI.Footer, $Script:UI.DriftBanner)) { $c.IsEnabled = -not $Busy }
    foreach ($n in $Script:NavNames) { $Script:UI[$n].IsEnabled = -not $Busy }
    $Script:Window.Cursor = $(if ($Busy) { [Windows.Input.Cursors]::AppStarting } else { $null })
    if (-not $Busy) { Update-ApplyButton }
}

# ------------------------------------------------------------------ pages
$Script:PageInfo = [ordered]@{
    Apps        = @{ Title = 'Remove apps'; Footer = $true
                     Desc = 'Only apps installed on this PC are listed. The Store, security, drivers'' control panels and other system parts are protected and never shown. Removed apps can be reinstalled from the Microsoft Store.' }
    Privacy     = @{ Title = 'Privacy & ads'; Footer = $true
                     Desc = 'Cut telemetry, ads, suggestions and AI features. Every change can be undone - one at a time on its row, or a whole run from Backups & tools.' }
    Simplify    = @{ Title = 'Simplify Start, taskbar & File Explorer'; Footer = $true
                     Desc = 'Make Windows calmer and less cluttered. Most changes show after Explorer restarts - WindowsFixer offers to do that for you.' }
    Performance = @{ Title = 'Background activity & services'; Footer = $true
                     Desc = 'Stop things that run in the background for no good reason. Services are set to start only when needed (Manual) rather than disabled, so nothing breaks.' }
    Startup     = @{ Title = 'Startup apps'; Footer = $false
                     Desc = 'Untick what you do not need running as soon as you sign in. Changes apply immediately, use the same switches as Task Manager, and can be turned back on anytime.' }
    Cleanup     = @{ Title = 'Disk cleanup'; Footer = $false
                     Desc = 'Free up space by deleting files Windows does not need. Cleanup cannot be undone, but nothing listed here is needed to run Windows or your apps.' }
    Backups     = @{ Title = 'Backups & tools'; Footer = $false
                     Desc = 'Every time you click Apply, the previous settings are saved here first. Undo restores registry settings, services and scheduled tasks exactly as they were.' }
}
$Script:PagePanels = @{}
$Script:Items = New-Object System.Collections.ArrayList   # selectable rows: Kind, Id, Rec, State, CheckBox
$Script:CurrentPage = 'Apps'

function Show-Page([string]$Name) {
    $Script:CurrentPage = $Name
    foreach ($k in $Script:PagePanels.Keys) { $Script:PagePanels[$k].Visibility = $(if ($k -eq $Name) { 'Visible' } else { 'Collapsed' }) }
    $info = $Script:PageInfo[$Name]
    $Script:UI.PageTitle.Text = $info.Title
    $Script:UI.PageDesc.Text = $info.Desc
    $Script:UI.Footer.Visibility = $(if ($info.Footer) { 'Visible' } else { 'Collapsed' })
    $Script:UI.Scroller.ScrollToTop()
    if ($Name -eq 'Cleanup' -and -not $Script:CleanupScanned -and -not $Script:Job -and $Script:Initialized) { Start-CleanupScan }
}

function Update-ApplyButton {
    $sel = @($Script:Items | Where-Object { $_.CheckBox.IsChecked }).Count
    $Script:UI.BtnApply.Content = $(if ($sel -eq 1) { 'Apply 1 change' } else { "Apply $sel changes" })
    $Script:UI.BtnApply.IsEnabled = ($sel -gt 0 -and $Script:CanApply)
}

function Register-Item([string]$Kind, [string]$Id, [bool]$Rec, $Row, [string]$SearchText, [string]$State = '') {
    $Row.CheckBox.Add_Checked({ Update-ApplyButton })
    $Row.CheckBox.Add_Unchecked({ Update-ApplyButton })
    [void]$Script:Items.Add([pscustomobject]@{ Kind = $Kind; Id = $Id; Rec = $Rec; State = $State; CheckBox = $Row.CheckBox; Border = $Row.Border; Search = $SearchText })
}

function Add-TweakRows($Panel, [string]$Tab) {
    $group = $null
    foreach ($t in ($Script:Tweaks | Where-Object { $_.Tab -eq $Tab })) {
        $state = Get-WFTweakState $t
        if ($state -eq 'NotApplicable') { continue }
        if (-not (Test-WFTweakAvailable $t) -and $state -notin 'Applied', 'Partial') { continue }   # not on this Windows version / PC
        if ($t.Group -ne $group) { $group = $t.Group; [void]$Panel.Children.Add((New-Header $group)) }
        $isAction = [bool]($t.Ops | Where-Object { $_.ContainsKey('Action') })
        $badges = @()
        if ($t.Rec) { $badges += New-Badge 'Recommended' Rec }
        if ($t.Risk -eq 'Caution') { $badges += New-Badge 'Caution' Caution }
        if ($isAction) { $badges += New-Badge 'Cannot be undone' Danger }
        $enabled = $true
        switch ($state) {
            'Applied' { $badges += New-Badge $(if ($isAction) { 'Not installed' } else { 'Applied' }) Applied; if ($isAction) { $enabled = $false } }
            'Partial' { $badges += New-Badge 'Partly applied' Applied }
        }
        $buttons = @()
        if (-not $isAction -and $state -in 'Applied', 'Partial' -and $Script:CanApply) {
            $hasBackup = [bool]$Script:BackupIndex[$t.Id]
            $u = New-Button $(if ($hasBackup) { 'Undo' } else { 'Reset to default' }) 'SmallBtn'
            $u.ToolTip = if ($hasBackup) { 'Put back exactly what was there before WindowsFixer changed it.' } else { 'No backup exists for this one (it was changed outside WindowsFixer), so the Windows default is restored.' }
            $u.Tag = $t.Id
            $u.Add_Click({
                $id = $this.Tag
                Start-WFJob '$Sync.Result = Undo-WFTweak $JobParams.Id' @{ Id = $id } { param($res) Complete-Run ([bool]($res -and $res.NeedsExplorer)) }
            })
            $buttons += $u
        }
        if ($t.SettingsUri -and $state -ne 'Applied') {
            $s = New-Button 'Open Settings' 'SmallBtn'
            $s.Tag = $t.SettingsUri
            $s.Add_Click({ Start-Process $this.Tag })
            $buttons += $s
        }
        $row = New-Row $t.Title $t.Desc $badges $enabled $false $buttons
        [void]$Panel.Children.Add($row.Border)
        Register-Item 'Tweak' $t.Id ([bool]$t.Rec -and $state -ne 'Applied' -and $enabled) $row $t.Title $state
    }
}

function New-PagePanel([string]$Name) {
    $p = New-Object Windows.Controls.StackPanel
    $p.Visibility = 'Collapsed'; $p.Margin = '0,0,8,0'
    [void]$Script:UI.Pages.Children.Add($p)
    $Script:PagePanels[$Name] = $p
    $p
}

# --- Apps page
$Script:AppsAllUsers = $true
$Script:AppsShowAll = $false
function Build-AppsPage {
    $p = New-PagePanel 'Apps'

    $bar = New-Object Windows.Controls.WrapPanel
    $bar.Margin = '0,0,0,4'
    $searchGrid = New-Object Windows.Controls.Grid
    $searchGrid.Width = 260; $searchGrid.Margin = '0,0,18,6'
    $search = New-Object Windows.Controls.TextBox
    $search.Padding = '8,6'; $search.VerticalContentAlignment = 'Center'
    $hint = New-Text 'Search apps...' 13 'Hint' 'Normal' '10,0,0,0'
    $hint.IsHitTestVisible = $false; $hint.VerticalAlignment = 'Center'
    [void]$searchGrid.Children.Add($search); [void]$searchGrid.Children.Add($hint)
    $showAll = New-Object Windows.Controls.CheckBox
    $showAll.Content = 'Show all removable apps'; $showAll.VerticalAlignment = 'Center'; $showAll.Margin = '0,0,18,6'
    $showAll.IsChecked = $Script:AppsShowAll
    $allUsers = New-Object Windows.Controls.CheckBox
    $allUsers.Content = 'Remove for all users and stop them coming back'; $allUsers.VerticalAlignment = 'Center'; $allUsers.Margin = '0,0,0,6'
    $allUsers.IsChecked = $Script:AppsAllUsers
    $allUsers.Add_Click({ $Script:AppsAllUsers = [bool]$this.IsChecked })
    [void]$bar.Children.Add($searchGrid); [void]$bar.Children.Add($showAll); [void]$bar.Children.Add($allUsers)
    [void]$p.Children.Add($bar)

    $apps = @(Get-WFAppStatus)
    $groups = @(
        @{ Title = 'Bloatware'; Filter = { $_.Known -and $_.Rec } }
        @{ Title = 'Optional - useful to some people'; Filter = { $_.Known -and -not $_.Rec } }
        @{ Title = 'Other installed apps'; Filter = { -not $_.Known }; Other = $true }
    )
    $Script:OtherAppRows = New-Object System.Collections.ArrayList
    foreach ($g in $groups) {
        $list = @($apps | Where-Object $g.Filter | Sort-Object Name)
        if (-not $list.Count) { continue }
        $h = New-Header $g.Title
        [void]$p.Children.Add($h)
        if ($g.Other) { [void]$Script:OtherAppRows.Add($h) }
        foreach ($a in $list) {
            $badges = @()
            if ($a.Rec) { $badges += New-Badge 'Recommended' Rec }
            $desc = if ($a.Known) { "$($a.Desc)  ($($a.Package))" } else { $a.Desc }
            $row = New-Row $a.Name $desc $badges
            [void]$p.Children.Add($row.Border)
            Register-Item 'App' $a.Package $a.Rec $row "$($a.Name) $($a.Package)"
            if ($g.Other) { [void]$Script:OtherAppRows.Add($row.Border) }
        }
    }
    if (-not @($apps | Where-Object Known).Count) {
        [void]$p.Children.Add((New-Text 'No known bloatware found on this PC. Nice and clean.' 13 'Good' 'SemiBold' '2,12,0,0'))
    }
    Add-TweakRows $p 'Apps'

    $Script:AppSearch = $search; $Script:AppHint = $hint
    $search.Add_TextChanged({ Update-AppFilter })
    $showAll.Add_Click({ $Script:AppsShowAll = [bool]$this.IsChecked; Update-AppFilter })
    Update-AppFilter
}

function Update-AppFilter {
    $q = $Script:AppSearch.Text.Trim()
    $Script:AppHint.Visibility = $(if ($q) { 'Collapsed' } else { 'Visible' })
    $all = $Script:AppsShowAll
    foreach ($i in ($Script:Items | Where-Object Kind -eq 'App')) {
        $isOther = $Script:OtherAppRows.Contains($i.Border)
        $vis = (-not $q -or $i.Search -like "*$q*") -and ($all -or -not $isOther -or $q)
        $i.Border.Visibility = $(if ($vis) { 'Visible' } else { 'Collapsed' })
        if (-not $vis -and $isOther) { $i.CheckBox.IsChecked = $false }   # never apply to rows you can't see
    }
    foreach ($h in ($Script:OtherAppRows | Where-Object { $_ -is [Windows.Controls.TextBlock] })) {
        $h.Visibility = $(if ($all -or $q) { 'Visible' } else { 'Collapsed' })
    }
}

# --- Performance page: before/after numbers on top
function New-StatTile([string]$Label, $Now, $Before, [string]$Unit = '') {
    $b = New-Card
    $b.Margin = '0,0,8,0'; $b.MinWidth = 150
    $sp = New-Object Windows.Controls.StackPanel
    [void]$sp.Children.Add((New-Text $Label 11.5 'Muted'))
    [void]$sp.Children.Add((New-Text ("$Now$Unit") 22 'Text' 'SemiBold' '0,2,0,0'))
    if ($null -ne $Before) {
        $diff = [math]::Round([double]$Now - [double]$Before, 1)
        $txt = if ($diff -lt 0) { "$([math]::Abs($diff))$Unit fewer than before" } elseif ($diff -gt 0) { "$diff$Unit more than before" } else { 'same as before' }
        [void]$sp.Children.Add((New-Text $txt 11.5 $(if ($diff -lt 0) { 'Good' } elseif ($diff -gt 0) { 'Bad' } else { 'Muted' })))
    }
    $b.Child = $sp
    $b
}

function Build-PerformancePage {
    $p = New-PagePanel 'Performance'
    $m = Get-WFMetrics
    $base = Get-WFBaseline
    $tiles = New-Object Windows.Controls.WrapPanel
    $tiles.Margin = '0,0,0,6'
    [void]$tiles.Children.Add((New-StatTile 'Processes' $m.Processes $(if ($base) { $base.Processes })))
    [void]$tiles.Children.Add((New-StatTile 'Running services' $m.Services $(if ($base) { $base.Services })))
    [void]$tiles.Children.Add((New-StatTile 'Memory in use' $m.RamUsedGB $(if ($base) { $base.RamUsedGB }) ' GB'))
    [void]$tiles.Children.Add((New-StatTile 'Startup apps' $m.Startup $(if ($base) { $base.Startup })))
    [void]$p.Children.Add($tiles)
    $up = '{0}h {1:00}m' -f [math]::Floor($m.UptimeMin / 60), ($m.UptimeMin % 60)
    $note = if ($base) {
        $bt = [datetime]$base.Time
        "'Before' was measured on $($bt.ToString('d MMM, HH:mm')) ($([math]::Floor($base.UptimeMin / 60))h after a restart). Now: $up after a restart. For a fair comparison, look again shortly after restarting."
    } else { "A 'before' snapshot is saved automatically the first time you apply changes, so you can compare after a restart. Up $up." }
    [void]$p.Children.Add((New-Text $note 12 'Muted' 'Normal' '2,2,0,4'))
    Add-TweakRows $p 'Performance'
}

# --- Startup page
function Build-StartupPage {
    $p = New-PagePanel 'Startup'
    $items = @(Get-WFStartupItems | Sort-Object @{ e = { -not $_.Enabled } }, Name)
    if (-not $items.Count) { [void]$p.Children.Add((New-Text 'Nothing starts automatically. Nice.' 13 'Good' 'SemiBold')); return }
    [void]$p.Children.Add((New-Header "$(@($items | Where-Object Enabled).Count) of $($items.Count) start automatically"))
    foreach ($it in $items) {
        $badges = @(New-Badge $it.Scope Gray)
        if ($it.Type -eq 'StoreApp') { $badges += New-Badge 'Store app' Gray }
        if ($it.Type -eq 'Task') { $badges += New-Badge 'Scheduled task' Gray }
        $cmd = $it.Command; if ($cmd.Length -gt 140) { $cmd = $cmd.Substring(0, 137) + '...' }
        $row = New-Row $it.Name $cmd $badges $Script:CanApply $it.Enabled
        $row.CheckBox.Tag = $it
        $row.CheckBox.Add_Click({
            try { Set-WFStartupItem $this.Tag ([bool]$this.IsChecked) }
            catch { Write-WFLog "Could not change $($this.Tag.Name): $($_.Exception.Message)" Error; $this.IsChecked = -not $this.IsChecked }
            Flush-Log
        })
        [void]$p.Children.Add($row.Border)
    }
}

# --- Cleanup page
$Script:CleanupItems = @{}
$Script:CleanupSizes = @{}
function Build-CleanupPage {
    $p = New-PagePanel 'Cleanup'
    $Script:CleanupItems = @{}
    $card = New-Card 'Info'
    $dp = New-Object Windows.Controls.DockPanel
    $bClean = New-Button 'Clean selected' 'PrimaryBtn'
    $bClean.Margin = '8,0,0,0'; $bClean.IsEnabled = $Script:CanApply
    $bScan = New-Button 'Measure again' 'Btn'
    $bScan.Margin = '8,0,0,0'
    foreach ($b in $bClean, $bScan) { [Windows.Controls.DockPanel]::SetDock($b, 'Right'); $b.VerticalAlignment = 'Center'; [void]$dp.Children.Add($b) }
    $info = New-Object Windows.Controls.StackPanel
    $Script:FreeText = New-Text '' 14 'InfoText' 'SemiBold'
    $Script:CleanTotal = New-Text '' 12.5 'InfoText'
    [void]$info.Children.Add($Script:FreeText); [void]$info.Children.Add($Script:CleanTotal)
    [void]$dp.Children.Add($info)
    $card.Child = $dp
    [void]$p.Children.Add($card)
    $bScan.Add_Click({ Start-CleanupScan })
    $bClean.Add_Click({ Invoke-CleanupSelected })

    [void]$p.Children.Add((New-Header 'What to clean'))
    foreach ($t in $Script:CleanupTargets) {
        $size = New-Badge 'not measured' Gray
        $badges = @($size)
        if ($t.Rec) { $badges += New-Badge 'Recommended' Rec }
        if ($t.Risk -eq 'Caution') { $badges += New-Badge 'Caution' Caution }
        $row = New-Row $t.Title $t.Desc $badges $Script:CanApply ([bool]$t.Rec)
        $row.CheckBox.Add_Click({ Update-CleanupTotal })
        $Script:CleanupItems[$t.Id] = [pscustomobject]@{ CheckBox = $row.CheckBox; Size = $size.Child }
        [void]$p.Children.Add($row.Border)
    }
    Update-FreeSpace
    Update-CleanupSizes
}

function Update-FreeSpace {
    try {
        $d = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"
        $Script:FreeText.Text = "{0} free of {1} on {2}" -f (Format-WFSize $d.FreeSpace), (Format-WFSize $d.Size), $env:SystemDrive
    } catch { $Script:FreeText.Text = '' }
}

function Update-CleanupSizes {
    foreach ($id in $Script:CleanupItems.Keys) {
        if (-not $Script:CleanupSizes.ContainsKey($id)) { continue }
        $v = $Script:CleanupSizes[$id]
        $Script:CleanupItems[$id].Size.Text = if ($null -eq $v) { 'size unknown' } elseif ($v -eq 0) { 'empty' } else { Format-WFSize $v }
    }
    Update-CleanupTotal
}

function Update-CleanupTotal {
    $sum = [int64]0; $unknown = $false
    foreach ($id in $Script:CleanupItems.Keys) {
        if (-not $Script:CleanupItems[$id].CheckBox.IsChecked) { continue }
        if ($Script:CleanupSizes.ContainsKey($id) -and $null -ne $Script:CleanupSizes[$id]) { $sum += $Script:CleanupSizes[$id] } else { $unknown = $true }
    }
    $Script:CleanTotal.Text = if (-not $Script:CleanupSizes.Count) { 'Measuring what can be freed...' }
        else { "About $(Format-WFSize $sum) can be freed with the current selection$(if ($unknown) { ' (plus items that cannot be measured in advance)' })." }
}

function Start-CleanupScan([scriptblock]$After) {
    $Script:CleanupScanned = $true
    foreach ($ci in $Script:CleanupItems.Values) { $ci.Size.Text = 'measuring...' }
    $Script:AfterScan = $After
    Start-WFJob '$Sync.Result = Get-WFCleanupSizes' @{} {
        param($res)
        if ($res) { $Script:CleanupSizes = $res }
        Update-CleanupSizes; Update-FreeSpace
        if ($Script:AfterScan) { & $Script:AfterScan }
    }
}

function Invoke-CleanupSelected {
    $ids = @($Script:CleanupItems.Keys | Where-Object { $Script:CleanupItems[$_].CheckBox.IsChecked })
    if (-not $ids.Count) { return }
    $names = ($Script:CleanupTargets | Where-Object { $ids -contains $_.Id } | ForEach-Object { " - $($_.Title)" }) -join "`n"
    $msg = "Delete these files?`n`n$names`n`nThis cannot be undone."
    if ($ids -contains 'dism') { $msg += "`n`nThe component cleanup can take 5-15 minutes; WindowsFixer stays busy until it finishes." }
    if ($Script:WFDryRun) { $msg += "`n`nDRY RUN: nothing will actually be deleted." }
    if (-not (Confirm-WF $msg)) { return }
    Start-WFJob '$Sync.Result = Invoke-WFCleanup -Ids $JobParams.Ids -Progress $SetProgress' @{ Ids = $ids } {
        param($freed)
        Update-FreeSpace
        Start-CleanupScan
    }
}

# --- Backups & tools page
function New-WFShortcut {
    $exe = Join-Path $Script:WFRoot 'WindowsFixer.exe'
    $lnkPath = Join-Path ([Environment]::GetFolderPath('Desktop')) 'WindowsFixer.lnk'
    $ws = New-Object -ComObject WScript.Shell
    $lnk = $ws.CreateShortcut($lnkPath)
    if (Test-Path -LiteralPath $exe) { $lnk.TargetPath = $exe; $lnk.IconLocation = "$exe,0" }
    else {
        $lnk.TargetPath = "$PSHOME\powershell.exe"
        $lnk.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $Script:WFRoot 'WindowsFixer.ps1')`""
        if (Test-Path -LiteralPath $Script:IconPath) { $lnk.IconLocation = "$($Script:IconPath),0" }
    }
    $lnk.WorkingDirectory = $Script:WFRoot
    $lnk.Description = 'Debloat and simplify Windows'
    $lnk.Save()
    Write-WFLog "Desktop shortcut created: $lnkPath" Ok
}

function Build-BackupsPage {
    $p = New-PagePanel 'Backups'
    $tools = New-Object Windows.Controls.WrapPanel
    $tools.Margin = '0,0,0,6'
    $defs = @(
        @{ T = 'Create restore point now'; Admin = $true;  A = { Start-WFJob 'New-WFRestorePoint | Out-Null' @{} $null } }
        @{ T = 'Open System Restore';      Admin = $true;  A = { Start-Process "$env:SystemRoot\System32\rstrui.exe" } }
        @{ T = 'Restart Explorer';         Admin = $true;  A = { Start-WFJob 'Restart-WFExplorer' @{} $null } }
        @{ T = 'Create desktop shortcut';  Admin = $false; A = { try { New-WFShortcut } catch { Write-WFLog "Shortcut failed: $($_.Exception.Message)" Error }; Flush-Log } }
        @{ T = 'Record new "before" numbers'; Admin = $false; A = { Save-WFBaseline -Force; Write-WFLog 'Saved current numbers as the new baseline.' Ok; Build-AllPages } }
        @{ T = 'Open backups folder';      Admin = $false; A = { if (-not (Test-Path $Script:WFBackupDir)) { New-Item -ItemType Directory $Script:WFBackupDir | Out-Null }; Start-Process explorer.exe $Script:WFBackupDir } }
        @{ T = 'Open log';                 Admin = $false; A = { if (Test-Path $Script:WFLogFile) { Start-Process notepad.exe $Script:WFLogFile } } }
    )
    foreach ($d in $defs) {
        $b = New-Button $d.T
        $b.Margin = '0,0,8,8'; $b.IsEnabled = $Script:CanApply -or -not $d.Admin
        $b.Add_Click($d.A)
        [void]$tools.Children.Add($b)
    }
    [void]$p.Children.Add($tools)

    # Apps removed earlier, with a way back.
    $state = Get-WFStateData
    $gone = @($state.RemovedApps | Where-Object { $Script:InstalledPackages -notcontains $_ })
    if ($gone.Count) {
        [void]$p.Children.Add((New-Header 'Removed apps'))
        foreach ($a in $gone) {
            $name = Get-WFAppFriendlyName $a
            $btn = New-Button 'Find in Store' 'SmallBtn'
            $btn.Tag = $name
            $btn.Add_Click({ Start-Process ("ms-windows-store://search/?query=" + [uri]::EscapeDataString($this.Tag)) })
            $row = New-Row $name $a @() $true $false @($btn) -NoCheck
            [void]$p.Children.Add($row.Border)
        }
    }

    $backups = @(Get-WFBackups)
    [void]$p.Children.Add((New-Header 'Saved backups'))
    if (-not $backups.Count) {
        [void]$p.Children.Add((New-Text 'No backups yet. One is created automatically each time you apply changes.' 13 'Muted'))
        return
    }
    foreach ($bk in $backups) {
        $btn = New-Button 'Undo these changes' 'SmallBtn'
        $btn.Tag = $bk.File
        $btn.IsEnabled = $Script:CanApply -and $bk.Count -gt 0
        $btn.Add_Click({
            $file = $this.Tag
            if (-not (Confirm-WF "Restore the settings saved in this backup?`n`nRegistry settings, services and scheduled tasks go back to how they were. Removed apps are not reinstalled.")) { return }
            Start-WFJob 'Invoke-WFRestore $JobParams.File | Out-Null' @{ File = $file } { param($res) Complete-Run $true }
        })
        $badges = @()
        if ($bk.Restored -or $bk.Count -eq 0) { $badges += New-Badge 'Undone' Applied }
        $titles = @($bk.Tweaks | ForEach-Object { $id = $_; ($Script:Tweaks | Where-Object Id -eq $id).Title } | Where-Object { $_ })
        $detail = "$($bk.Label) - $($bk.Count) setting(s) can still be restored"
        if ($titles.Count) { $detail += ".`n" + (($titles | Select-Object -First 6) -join ', ') + $(if ($titles.Count -gt 6) { ", and $($titles.Count - 6) more" }) }
        $row = New-Row ($bk.Created.ToString('dddd d MMMM yyyy, HH:mm')) $detail $badges $true $false @($btn) -NoCheck
        [void]$p.Children.Add($row.Border)
    }
}

function Build-AllPages {
    $Script:UI.Pages.Children.Clear()
    $Script:PagePanels.Clear()
    $Script:Items.Clear()
    $Script:BackupIndex = Get-WFBackupIndex
    $Script:InstalledPackages = @(Get-AppxPackage -ErrorAction SilentlyContinue | ForEach-Object Name)
    Build-AppsPage
    foreach ($tab in 'Privacy', 'Simplify') { Add-TweakRows (New-PagePanel $tab) $tab }
    Build-PerformancePage
    Build-StartupPage
    Build-CleanupPage
    Build-BackupsPage
    Show-Page $Script:CurrentPage
    Update-ApplyButton
    Update-DriftBanner
}

# ------------------------------------------------------------------ drift ("Windows put this back")
function Update-DriftBanner {
    $Script:Drift = Get-WFDrift $Script:InstalledPackages
    $names = @($Script:Drift.Tweaks | ForEach-Object Title) + @($Script:Drift.Apps | ForEach-Object { Get-WFAppFriendlyName $_ })
    if (-not $names.Count) { $Script:UI.DriftBanner.Visibility = 'Collapsed'; return }
    $list = ($names | Select-Object -First 4) -join ', '
    if ($names.Count -gt 4) { $list += " and $($names.Count - 4) more" }
    $Script:UI.DriftText.Text = "Windows has undone $($names.Count) of your changes, probably during an update: $list."
    $Script:UI.DriftBanner.Visibility = 'Visible'
    $Script:UI.BtnDriftApply.IsEnabled = $Script:CanApply
}

$Script:UI.BtnDriftApply.Add_Click({
    $tw = @($Script:Drift.Tweaks | ForEach-Object Id); $ap = @($Script:Drift.Apps)
    foreach ($i in $Script:Items) { $i.CheckBox.IsChecked = ($i.Kind -eq 'Tweak' -and $tw -contains $i.Id) -or ($i.Kind -eq 'App' -and $ap -contains $i.Id) }
    Invoke-ApplySelected $true
})
$Script:UI.BtnDriftIgnore.Add_Click({
    Update-WFState -RemoveTweaks @($Script:Drift.Tweaks | ForEach-Object Id) -RemoveApps @($Script:Drift.Apps)
    $Script:UI.DriftBanner.Visibility = 'Collapsed'
    Write-WFLog 'OK - WindowsFixer will stop tracking those changes.' Ok; Flush-Log
})

# ------------------------------------------------------------------ presets and saved selections
function Select-Preset([string]$Name) {
    $ids = @(Get-WFPresetTweakIds $Name)
    foreach ($i in $Script:Items) {
        if (-not $i.CheckBox.IsEnabled) { continue }
        $i.CheckBox.IsChecked = if ($i.Kind -eq 'Tweak') { $ids -contains $i.Id -and $i.State -ne 'Applied' }
                                else { Test-WFPresetApp $Name $i.Id $i.Rec }
    }
    Update-AppFilter
    Write-WFLog "Preset '$Name' selected: $(@($Script:Items | Where-Object { $_.CheckBox.IsChecked }).Count) change(s). Review the pages, then click Apply." Ok
    Flush-Log
}

function Save-Selection {
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Filter = 'WindowsFixer selection (*.json)|*.json'; $dlg.FileName = 'WindowsFixer-selection.json'
    if (-not $dlg.ShowDialog($Script:Window)) { return }
    $sel = @($Script:Items | Where-Object { $_.CheckBox.IsChecked })
    Export-WFSelection $dlg.FileName @($sel | Where-Object Kind -eq 'Tweak' | ForEach-Object Id) @($sel | Where-Object Kind -eq 'App' | ForEach-Object Id) @{
        RestorePoint = [bool]$Script:UI.ChkRestore.IsChecked; NewUsers = [bool]$Script:UI.ChkNewUsers.IsChecked; AllUsers = $Script:AppsAllUsers }
    Write-WFLog "Saved $($sel.Count) selected change(s) to $($dlg.FileName)" Ok; Flush-Log
}

function Open-Selection {
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Filter = 'WindowsFixer selection (*.json)|*.json'
    if (-not $dlg.ShowDialog($Script:Window)) { return }
    try { $s = Import-WFSelection $dlg.FileName } catch { [Windows.MessageBox]::Show($_.Exception.Message, 'WindowsFixer') | Out-Null; return }
    $found = 0
    foreach ($i in $Script:Items) {
        $want = ($i.Kind -eq 'Tweak' -and $s.Tweaks -contains $i.Id) -or ($i.Kind -eq 'App' -and $s.Apps -contains $i.Id)
        $i.CheckBox.IsChecked = $want -and $i.CheckBox.IsEnabled
        if ($i.CheckBox.IsChecked) { $found++ }
    }
    if ($s.Options) {
        if ($null -ne $s.Options.RestorePoint) { $Script:UI.ChkRestore.IsChecked = [bool]$s.Options.RestorePoint }
        if ($null -ne $s.Options.NewUsers) { $Script:UI.ChkNewUsers.IsChecked = [bool]$s.Options.NewUsers }
    }
    $wanted = @($s.Tweaks).Count + @($s.Apps).Count
    Write-WFLog "Loaded $found of $wanted change(s) from $($dlg.FileName). The rest are already applied, not installed or not available on this PC." Ok
    Flush-Log
}

function Add-MenuEntry([string]$Title, [string]$Desc, [scriptblock]$Action) {
    $b = New-Object Windows.Controls.Button
    $b.Style = $Script:Window.FindResource('MenuBtn')
    $sp = New-Object Windows.Controls.StackPanel
    [void]$sp.Children.Add((New-Text $Title 13 'Text' 'SemiBold'))
    if ($Desc) { [void]$sp.Children.Add((New-Text $Desc 11.5 'Muted' 'Normal' '0,1,0,0')) }
    $b.Content = $sp
    $b.Tag = $Action
    $b.Add_Click({ $Script:UI.PresetPopup.IsOpen = $false; & $this.Tag })
    [void]$Script:UI.PresetMenu.Children.Add($b)
}

foreach ($name in $Script:Presets.Keys) {
    $pr = $Script:Presets[$name]
    Add-MenuEntry $pr.Title $pr.Desc ([scriptblock]::Create("Select-Preset '$name'"))
}
$sep = New-Object Windows.Controls.Border
$sep.Height = 1; $sep.Background = B 'Border'; $sep.Margin = '6,4'
[void]$Script:UI.PresetMenu.Children.Add($sep)
Add-MenuEntry 'Save selection to a file...' 'Reuse the same choices later or on another PC.' { Save-Selection }
Add-MenuEntry 'Load selection from a file...' '' { Open-Selection }

$Script:UI.BtnPresets.Add_Click({ $Script:UI.PresetPopup.IsOpen = -not $Script:UI.PresetPopup.IsOpen })
$Script:UI.BtnClear.Add_Click({ foreach ($i in $Script:Items) { $i.CheckBox.IsChecked = $false } })

# ------------------------------------------------------------------ apply
function Complete-Run([bool]$NeedsExplorer) {
    Build-AllPages
    if ($NeedsExplorer -and $Script:CanApply -and -not $Script:WFDryRun) {
        if (Confirm-WF "Some changes show up only after File Explorer restarts (the taskbar will blink and open folder windows will close).`n`nRestart Explorer now?") {
            Start-WFJob 'Restart-WFExplorer' @{} $null
        }
    }
}

function Invoke-ApplySelected([bool]$Confirm = $true, [scriptblock]$After) {
    $sel = @($Script:Items | Where-Object { $_.CheckBox.IsChecked })
    $tw = @($sel | Where-Object Kind -eq 'Tweak' | ForEach-Object Id)
    $ap = @($sel | Where-Object Kind -eq 'App' | ForEach-Object Id)
    if (-not $sel.Count) { return }
    $msg = "Apply $($tw.Count) tweak(s) and remove $($ap.Count) app(s)?`n`n"
    if ($Script:UI.ChkRestore.IsChecked) { $msg += "A System Restore point is created first. " }
    $msg += "Settings can be undone from their row or from Backups & tools."
    if ($ap.Count) { $msg += " Removed apps can be reinstalled from the Microsoft Store." }
    if ($Script:UI.ChkNewUsers.IsChecked) { $msg += "`n`nPer-user settings are also written to the default profile, so new user accounts get them too." }
    if ($Script:WFDryRun) { $msg += "`n`nDRY RUN: nothing will actually change." }
    if ($Confirm -and -not (Confirm-WF $msg)) { return }
    $params = @{ Tweaks = $tw; Apps = $ap; AllUsers = $Script:AppsAllUsers; RestorePoint = [bool]$Script:UI.ChkRestore.IsChecked
                 DefaultUser = [bool]$Script:UI.ChkNewUsers.IsChecked }
    $Script:AfterApply = $After
    Start-WFJob @'
$Sync.Result = Invoke-WFApply -TweakIds $JobParams.Tweaks -Apps $JobParams.Apps -AllUsers $JobParams.AllUsers -RestorePoint $JobParams.RestorePoint -DefaultUser $JobParams.DefaultUser -Progress $SetProgress
'@ $params {
        param($res)
        Complete-Run ([bool]($res -and $res.NeedsExplorer))
        if ($Script:AfterApply) { & $Script:AfterApply $res }
    }
}
$Script:UI.BtnApply.Add_Click({ Invoke-ApplySelected $true })

$navMap = @{ NavApps = 'Apps'; NavPrivacy = 'Privacy'; NavSimplify = 'Simplify'; NavPerformance = 'Performance'
             NavStartup = 'Startup'; NavCleanup = 'Cleanup'; NavBackups = 'Backups' }
foreach ($k in $navMap.Keys) {
    $Script:UI[$k].Tag = $navMap[$k]
    $Script:UI[$k].Add_Checked({ Show-Page $this.Tag })
}

# ------------------------------------------------------------------ startup checks
function Initialize-Window {
    $os = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $name = if ([int]$os.CurrentBuild -ge 22000) { $os.ProductName -replace 'Windows 10', 'Windows 11' } else { $os.ProductName }
    $Script:UI.SysInfo.Text = "WindowsFixer v$($Script:WFVersion)`n$name $($os.DisplayVersion)`nBuild $($os.CurrentBuild).$($os.UBR)`n" +
        $(if ($Script:IsAdmin) { 'Running as administrator' } else { 'Preview mode (not admin)' }) +
        $(if ($Script:WFDryRun) { "`nDRY RUN - nothing is changed" } else { '' })

    $warn = @()
    if (-not $Script:CanApply) { $warn += 'Preview mode: WindowsFixer is not running as administrator, so nothing can be applied. Start it with WindowsFixer.exe or WindowsFixer.cmd.' }
    $Script:Insider = Test-WFInsider
    if ($Script:Insider) {
        $warn += 'This PC is in the Windows Insider Program. Leave "Minimize diagnostic data" off - Insider builds need it to keep receiving updates.'
        ($Script:Tweaks | Where-Object Id -eq 'telemetry').Rec = $false
    }
    try {
        $owner = Get-CimInstance Win32_Process -Filter "Name='explorer.exe'" -ErrorAction Stop | Select-Object -First 1 | Invoke-CimMethod -MethodName GetOwner -ErrorAction Stop
        if ($owner.User -and $owner.User -ne $env:USERNAME) {
            $warn += "You are signed in as '$($owner.User)' but WindowsFixer runs as '$env:USERNAME'. Per-user settings (Start, taskbar, ads) will apply to '$env:USERNAME'. For best results sign in with an administrator account."
        }
    } catch { }
    if ($warn.Count) { $Script:UI.BannerText.Text = $warn -join "`n"; $Script:UI.Banner.Visibility = 'Visible' }

    Write-WFLog 'Scanning this PC...'
    Flush-Log
    Build-AllPages
    $Script:Initialized = $true
    Write-WFLog ("Ready. Found {0} removable app(s) and {1} tweak(s). Open 'Presets' for a one-click selection." -f
        @($Script:Items | Where-Object Kind -eq 'App').Count, @($Script:Items | Where-Object Kind -eq 'Tweak').Count) Ok
    Flush-Log
    if ($Script:CurrentPage -eq 'Cleanup' -and -not $Screenshot) { Start-CleanupScan }
}

function Save-Screenshot {
    $Script:Window.UpdateLayout()
    $root = $Script:Window.Content
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]($root.ActualWidth * $Scale)), ([int]($root.ActualHeight * $Scale)), (96 * $Scale), (96 * $Scale), ([Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($root)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $fs = [IO.File]::Create($Screenshot); $enc.Save($fs); $fs.Close()
}

$Script:CurrentPage = $Page
$Script:UI[('Nav' + $Page)].IsChecked = $true

if ($Screenshot) {
    $Script:Window.WindowStartupLocation = 'Manual'
    $Script:Window.Left = -20000; $Script:Window.Top = 0
    $Script:Window.ShowInTaskbar = $false; $Script:Window.ShowActivated = $false
    $Script:Window.Add_ContentRendered({
        Initialize-Window
        if ($SelfTest) {
            # Full dry run through the real background-job path, then capture the result.
            Select-Preset 'Recommended'
            Invoke-ApplySelected $false { param($res) Save-Screenshot; $Script:Window.Close() }
        } elseif ($Page -eq 'Cleanup') {
            Start-CleanupScan { Save-Screenshot; $Script:Window.Close() }
        } else {
            if ($Page -eq 'Apps' -or $Showcase) { Select-Preset 'Recommended' }
            Save-Screenshot; $Script:Window.Close()
        }
    })
} else {
    $Script:Window.Add_ContentRendered({
        $Script:Window.Dispatcher.BeginInvoke([Action] { Initialize-Window }, [Windows.Threading.DispatcherPriority]::Background) | Out-Null
    })
}
$Script:Window.Add_Closing({ param($s, $e) if ($Script:Job) { $e.Cancel = $true; [Windows.MessageBox]::Show('Please wait until the current task finishes.', 'WindowsFixer') | Out-Null } })

[void]$Script:Window.ShowDialog()
