# somov Toolbox — the Settings items of somov.org in one window.
# Open source: https://somov.org/toolbox/  ·  Windows PowerShell 5.1, WPF.
# Saved as UTF-8 with BOM: PowerShell 5.1 reads files without a BOM as ANSI and would garble Russian text.

$ToolboxVersion = '1.0.3'
$FeedUrl = 'https://somov.org/toolbox/items.json'
$InstallDir = Join-Path $env:ProgramData 'somov\Toolbox'

# GitHub Pages and dl3 need TLS 1.2; PowerShell 5.1 on Windows 10 may still default to SSL3/TLS 1.0
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

# ---------------------------------------------------------------- core

function Get-ToolboxLanguage([string]$Culture) {
  if ($Culture -like 'ru*') { 'ru' } else { 'en' }
}

function Get-OsFamily([int]$Build) {
  if ($Build -ge 22000) { '11' } else { '10' }
}

function Compare-ToolboxVersion([string]$A, [string]$B) {
  $x = [version]$A; $y = [version]$B
  if ($x -gt $y) { 1 } elseif ($x -lt $y) { -1 } else { 0 }
}

# The list of items: fresh from the site (and cached next to the script), or the cache when offline.
function Get-ToolboxFeed([string]$Url, [string]$CachePath) {
  try {
    $feed = Invoke-RestMethod -Uri $Url -UseBasicParsing -TimeoutSec 8 -UserAgent "somov-toolbox/$ToolboxVersion"
    try {
      New-Item -ItemType Directory -Force (Split-Path -Parent $CachePath) | Out-Null
      $feed | ConvertTo-Json -Depth 12 | Set-Content -Path $CachePath -Encoding UTF8
    } catch { }
    return @{ Feed = $feed; Offline = $false }
  } catch {
    if (Test-Path $CachePath) {
      try { return @{ Feed = (Get-Content $CachePath -Raw -Encoding UTF8 | ConvertFrom-Json); Offline = $true } } catch { }
    }
    return @{ Feed = [pscustomobject]@{ schema = 1; categories = @(); items = @() }; Offline = $true }
  }
}

# What the window shows: items for this Windows only, the site's category order, advanced items apart.
function Select-ToolboxItems($Feed, [string]$Os) {
  $items = @($Feed.items | Where-Object { -not $_.os -or $_.os -eq $Os })
  $categories = [ordered]@{}
  foreach ($c in $Feed.categories) {
    $list = @($items | Where-Object { $_.category -eq $c.id -and -not $_.advanced })
    if ($list.Count) { $categories[$c.id] = $list }
  }
  $recommended = foreach ($id in 'vcpp-runtimes', 'directx') { $items | Where-Object id -eq $id }
  @{
    Recommended = @($recommended)
    Categories  = $categories
    Advanced    = @($items | Where-Object { $_.advanced })
  }
}

function Get-ItemAction($Item) {
  switch ($Item.kind) {
    'reg'      { 'reg' }
    'script'   { 'script' }
    'exe'      { 'exe' }
    'archive'  { if ($Item.run) { 'archive-run' } else { 'archive-open' } }
    'commands' { 'commands' }
    'info'     { 'info' }
    default    { 'link' }
  }
}

# ---------------------------------------------------------------- texts

$script:Lang = Get-ToolboxLanguage (Get-UICulture).Name
$Strings = @{
  ru = @{
    Cancelled      = 'Отменено'
    Done           = 'Готово'
    Failed         = 'Ошибка'
    WindowClosed   = 'окно закрыто раньше времени. Примените этот пункт ещё раз'
    NoInternet     = 'нет интернета'
    PressEnter     = 'Готово. Нажмите Enter, чтобы закрыть окно'
    PickFolder     = 'Выберите папку для драйверов'
    DefenderHint   = 'Защитник Windows заблокировал файл. Выключите «Защиту в реальном времени» и «Защиту от подделки» в Безопасности Windows (страница уже открыта), затем нажмите «Применить» ещё раз.'
    CopyOnly       = 'Эти команды нужно скопировать и изменить под себя'
    Apply          = 'Применить выбранное'
    Applying       = 'Выполняется: {0}'
    Summary        = 'Готово: {0}. Ошибок: {1}.'
    NothingTicked  = 'Отметьте хотя бы один пункт'
    Selected       = 'Выбрано: {0}'
    ClearAll       = 'Снять всё'
    Recommended    = 'Рекомендуем установить'
    Advanced       = 'Для опытных'
    AdvancedNote   = 'Эти пункты меняют систему глубоко. Применяйте, только если понимаете, зачем.'
    OpenOnSite     = 'Открыть на сайте'
    Site           = 'Сайт'
    Offline        = 'Для работы тулбокса нужен интернет. Подключитесь и нажмите «Проверить снова».'
    Retry          = 'Проверить снова'
    Version        = 'Версия {0}'
    Updated        = 'Toolbox обновлён до {0}'
    WhatsNew       = 'Что нового в {0}'
    Close          = 'Понятно'
  }
  en = @{
    Cancelled      = 'Cancelled'
    Done           = 'Done'
    Failed         = 'Error'
    WindowClosed   = 'the window was closed too early. Apply this item again'
    NoInternet     = 'no internet'
    PressEnter     = 'Done. Press Enter to close this window'
    PickFolder     = 'Choose a folder for the drivers'
    DefenderHint   = 'Windows Defender blocked the file. Turn off Real-time protection and Tamper Protection in Windows Security (the page is open now), then press Apply again.'
    CopyOnly       = 'Copy these commands and adjust them for your PC'
    Apply          = 'Apply selected'
    Applying       = 'Running: {0}'
    Summary        = 'Done: {0}. Errors: {1}.'
    NothingTicked  = 'Tick at least one item'
    Selected       = 'Selected: {0}'
    ClearAll       = 'Clear all'
    Recommended    = 'Recommended to install'
    Advanced       = 'Advanced'
    AdvancedNote   = 'These items change the system deeply. Use them only if you know why.'
    OpenOnSite     = 'Open on the site'
    Site           = 'Website'
    Offline        = 'somov Toolbox needs the internet. Connect and press “Check again”.'
    Retry          = 'Check again'
    Version        = 'Version {0}'
    Updated        = 'Toolbox updated to {0}'
    WhatsNew       = 'What is new in {0}'
    Close          = 'Got it'
  }
}
function T([string]$Key) { $Strings[$script:Lang][$Key] }

# What changed in $ToolboxVersion: rewrite these lines with every release. Shown once after an update
# and any time by a click on the version number.
$News = @{
  ru = @(
    'Очистка временных файлов больше не заканчивается ложной ошибкой.'
    'Окна скриптов закрываются сами, нажимать клавишу больше не нужно.'
    'Порядок с выбором: видно, сколько отмечено в каждой вкладке, готовые пункты снимаются сами, есть кнопка «Снять всё».'
    'Для Windows 10 есть свои твики: чистая панель задач, тёмная тема, «Этот компьютер» на рабочем столе и другие.'
  )
  en = @(
    'Cleaning temporary files no longer ends with a false error.'
    'Script windows close by themselves, no key press needed.'
    'Clear selection: every tab shows how many items are ticked, finished ones are unticked, and there is a Clear all button.'
    'Windows 10 has its own tweaks: clean taskbar, dark theme, This PC on the desktop and more.'
  )
}

# ---------------------------------------------------------------- running items

# Not in %TEMP%: the "Clean temporary files" script empties that folder and deleted itself while running (exit code 1)
$WorkDir = Join-Path $InstallDir 'work'
$ArchiveDir = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Downloads\somov'

function Save-ToolboxFile([string]$Url, [string]$Dest) {
  $uriHost = ([uri]$Url).Host
  if ($uriHost -notin 'dl3.somov.org', 'somov.org') { throw "Refused: $uriHost is not a somov.org server" }
  New-Item -ItemType Directory -Force (Split-Path -Parent $Dest) | Out-Null
  Invoke-WebRequest -Uri $Url -OutFile $Dest -UseBasicParsing -UserAgent "somov-toolbox/$ToolboxVersion"
  $Dest
}

function Select-ToolboxFolder {
  Add-Type -AssemblyName System.Windows.Forms
  $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
  $dialog.Description = T 'PickFolder'
  if ($dialog.ShowDialog() -eq 'OK') { $dialog.SelectedPath } else { $null }
}

# A visible PowerShell window that stays until the user has read the result. The code travels as
# -EncodedCommand (Base64 of UTF-16LE): quotes, spaces and Cyrillic in folder names survive. Returns $true on success.
function Invoke-ToolboxPowerShell([string]$Code) {
  $wrapped = "`$ErrorActionPreference = 'Stop'; `$c = 0; try { & { $Code } } catch { Write-Host `$_ -ForegroundColor Red; `$c = 1 }; Write-Host; Read-Host '$(T 'PressEnter')'; exit `$c"
  $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($wrapped))
  $p = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $encoded -Wait -PassThru
  $p.ExitCode -eq 0
}

# Opens a web page in the user's normal browser: through explorer.exe it does not inherit the toolbox's admin rights
function Open-ToolboxUrl([string]$Url) {
  Start-Process explorer.exe -ArgumentList "`"$Url`""
}

# cmd strips the outer quotes of /c, so the command gets one extra pair: paths with ( ) & still work
# -NoPause: the script reads an empty input, so its "Press any key" at the end does not wait: the toolbox shows the result
function Start-ToolboxCmd([string]$Path, [string]$WorkingDirectory, [switch]$NoPause) {
  $end = if ($NoPause) { ' <nul' } else { '' }
  Start-Process cmd.exe -ArgumentList "/c `"`"$Path`"$end`"" -WorkingDirectory $WorkingDirectory -Wait -PassThru
}

# 3010 and 1641 mean "done, restart needed"
function Get-ExitResult($Process, [int[]]$OkCodes = @(0)) {
  $code = [int]$Process.ExitCode
  if ($code -eq -1073741510) { return @{ Ok = $false; Message = T 'WindowClosed' } }   # 0xC000013A: closed with the cross
  if ($code -in $OkCodes) { @{ Ok = $true; Message = T 'Done' } } else { @{ Ok = $false; Message = "$(T 'Failed'): exit code $code" } }
}

function Get-SystemDriveCommand {
  $letter = $env:SystemDrive.TrimEnd(':')
  $media = try { (Get-Partition -DriveLetter $letter | Get-Disk | Get-PhysicalDisk -ErrorAction Stop).MediaType } catch { 'SSD' }
  if ("$media" -eq 'HDD') { "Optimize-Volume -DriveLetter $letter -Defrag -Verbose" } else { "Optimize-Volume -DriveLetter $letter -ReTrim -Verbose" }
}

# Runs one item. $File is one entry of $Item.files (or of $Item.commands for command items).
function Invoke-ToolboxItem($Item, $File, [scriptblock]$Log) {
  try {
    switch (Get-ItemAction $Item) {
      'reg' {
        $dest = Save-ToolboxFile $File.url (Join-Path $WorkDir $File.name)
        $p = Start-Process reg.exe -ArgumentList "import `"$dest`"" -Wait -PassThru -WindowStyle Hidden
        return (Get-ExitResult $p)
      }
      'script' {
        $dest = Save-ToolboxFile $File.url (Join-Path $WorkDir $File.name)
        return (Get-ExitResult (Start-ToolboxCmd $dest $WorkDir -NoPause))
      }
      'exe' {
        $dest = Save-ToolboxFile $File.url (Join-Path $WorkDir $File.name)
        return (Get-ExitResult (Start-Process $dest -Wait -PassThru) 0, 3010, 1641)
      }
      'archive-run' {
        $folder = Join-Path $ArchiveDir $Item.id
        $dest = Save-ToolboxFile $File.url (Join-Path $folder $File.name)
        Expand-Archive -Path $dest -DestinationPath $folder -Force
        return (Get-ExitResult (Start-ToolboxCmd (Join-Path $folder $Item.run) $folder) 0, 3010, 1641)
      }
      'archive-open' {
        $folder = Join-Path $ArchiveDir $Item.id
        $dest = Save-ToolboxFile $File.url (Join-Path $folder $File.name)
        if ($dest -like '*.zip') { Expand-Archive -Path $dest -DestinationPath $folder -Force }
        Start-Process explorer.exe $folder
        return @{ Ok = $true; Message = T 'Done' }
      }
      'commands' {
        switch ($Item.id) {
          'backup-drivers' {
            $folder = Select-ToolboxFolder
            if (-not $folder) { return @{ Ok = $false; Message = T 'Cancelled' } }
            $code = $File.code.Replace('D:\your_folder\*.inf', "`"$folder\*.inf`"").Replace('D:\your_folder', "`"$folder`"")
            if (Invoke-ToolboxPowerShell $code) { return @{ Ok = $true; Message = T 'Done' } }
            return @{ Ok = $false; Message = T 'Failed' }
          }
          'optimize-volume' {
            if (Invoke-ToolboxPowerShell (Get-SystemDriveCommand)) { return @{ Ok = $true; Message = T 'Done' } }
            return @{ Ok = $false; Message = T 'Failed' }
          }
          default { return @{ Ok = $false; Message = T 'CopyOnly' } }
        }
      }
      default {
        Open-ToolboxUrl $Item.page.$script:Lang
        return @{ Ok = $true; Message = '' }
      }
    }
  } catch {
    if ($Item.id -eq 'defender-remover') {
      Start-Process 'windowsdefender://threatsettings'
      return @{ Ok = $false; Message = T 'DefenderHint' }
    }
    $text = "$_"
    if ($_.Exception -is [System.Net.WebException] -and -not $_.Exception.Response) { $text = T 'NoInternet' }
    return @{ Ok = $false; Message = "$(T 'Failed'): $text" }
  }
}

# Runs the ticked items one after another; one failure never stops the rest.
function Invoke-ToolboxBatch($Selections, [scriptblock]$Log) {
  $done = 0; $failed = @()
  foreach ($s in $Selections) {
    try { $r = Invoke-ToolboxItem -Item $s.Item -File $s.File -Log $Log }
    catch { $r = @{ Ok = $false; Message = "$_" } }
    if ($r.Ok) { $done++ } else { $failed += $s.Item.id }
    & $Log $s.Item $r
  }
  @{ Done = $done; Failed = $failed }
}

# ---------------------------------------------------------------- window

$Links = @{
  Telegram = 'https://t.me/windows_by_somov'
  Site     = 'https://somov.org/'
  YouTube  = ''   # set when the channel exists: the button appears by itself
}

function Test-IsAdmin {
  ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-OsText {
  $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
  $edition = @{ IoTEnterpriseS = 'IoT Enterprise LTSC'; EnterpriseS = 'Enterprise LTSC'; Enterprise = 'Enterprise'; Professional = 'Pro'; Core = 'Home' }[$cv.EditionID]
  if (-not $edition) { $edition = $cv.EditionID }
  "Windows $(Get-OsFamily ([int]$cv.CurrentBuild)) $edition $($cv.DisplayVersion) · $($cv.CurrentBuild).$($cv.UBR)"
}

$Xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="somov Toolbox" Width="1080" Height="720" MinWidth="820" MinHeight="560"
        WindowStartupLocation="CenterScreen" Background="#0f1115" Foreground="#f0f2f5"
        FontFamily="Segoe UI" FontSize="14" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <SolidColorBrush x:Key="Muted" Color="#a9b0bc"/>
    <SolidColorBrush x:Key="Line" Color="#262a33"/>
    <Style x:Key="Quiet" TargetType="Button">
      <Setter Property="Foreground" Value="#f0f2f5"/>
      <Setter Property="Background" Value="#171a21"/>
      <Setter Property="Padding" Value="14,7"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="8" BorderBrush="#2b303a" BorderThickness="1" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#20242d"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Accent" TargetType="Button" BasedOn="{StaticResource Quiet}">
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="#2563eb" CornerRadius="10" Padding="22,11">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.FontWeight="SemiBold"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#1d4ed8"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Background" Value="#2b303a"/><Setter Property="Foreground" Value="#6b7280"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ListBoxItem">
      <Setter Property="Foreground" Value="#a9b0bc"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ListBoxItem">
            <Border x:Name="b" Background="Transparent" CornerRadius="8" Padding="12,9" Margin="0,1">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#171a21"/></Trigger>
              <Trigger Property="IsSelected" Value="True"><Setter TargetName="b" Property="Background" Value="#20242d"/><Setter Property="Foreground" Value="#f0f2f5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Tick box in the site's style: a rounded dark square, blue with a check mark when ticked -->
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="#f0f2f5"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Grid Background="Transparent">
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <Border x:Name="box" Width="18" Height="18" CornerRadius="5" BorderThickness="1.5" BorderBrush="#3d4350" Background="#171a21" VerticalAlignment="Top" Margin="0,1,10,0">
                <Path x:Name="mark" Data="M 3.5 8.5 L 7 12 L 13.5 4.5" Stroke="White" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" Visibility="Collapsed"/>
              </Border>
              <ContentPresenter Grid.Column="1" VerticalAlignment="Top"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="box" Property="BorderBrush" Value="#5b6474"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="box" Property="Background" Value="#2563eb"/>
                <Setter TargetName="box" Property="BorderBrush" Value="#2563eb"/>
                <Setter TargetName="mark" Property="Visibility" Value="Visible"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Thin dark scroll bar instead of the light system one -->
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="8"/>
      <Setter Property="MinWidth" Value="8"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Track x:Name="PART_Track" IsDirectionReversed="True">
              <Track.Thumb>
                <Thumb>
                  <Thumb.Template>
                    <ControlTemplate TargetType="Thumb"><Border Background="#2b303a" CornerRadius="4"/></ControlTemplate>
                  </Thumb.Template>
                </Thumb>
              </Track.Thumb>
            </Track>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Grid Margin="28,22,28,20">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <Grid Grid.Row="0" Margin="0,0,0,18">
      <StackPanel>
        <StackPanel Orientation="Horizontal">
          <TextBlock Text="somov Toolbox" FontSize="22" FontWeight="Bold"/>
          <Button x:Name="VersionButton" Style="{StaticResource Quiet}" FontSize="12" Foreground="{StaticResource Muted}" Padding="9,3" Margin="12,3,0,0" VerticalAlignment="Center"/>
        </StackPanel>
        <TextBlock x:Name="OsText" Foreground="{StaticResource Muted}" Margin="0,4,0,0"/>
      </StackPanel>
      <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
        <Button x:Name="YouTubeButton" Style="{StaticResource Quiet}" Content="YouTube" Margin="0,0,8,0" Visibility="Collapsed"/>
        <Button x:Name="TelegramButton" Style="{StaticResource Quiet}" Content="Telegram" Margin="0,0,8,0"/>
        <Button x:Name="SiteButton" Style="{StaticResource Quiet}"/>
      </StackPanel>
    </Grid>
    <StackPanel Grid.Row="1">
      <Border x:Name="OfflineBanner" Background="#2a2112" BorderBrush="#5c4518" BorderThickness="1" CornerRadius="10" Padding="16,12" Margin="0,0,0,16" Visibility="Collapsed">
        <Grid>
          <TextBlock x:Name="OfflineText" Foreground="#f5d38a" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,160,0"/>
          <Button x:Name="RetryButton" Style="{StaticResource Quiet}" HorizontalAlignment="Right"/>
        </Grid>
      </Border>
      <Border x:Name="NewsBanner" Background="#121c30" BorderBrush="#24417a" BorderThickness="1" CornerRadius="10" Padding="16,12" Margin="0,0,0,16" Visibility="Collapsed">
        <Grid>
          <StackPanel Margin="0,0,130,0">
            <TextBlock x:Name="NewsTitle" Foreground="#8fb4ff" FontWeight="SemiBold" TextWrapping="Wrap"/>
            <StackPanel x:Name="NewsLines" Margin="0,4,0,0"/>
          </StackPanel>
          <Button x:Name="NewsClose" Style="{StaticResource Quiet}" HorizontalAlignment="Right" VerticalAlignment="Top"/>
        </Grid>
      </Border>
    </StackPanel>
    <Grid Grid.Row="2">
      <Grid.ColumnDefinitions><ColumnDefinition Width="260"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
      <ListBox x:Name="CategoryList" Background="Transparent" BorderThickness="0" Padding="0" Margin="0,0,20,0" ScrollViewer.HorizontalScrollBarVisibility="Disabled"/>
      <Border Grid.Column="1" BorderBrush="{StaticResource Line}" BorderThickness="1,0,0,0" Padding="24,0,0,0">
        <ScrollViewer x:Name="ItemsScroll" VerticalScrollBarVisibility="Auto">
          <StackPanel x:Name="ItemsHost" Margin="0,0,12,0"/>
        </ScrollViewer>
      </Border>
    </Grid>
    <Grid Grid.Row="3" Margin="0,18,0,0">
      <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
      <StackPanel VerticalAlignment="Center" Margin="0,0,20,0">
        <TextBlock x:Name="ProgressText" Foreground="{StaticResource Muted}" TextWrapping="Wrap"/>
        <TextBox x:Name="LogBox" Background="Transparent" BorderThickness="0" Foreground="{StaticResource Muted}" FontSize="12" IsReadOnly="True" TextWrapping="Wrap" MaxHeight="72" VerticalScrollBarVisibility="Auto" Margin="0,4,0,0"/>
      </StackPanel>
      <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Bottom">
        <Button x:Name="ClearButton" Style="{StaticResource Quiet}" Margin="0,0,10,0" Padding="16,10" Visibility="Hidden"/>
        <Button x:Name="ApplyButton" Style="{StaticResource Accent}"/>
      </StackPanel>
    </Grid>
  </Grid>
</Window>
'@

function New-TextBlock([string]$Text, [string]$Color = '#a9b0bc', [double]$Size = 13, [string]$Weight = 'Normal') {
  $t = New-Object System.Windows.Controls.TextBlock
  $t.Text = $Text; $t.TextWrapping = 'Wrap'; $t.FontSize = $Size; $t.FontWeight = $Weight
  $t.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString($Color)
  $t
}

# One item: tick box(es) or an "Open on the site" button, the description and the warning
function New-ItemBlock($Item, [string]$Lang) {
  $panel = New-Object System.Windows.Controls.StackPanel
  $panel.Margin = '0,0,0,18'
  $action = Get-ItemAction $Item
  $title = $Item.title.$Lang
  $choices = switch ($action) {
    { $_ -in 'reg', 'script', 'exe', 'archive-run', 'archive-open' } {
      if (@($Item.files).Count -gt 1) { foreach ($f in $Item.files) { @{ Label = $f.label; File = $f } } }
      else { @{ Label = $title; File = $Item.files[0] } }
    }
    'commands' {
      if ($Item.id -eq 'backup-drivers') { foreach ($c in $Item.commands) { @{ Label = $c.label.$Lang; File = $c } } }
      elseif ($Item.id -eq 'optimize-volume') { @{ Label = $title; File = $Item.commands[0] } }
    }
  }
  if (@($Item.files).Count -gt 1 -or $Item.id -eq 'backup-drivers') { $panel.Children.Add((New-TextBlock $title '#f0f2f5' 14 'SemiBold')) | Out-Null }
  if ($choices) {
    foreach ($c in @($choices)) {
      $cb = New-Object System.Windows.Controls.CheckBox
      $label = New-TextBlock $c.Label '#f0f2f5' 14 $(if (@($choices).Count -gt 1) { 'Normal' } else { 'SemiBold' })
      $cb.Content = $label
      $cb.Tag = @{ Item = $Item; File = $c.File }
      $cb.Margin = '0,4,0,0'
      $panel.Children.Add($cb) | Out-Null
    }
  } else {
    $panel.Children.Add((New-TextBlock $title '#f0f2f5' 14 'SemiBold')) | Out-Null
  }
  $desc = New-TextBlock $Item.desc.$Lang
  $desc.Margin = '28,4,0,0'
  $panel.Children.Add($desc) | Out-Null
  if ($Item.warning) {
    $w = New-TextBlock $Item.warning.$Lang '#f5d38a' 12.5
    $w.Margin = '28,4,0,0'
    $panel.Children.Add($w) | Out-Null
  }
  if (-not $choices) {
    $b = New-Object System.Windows.Controls.Button
    $b.Content = T 'OpenOnSite'; $b.Tag = $Item.page.$Lang
    $b.Style = $script:Window.FindResource('Quiet')
    $b.HorizontalAlignment = 'Left'; $b.Margin = '28,8,0,0'
    $b.Add_Click({ param($s) Open-ToolboxUrl $s.Tag })
    $panel.Children.Add($b) | Out-Null
  }
  $panel
}

function Get-ToolboxChecks($Window) { $script:Checks }

# An item can stand in two tabs (Visual C++ and DirectX are also in "Recommended"): the same key, one tick
function Get-CheckKey($Check) { "$($Check.Tag.Item.id)|$($Check.Tag.File.name)|$($Check.Tag.File.code)" }

# The ticked boxes of all tabs, each item once
function Get-TickedChecks {
  $seen = @{}
  foreach ($c in $script:Checks) {
    if (-not $c.IsChecked) { continue }
    $key = Get-CheckKey $c
    if (-not $seen[$key]) { $seen[$key] = $true; $c }
  }
}

function Get-CheckTitle($Check) { $Check.Content.Text }

# Shows what is ticked: a number on every tab and on the Apply button, the names next to it
function Update-ToolboxSelection {
  $w = $script:Window
  $ticked = @(Get-TickedChecks)
  foreach ($id in @($script:TabCounts.Keys)) {
    $n = @($script:PanelChecks[$id] | Where-Object { $_.IsChecked }).Count
    $script:TabCounts[$id].Text = $(if ($n) { "$n" } else { '' })
  }
  $w.FindName('ApplyButton').Content = $(if ($ticked.Count) { "$(T 'Apply') ($($ticked.Count))" } else { T 'Apply' })
  $w.FindName('ClearButton').Visibility = $(if ($ticked.Count) { 'Visible' } else { 'Hidden' })
  if (-not $script:Applying) {
    $w.FindName('ProgressText').Text = $(if ($ticked.Count) { (T 'Selected') -f ((@($ticked) | ForEach-Object { Get-CheckTitle $_ }) -join ', ') } else { '' })
  }
}

# One tick changed (by the user or by the toolbox): its twin in another tab follows
function Sync-ToolboxCheck($Check) {
  if ($script:Syncing) { return }
  $script:Syncing = $true
  try {
    $key = Get-CheckKey $Check
    foreach ($c in $script:Checks) { if ((Get-CheckKey $c) -eq $key) { $c.IsChecked = $Check.IsChecked } }
  } finally { $script:Syncing = $false }
  Update-ToolboxSelection
}

function Set-ToolboxOnline($Window, [bool]$Offline) {
  $Window.FindName('OfflineBanner').Visibility = $(if ($Offline) { 'Visible' } else { 'Collapsed' })
  $Window.FindName('ApplyButton').IsEnabled = -not $Offline
}

# The "what is new" block: by itself after an update, or by a click on the version number
function Show-ToolboxNews($Window, [bool]$Updated) {
  $Window.FindName('NewsTitle').Text = (T $(if ($Updated) { 'Updated' } else { 'WhatsNew' })) -f $ToolboxVersion
  $Window.FindName('NewsBanner').Visibility = 'Visible'
}

function New-ToolboxWindow($Model, [string]$Lang) {
  Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
  $script:Lang = $Lang
  $w = [Windows.Markup.XamlReader]::Parse($Xaml)
  $script:Window = $w
  $script:Checks = New-Object System.Collections.ArrayList
  $w.FindName('OsText').Text = $Model.OsText
  $tg = $w.FindName('TelegramButton'); $tg.Tag = $Links.Telegram; $tg.Add_Click({ param($s) Open-ToolboxUrl $s.Tag })
  $site = $w.FindName('SiteButton'); $site.Content = T 'Site'; $site.Tag = $Links.Site; $site.Add_Click({ param($s) Open-ToolboxUrl $s.Tag })
  if ($Links.YouTube) { $yt = $w.FindName('YouTubeButton'); $yt.Visibility = 'Visible'; $yt.Tag = $Links.YouTube; $yt.Add_Click({ param($s) Open-ToolboxUrl $s.Tag }) }
  $w.FindName('OfflineText').Text = T 'Offline'
  $w.FindName('RetryButton').Content = T 'Retry'
  $w.FindName('ApplyButton').Content = T 'Apply'
  foreach ($line in $News[$Lang]) {
    $t = New-TextBlock "•  $line" '#c9d3e4'; $t.Margin = '0,3,0,0'
    $w.FindName('NewsLines').Children.Add($t) | Out-Null
  }
  $w.FindName('NewsClose').Content = T 'Close'
  $w.FindName('NewsClose').Add_Click({ $script:Window.FindName('NewsBanner').Visibility = 'Collapsed' })
  $w.FindName('VersionButton').Content = (T 'Version') -f $ToolboxVersion
  $w.FindName('VersionButton').Add_Click({
    $banner = $script:Window.FindName('NewsBanner')
    if ($banner.Visibility -eq 'Visible') { $banner.Visibility = 'Collapsed' } else { Show-ToolboxNews $script:Window $false }
  })
  if ($Model.Updated) { Show-ToolboxNews $w $true }

  # One panel per category, built once so ticks survive switching
  $script:Panels = [ordered]@{}
  $sel = $Model.Selection
  $first = $true
  foreach ($id in $sel.Categories.Keys) {
    $p = New-Object System.Windows.Controls.StackPanel
    if ($first -and @($sel.Recommended).Count) {
      $p.Children.Add((New-TextBlock (T 'Recommended') '#8fb4ff' 12.5 'SemiBold')) | Out-Null
      foreach ($i in $sel.Recommended) { $p.Children.Add((New-ItemBlock $i $Lang)) | Out-Null }
      $sep = New-Object System.Windows.Controls.Border; $sep.Height = 1; $sep.Margin = '0,4,0,22'
      $sep.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#262a33')
      $p.Children.Add($sep) | Out-Null
    }
    foreach ($i in $sel.Categories[$id]) {
      if ($first -and $i.id -in @($sel.Recommended).id) { continue }
      $p.Children.Add((New-ItemBlock $i $Lang)) | Out-Null
    }
    $script:Panels[$id] = $p
    $first = $false
  }
  if (@($sel.Advanced).Count) {
    $p = New-Object System.Windows.Controls.StackPanel
    $note = New-TextBlock (T 'AdvancedNote') '#f5d38a' 13; $note.Margin = '0,0,0,18'
    $p.Children.Add($note) | Out-Null
    foreach ($i in $sel.Advanced) { $p.Children.Add((New-ItemBlock $i $Lang)) | Out-Null }
    $script:Panels['advanced'] = $p
  }
  $script:Applying = $false
  $script:Syncing = $false
  $script:PanelChecks = @{}
  $script:TabCounts = @{}
  foreach ($id in $script:Panels.Keys) {
    $p = $script:Panels[$id]
    $script:PanelChecks[$id] = New-Object System.Collections.ArrayList
    foreach ($child in $p.Children) {
      if ($child -is [System.Windows.Controls.StackPanel]) {
        foreach ($c in $child.Children) { 
          if ($c -isnot [System.Windows.Controls.CheckBox]) { continue }
          [void]$script:Checks.Add($c); [void]$script:PanelChecks[$id].Add($c)
          $c.Add_Checked({ param($s) Sync-ToolboxCheck $s }); $c.Add_Unchecked({ param($s) Sync-ToolboxCheck $s })
        }
      }
    }
  }

  $list = $w.FindName('CategoryList')
  foreach ($id in $script:Panels.Keys) {
    $li = New-Object System.Windows.Controls.ListBoxItem
    $li.Tag = $id
    $name = New-Object System.Windows.Controls.TextBlock
    $name.Text = $(if ($id -eq 'advanced') { T 'Advanced' } else { ($Model.Feed.categories | Where-Object id -eq $id).title.$Lang })
    $number = New-TextBlock '' '#8fb4ff' 13 'SemiBold'
    [System.Windows.Controls.DockPanel]::SetDock($number, 'Right')
    $row = New-Object System.Windows.Controls.DockPanel
    [void]$row.Children.Add($number); [void]$row.Children.Add($name)
    $script:TabCounts[$id] = $number
    $li.Content = $row
    [void]$list.Items.Add($li)
  }
  $host_ = $w.FindName('ItemsHost')
  $panels = $script:Panels   # a closure gets its own $script: scope, so the panels travel as a local
  $show = {
    $id = $list.SelectedItem.Tag
    $host_.Children.Clear()
    $host_.Children.Add($panels[$id]) | Out-Null
    $w.FindName('ItemsScroll').ScrollToTop()
  }.GetNewClosure()
  $list.Add_SelectionChanged($show)
  $list.SelectedIndex = 0
  & $show

  Set-ToolboxOnline $w $Model.Offline
  $w.FindName('RetryButton').Add_Click({
    $r = Get-ToolboxFeed -Url $FeedUrl -CachePath (Join-Path $InstallDir 'items.json')
    Set-ToolboxOnline $script:Window $r.Offline
  })
  $w.FindName('ApplyButton').Add_Click({ Start-ToolboxApply })
  $w.FindName('ClearButton').Content = T 'ClearAll'
  $w.FindName('ClearButton').Add_Click({ foreach ($c in @(Get-TickedChecks)) { $c.IsChecked = $false } })
  $w
}

# The body of the background job. Self-contained (it runs as text in a new runspace): it loads the script,
# runs the batch, reports every line to $Queue and ALWAYS ends with the ::done:: marker, even after an error.
function Invoke-ToolboxApplyJob($ScriptPath, $Selections, $Queue, $Lang) {
  $done = 0; $failed = 0
  try {
    . $ScriptPath
    $script:Lang = $Lang
    $step = @{ Index = -1 }   # the batch reports the items in the order they were ticked
    $log = { param($Item, $r) $step.Index++; if ($r.Ok) { $Queue.Enqueue("::ok::$($step.Index)") }; $Queue.Enqueue("$(if ($r.Ok) { '✓' } else { '✗' }) $($Item.title.$Lang) — $($r.Message)") }
    $res = Invoke-ToolboxBatch -Selections $Selections -Log $log
    $done = $res.Done; $failed = @($res.Failed).Count
  } catch {
    $Queue.Enqueue("✗ $_")
    $failed = [Math]::Max(1, @($Selections).Count - $done)
  } finally {
    $Queue.Enqueue("::done::$done::$failed")
  }
}

# Runs the ticked items in a background runspace so the window stays alive while installers run
function Start-ToolboxApply {
  $w = $script:Window
  $ticked = @(Get-TickedChecks)
  $progress = $w.FindName('ProgressText')
  if (-not $ticked.Count) { $progress.Text = T 'NothingTicked'; return }
  $selections = @($ticked | ForEach-Object { $_.Tag })
  $w.FindName('ApplyButton').IsEnabled = $false
  $script:Applying = $true   # the names give way to the progress until the run ends
  $w.FindName('LogBox').Clear()   # the results of this run only
  $queue = [System.Collections.Concurrent.ConcurrentQueue[string]]::new()
  $script:ApplyQueue = $queue
  $script:ApplyTicked = $ticked
  $rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open()
  $ps = [powershell]::Create(); $ps.Runspace = $rs
  [void]$ps.AddScript(${function:Invoke-ToolboxApplyJob}.ToString()).AddArgument($PSCommandPath).AddArgument($selections).AddArgument($queue).AddArgument($script:Lang)
  $script:ApplyHandle = $ps.BeginInvoke()
  $script:ApplyPs = $ps
  $script:ApplyRs = $rs
  $progress.Text = (T 'Applying') -f (($ticked | ForEach-Object { Get-CheckTitle $_ }) -join ', ')
  $timer = New-Object System.Windows.Threading.DispatcherTimer
  $timer.Interval = [TimeSpan]::FromMilliseconds(300)
  $timer.Add_Tick({
    $line = $null
    # The job died without its done marker (should not happen, the job always sends one): end here
    if ($script:ApplyQueue.IsEmpty -and "$($script:ApplyPs.InvocationStateInfo.State)" -in 'Failed', 'Completed', 'Stopped') {
      $script:ApplyQueue.Enqueue("✗ $($script:ApplyPs.InvocationStateInfo.Reason)")
      $script:ApplyQueue.Enqueue('::done::0::?')
    }
    while ($script:ApplyQueue.TryDequeue([ref]$line)) {
      if ($line -like '::done::*') {
        $parts = $line -split '::'
        $script:Window.FindName('ProgressText').Text = (T 'Summary') -f $parts[2], $parts[3]
        $script:Window.FindName('ApplyButton').IsEnabled = $true
        $script:Applying = $false
        $this.Stop()
        $script:ApplyPs.Dispose(); $script:ApplyRs.Dispose()
        break
      } elseif ($line -like '::ok::*') {
        $script:ApplyTicked[[int]($line -split '::')[2]].IsChecked = $false   # done: not run again by the next Apply
      } else {
        $box = $script:Window.FindName('LogBox'); $box.AppendText("$line`r`n"); $box.ScrollToEnd()
      }
    }
  })
  $timer.Start()
}

# ---------------------------------------------------------------- update and install

$VersionUrl = 'https://somov.org/toolbox/version.json'
$ScriptUrl = 'https://somov.org/toolbox/somov-toolbox.ps1'

function Test-FileHash([string]$Path, [string]$Sha256) {
  (Get-FileHash $Path -Algorithm SHA256).Hash -eq $Sha256.ToUpper()
}

# A newer script from the site replaces $Target only when its SHA-256 matches version.json
function Update-Toolbox([string]$Target = (Join-Path $InstallDir 'somov-toolbox.ps1')) {
  try {
    $remote = Invoke-RestMethod -Uri $VersionUrl -UseBasicParsing -TimeoutSec 5 -UserAgent "somov-toolbox/$ToolboxVersion"
    if ((Compare-ToolboxVersion $remote.version $ToolboxVersion) -le 0) { return $false }
    $tmp = Save-ToolboxFile $ScriptUrl (Join-Path $WorkDir 'somov-toolbox.new.ps1')
    if (-not (Test-FileHash $tmp $remote.sha256)) { return $false }
    Copy-Item $tmp $Target -Force
    return $true
  } catch { return $false }
}

# True once after an update. The last version that ran is kept next to the script. Version 1.0.0 kept nothing:
# after its update the downloaded file is still in its folder in %TEMP%, and it is this very script.
function Test-ToolboxUpdated(
  [string]$StatePath = (Join-Path $InstallDir 'last-version.txt'),
  [string]$Downloaded = (Join-Path $env:TEMP 'somov-toolbox\somov-toolbox.new.ps1'),
  [string]$Self = $PSCommandPath
) {
  $updated = $false
  try {
    if (Test-Path $StatePath) {
      $updated = (Compare-ToolboxVersion $ToolboxVersion "$(Get-Content $StatePath -TotalCount 1)".Trim()) -gt 0
    } elseif (Test-Path $Downloaded) {
      $updated = Test-FileHash $Downloaded (Get-FileHash $Self -Algorithm SHA256).Hash
    }
  } catch { }
  try { Set-Content $StatePath -Value $ToolboxVersion -Encoding ASCII } catch { }
  $updated
}

function New-ToolboxShortcut([string]$Script, [string]$LinkPath) {
  $shell = New-Object -ComObject WScript.Shell
  $lnk = $shell.CreateShortcut($LinkPath)
  $lnk.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
  $lnk.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$Script`""
  $lnk.IconLocation = "$env:SystemRoot\System32\imageres.dll,109"
  $lnk.Description = 'somov Toolbox'
  $lnk.Save()
}

# A copy started from a downloaded zip moves into ProgramData, so every copy updates in one place.
# Returns the installed script path, or $null when this already is the installed copy.
function Install-ToolboxCopy([string]$From = $PSScriptRoot, [string]$To = $InstallDir) {
  if ([IO.Path]::GetFullPath($From).TrimEnd('\') -eq [IO.Path]::GetFullPath($To).TrimEnd('\')) { return $null }
  New-Item -ItemType Directory -Force $To | Out-Null
  foreach ($f in 'somov-toolbox.ps1', 'Start somov Toolbox.cmd', 'items.json') {
    $src = Join-Path $From $f
    if ($f -eq 'somov-toolbox.ps1' -or (Test-Path $src)) { Copy-Item $src -Destination $To -Force }
  }
  $installed = Join-Path $To 'somov-toolbox.ps1'
  New-ToolboxShortcut $installed (Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) 'somov Toolbox.lnk')
  $installed
}

# Downloads of the last time (installers, scripts) are not kept
function Clear-ToolboxWork([string]$Path = $WorkDir) {
  if (Test-Path $Path) { Remove-Item $Path -Recurse -Force -ErrorAction SilentlyContinue }
}

# ---------------------------------------------------------------- start

function Start-Toolbox {
  if (-not (Test-IsAdmin)) {
    try { Start-Process powershell.exe -Verb RunAs -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$PSCommandPath`"" } catch { }
    return
  }
  # A downloaded copy installs itself and continues from ProgramData; the installed copy updates itself
  $installed = try { Install-ToolboxCopy } catch { $null }
  if (-not $installed -and (Update-Toolbox)) { $installed = Join-Path $InstallDir 'somov-toolbox.ps1' }
  if ($installed) {
    Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$installed`""
    return
  }
  Clear-ToolboxWork
  $lang = Get-ToolboxLanguage (Get-UICulture).Name
  $r = Get-ToolboxFeed -Url $FeedUrl -CachePath (Join-Path $InstallDir 'items.json')
  if (-not @($r.Feed.items).Count) {
    $local = Join-Path $PSScriptRoot 'items.json'
    if (Test-Path $local) { $r = @{ Feed = (Get-Content $local -Raw -Encoding UTF8 | ConvertFrom-Json); Offline = $true } }
  }
  $os = Get-OsFamily ([int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuild)
  $model = @{ Feed = $r.Feed; Offline = $r.Offline; Os = $os; Selection = (Select-ToolboxItems -Feed $r.Feed -Os $os); OsText = (Get-OsText); Updated = (Test-ToolboxUpdated) }
  $w = New-ToolboxWindow -Model $model -Lang $lang
  [void]$w.ShowDialog()
}

if ($MyInvocation.InvocationName -ne '.') { Start-Toolbox }
