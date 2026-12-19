# somov Toolbox — the Settings items of somov.org in one window.
# Open source: https://somov.org/toolbox/  ·  Windows PowerShell 5.1, WPF.
# Saved as UTF-8 with BOM: PowerShell 5.1 reads files without a BOM as ANSI and would garble Russian text.

$ToolboxVersion = '1.1.1'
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
  $first = 'vcpp-runtimes', 'directx'
  $recommended = foreach ($id in $first) { $items | Where-Object id -eq $id }
  $categories = [ordered]@{}
  foreach ($c in $Feed.categories) {
    $list = @($items | Where-Object { $_.category -eq $c.id -and -not $_.advanced -and $_.id -notin $first })
    if ($list.Count) { $categories[$c.id] = $list }
  }
  @{
    Recommended = @($recommended)   # its own first tab: an item stands in one place only
    Categories  = $categories
    Advanced    = @($items | Where-Object { $_.advanced })
  }
}

function Get-ItemAction($Item) {
  switch ($Item.kind) {
    'reg'      { 'reg' }
    'script'   { 'script' }
    'exe'      { 'exe' }
    'archive'  { if ($Item.run -or $Item.start) { 'archive-run' } else { 'archive-open' } }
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
    Cancel         = 'Отмена'
    Cancelling     = 'Останавливаю…'
    CancelAfter    = 'Остановлюсь, когда закончится текущая установка'
    SummaryCancel  = 'Отменено: {0}.'
    StWaiting      = 'в очереди'
    StStart        = 'начинаю'
    StDownload     = 'скачивается'
    StRetry        = 'связь прервалась, пробую ещё раз'
    StUnpack       = 'распаковывается'
    StInstall      = 'устанавливается. Если открылось окно установщика, ответьте в нём'
    StRun          = 'выполняется'
    Downloading    = 'Скачивается: {0} ({1} из {2})'
    Installing     = 'Устанавливается: {0} ({1} из {2})'
    Working        = 'Выполняется: {0} ({1} из {2})'
    Unpacking      = 'Распаковывается: {0} ({1} из {2})'
    Of             = '{0} из {1} МБ'
    MB             = '{0} МБ'
    Speed          = '{0} МБ/с'
    LeftSec        = 'осталось {0} с'
    LeftMin        = 'осталось {0} мин'
    Recommended    = 'Рекомендуем'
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
    Restart        = 'Чтобы всё заработало, перезагрузите компьютер.'
    RestartNow     = 'Перезагрузить'
    RestartAsk     = 'Перезагрузить сейчас?'
    RestartText    = 'Сохраните открытые документы: Windows закроет все программы.'
    Later          = 'Позже'
    CloseAsk       = 'Прервать работу?'
    CloseText      = 'Ещё не всё выполнено. Загрузка остановится, а оставшиеся пункты не выполнятся. Открытый установщик закройте сами.'
    CloseYes       = 'Прервать и закрыть'
    CloseNo        = 'Продолжить'
    Skip           = 'Не ждать'
    SkipTip        = 'Установщик уже закончил, а Toolbox всё ждёт? Нажмите, чтобы перейти дальше'
    NotWaited      = 'установщик ещё открыт, Toolbox его больше не ждёт'
    Running        = 'Выполняется…'
    FolderOpened   = 'папка открыта, запустите программу из неё'
    ArchiveOpened  = 'распаковать не получилось, папка с архивом открыта'
    WrongFile      = 'файл отличается от проверенного, поэтому не запущен. Попробуйте позже или напишите в Telegram'
    UnpackFailed   = 'архив не распаковался'
    StCheck        = 'проверяется'
    Checking       = 'Проверяется: {0} ({1} из {2})'
    IsOn           = 'Включено'
    IsInstalled    = 'Установлено'
    Undo           = 'Вернуть'
    UndoTip        = 'Вернуть, как было в Windows'
    UndoTitle      = 'Вернуть: {0}'
    OpenLog        = 'Журнал'
    Loading        = 'Загружаю список…'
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
    Cancel         = 'Cancel'
    Cancelling     = 'Stopping…'
    CancelAfter    = 'Will stop when the current installation ends'
    SummaryCancel  = 'Cancelled: {0}.'
    StWaiting      = 'waiting'
    StStart        = 'starting'
    StDownload     = 'downloading'
    StRetry        = 'connection lost, trying again'
    StUnpack       = 'unpacking'
    StInstall      = 'installing. If an installer window is open, answer in it'
    StRun          = 'running'
    Downloading    = 'Downloading: {0} ({1} of {2})'
    Installing     = 'Installing: {0} ({1} of {2})'
    Working        = 'Running: {0} ({1} of {2})'
    Unpacking      = 'Unpacking: {0} ({1} of {2})'
    Of             = '{0} of {1} MB'
    MB             = '{0} MB'
    Speed          = '{0} MB/s'
    LeftSec        = '{0} s left'
    LeftMin        = '{0} min left'
    Recommended    = 'Recommended'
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
    Restart        = 'Restart the computer to finish.'
    RestartNow     = 'Restart'
    RestartAsk     = 'Restart now?'
    RestartText    = 'Save your open documents: Windows will close all programs.'
    Later          = 'Later'
    CloseAsk       = 'Stop the work?'
    CloseText      = 'Not everything is done yet. The download will stop and the remaining items will not run. An open installer has to be closed by you.'
    CloseYes       = 'Stop and close'
    CloseNo        = 'Keep going'
    Skip           = 'Do not wait'
    SkipTip        = 'The installer is done, but the toolbox still waits? Press to go on'
    NotWaited      = 'the installer is still open, the toolbox no longer waits for it'
    Running        = 'Working…'
    FolderOpened   = 'the folder is open, start the program from it'
    ArchiveOpened  = 'could not unpack it, the folder with the archive is open'
    WrongFile      = 'the file differs from the checked one, so it was not started. Try later or write in Telegram'
    UnpackFailed   = 'the archive could not be unpacked'
    StCheck        = 'checking'
    Checking       = 'Checking: {0} ({1} of {2})'
    IsOn           = 'On'
    IsInstalled    = 'Installed'
    Undo           = 'Undo'
    UndoTip        = 'Back to the Windows default'
    UndoTitle      = 'Undo: {0}'
    OpenLog        = 'Log'
    Loading        = 'Loading the list…'
  }
}
function T([string]$Key) { $Strings[$script:Lang][$Key] }

# What changed in $ToolboxVersion: rewrite these lines with every release. Shown once after an update
# and any time by a click on the version number.
$News = @{
  ru = @(
    'Видно, что уже включено и установлено, а твики можно вернуть назад.'
    'Новая вкладка «Рекомендуем»: каждый пункт теперь стоит в одном месте.'
    'Перезагрузка по кнопке, когда всё выполнено, и вопрос, если закрыть окно во время работы.'
    'Каждый файл сверяется с проверенным, прежде чем запуститься.'
    'Новое оформление окна и значок, в том числе на панели задач.'
  )
  en = @(
    'You can see what is already on or installed, and tweaks can be undone.'
    'The new “Recommended” tab: every item now stands in one place.'
    'A restart button when everything is done, and a question if you close the window during the work.'
    'Every file is compared with the checked one before it starts.'
    'A new look of the window and a new icon, on the taskbar too.'
  )
}

# ---------------------------------------------------------------- running items

# Not in %TEMP%: the "Clean temporary files" script empties that folder and deleted itself while running (exit code 1)
$WorkDir = Join-Path $InstallDir 'work'
$ArchiveDir = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Downloads\somov'

# What the running item is doing now. The background job sets $script:Report; without it nothing is reported.
$script:Report = $null
$script:Cancel = $null   # @{ Requested = $true } asks the job to stop
function Write-ToolboxStage([string]$Stage, [long]$Got = 0, [long]$Total = 0) {
  if ($script:Report) { & $script:Report $Stage $Got $Total }
}
function Test-ToolboxCancel { [bool]($script:Cancel -and $script:Cancel.Requested) }

# What was done and what went wrong, for a user who asks for help: toolbox.log next to the script.
# $script:LogPath is set at the start; without it nothing is written.
$script:LogPath = $null
function Write-ToolboxLog([string]$Text) {
  if (-not $script:LogPath) { return }
  try {
    if ((Test-Path $script:LogPath) -and (Get-Item $script:LogPath).Length -gt 256KB) {
      Set-Content $script:LogPath -Value (Get-Content $script:LogPath -Tail 500 -Encoding UTF8) -Encoding UTF8
    }
    Add-Content $script:LogPath -Value "$([DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss'))  $Text" -Encoding UTF8
  } catch { }
}

# Waits for a .NET task in short steps, so Cancel works at once even when the server is silent
function Wait-ToolboxTask($Task, [int]$Seconds) {
  if (Test-ToolboxCancel) { throw (New-Object OperationCanceledException) }   # a fast download never gets into the loop
  $clock = [Diagnostics.Stopwatch]::StartNew()
  while (-not [Threading.Tasks.Task]::WaitAny(@($Task), 200).Equals(0)) {
    if (Test-ToolboxCancel) { throw (New-Object OperationCanceledException) }
    if ($clock.Elapsed.TotalSeconds -gt $Seconds) { throw (New-Object TimeoutException 'The server does not answer') }
  }
  $Task.GetAwaiter().GetResult()
}

# Downloads to "$Dest.part" and renames it when every byte is there. A lost connection is picked up from the
# same byte; the download fails only after $Attempts tries in a row that brought nothing.
function Receive-ToolboxFile([string]$Url, [string]$Dest, [int]$Attempts = 5, [int]$Pause = 2, [int]$Silence = 25) {
  $part = "$Dest.part"
  Remove-Item $part -Force -ErrorAction SilentlyContinue
  $got = [long]0; $total = [long]0; $etag = $null; $empty = 0
  $buffer = New-Object byte[] 262144
  $clock = [Diagnostics.Stopwatch]::StartNew()
  while ($true) {
    $request = $null; $response = $null; $in = $null; $out = $null; $file = $false; $before = $got
    try {
      $request = [Net.HttpWebRequest]::Create($Url)
      $request.UserAgent = "somov-toolbox/$ToolboxVersion"
      if ($got -gt 0) {
        $request.AddRange($got)
        if ($etag) { $request.Headers.Add('If-Range', $etag) }   # the file was replaced meanwhile: all of it again
      }
      $response = Wait-ToolboxTask $request.GetResponseAsync() $Silence
      if ([int]$response.StatusCode -ne 206) { $got = [long]0 }
      $total = $(if ($response.ContentLength -ge 0) { $got + $response.ContentLength } else { [long]-1 })
      $etag = $response.Headers['ETag']; if ($etag -like 'W/*') { $etag = $null }
      $in = $response.GetResponseStream()
      $file = $true
      $out = New-Object IO.FileStream $part, $(if ($got) { [IO.FileMode]::Append } else { [IO.FileMode]::Create }), ([IO.FileAccess]::Write)
      $file = $false
      Write-ToolboxStage 'download' $got $total
      while (($n = Wait-ToolboxTask $in.ReadAsync($buffer, 0, $buffer.Length) $Silence) -gt 0) {
        $file = $true; $out.Write($buffer, 0, $n); $file = $false
        $got += $n
        if ($clock.ElapsedMilliseconds -ge 250) { Write-ToolboxStage 'download' $got $total; $clock.Restart() }
      }
      $file = $true; $out.Dispose(); $out = $null
      if ($total -lt 0 -or $got -eq $total) {
        Write-ToolboxStage 'download' $got $got
        Move-Item $part $Dest -Force -ErrorAction Stop
        return
      }
      $file = $false
      throw (New-Object IO.IOException 'The connection was closed too early')
    } catch {
      $e = $_.Exception
      $web = $e; while ($web -and $web -isnot [Net.WebException]) { $web = $web.InnerException }
      $stop = $e; while ($stop -and $stop -isnot [OperationCanceledException]) { $stop = $stop.InnerException }
      if ($stop -and (Test-ToolboxCancel)) { throw $stop }
      if ($file) { throw }                                    # disk full, or the antivirus took the file: no use in trying again
      if ($web -and $web.Response) { throw $web }             # 404 and the like
      if ($got -gt $before) { $empty = 0 }
      $empty++
      if ($empty -ge $Attempts) { throw (New-Object Net.WebException $e.Message) }
      Write-ToolboxStage 'retry' $got $total
      for ($i = 0; $i -lt $Pause * 5; $i++) {
        if (Test-ToolboxCancel) { throw (New-Object OperationCanceledException) }
        Start-Sleep -Milliseconds 200
      }
    } finally {
      if ($out) { $out.Dispose() }
      if ($request -and $got -ne $total) { $request.Abort() }   # otherwise closing would wait for the rest of the file
      if ($in) { $in.Dispose() }
      if ($response) { $response.Dispose() }
    }
  }
}

# $Sha256 comes with the list from somov.org: a file that differs is deleted and never started
function Save-ToolboxFile([string]$Url, [string]$Dest, [string]$Sha256) {
  $uriHost = ([uri]$Url).Host
  if ($uriHost -notin 'dl3.somov.org', 'somov.org') { throw "Refused: $uriHost is not a somov.org server" }
  New-Item -ItemType Directory -Force (Split-Path -Parent $Dest) | Out-Null
  Receive-ToolboxFile $Url $Dest | Out-Null
  if ($Sha256) {
    Write-ToolboxStage 'check'
    if (-not (Test-FileHash $Dest $Sha256)) {
      Remove-Item $Dest -Force -ErrorAction SilentlyContinue
      throw (T 'WrongFile')
    }
  }
  $Dest
}

# Unpacks with progress and Cancel. Windows' own tar reads .rar
function Expand-ToolboxArchive([string]$Path, [string]$Folder) {
  New-Item -ItemType Directory -Force $Folder | Out-Null
  if ($Path -notlike '*.zip') {
    Write-ToolboxStage 'unpack'
    $p = Start-Process "$env:SystemRoot\System32\tar.exe" -ArgumentList "-xf `"$Path`" -C `"$Folder`"" -WindowStyle Hidden -PassThru
    while (-not $p.WaitForExit(200)) { if (Test-ToolboxCancel) { $p.Kill(); throw (New-Object OperationCanceledException) } }
    if ($p.ExitCode) { throw (T 'UnpackFailed') }
    return
  }
  Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
  $root = [IO.Path]::GetFullPath($Folder).TrimEnd('\') + '\'
  $zip = [IO.Compression.ZipFile]::OpenRead($Path)
  try {
    $total = [long]0; foreach ($e in $zip.Entries) { $total += $e.Length }
    $got = [long]0; $buffer = New-Object byte[] 1048576; $clock = [Diagnostics.Stopwatch]::StartNew()
    Write-ToolboxStage 'unpack' 0 $total
    foreach ($e in $zip.Entries) {
      $name = $e.FullName.Replace('/', '\')
      if (-not $name.Trim('\')) { continue }
      $target = [IO.Path]::GetFullPath($root + $name)
      if (-not $target.StartsWith($root, 'OrdinalIgnoreCase')) { throw (T 'UnpackFailed') }   # ..\ in a name: not into other folders
      if ($name.EndsWith('\')) { [void][IO.Directory]::CreateDirectory($target); continue }
      [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
      $in = $e.Open(); $out = [IO.File]::Create($target)
      try {
        while (($n = $in.Read($buffer, 0, $buffer.Length)) -gt 0) {
          if (Test-ToolboxCancel) { throw (New-Object OperationCanceledException) }
          $out.Write($buffer, 0, $n); $got += $n
          if ($clock.ElapsedMilliseconds -ge 250) { Write-ToolboxStage 'unpack' $got $total; $clock.Restart() }
        }
      } finally { $out.Dispose(); $in.Dispose() }
    }
  } finally { $zip.Dispose() }
}

# Waits for an installer. Many installers start a copy of themselves from a temporary folder and leave, so those are
# waited for too; the program an installer opens at the end ("Run qBittorrent") is not.
# $false: the user pressed "Do not wait".
function Wait-ToolboxProcess($Process, [string[]]$Own = @($WorkDir, $env:TEMP, "$env:SystemRoot\Temp", "$env:SystemRoot\SystemTemp")) {
  if ($Process -isnot [Diagnostics.Process]) { return $true }
  $folders = @($Own | Where-Object { $_ } | ForEach-Object { [IO.Path]::GetFullPath($_).TrimEnd('\') + '\' })
  $family = @{ [int]$Process.Id = $true }
  $from = [DateTime]::Now.AddMinutes(-1)   # an older process with the same parent number is a stranger
  for ($i = 0; ; $i++) {
    $ended = $Process.WaitForExit(250)
    if ($script:Cancel -and $script:Cancel.Skip) { return $false }
    if (-not $ended -and $i % 4) { continue }
    $alive = $false
    $all = @(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, ExecutablePath, CreationDate -ErrorAction SilentlyContinue)
    do {
      $more = $false
      foreach ($x in $all) {
        if (-not $family[[int]$x.ProcessId] -and $family[[int]$x.ParentProcessId] -and $x.CreationDate -gt $from) { $family[[int]$x.ProcessId] = $true; $more = $true }
      }
    } while ($more)
    if (-not $ended) { continue }
    foreach ($x in $all) {
      if ([int]$x.ProcessId -eq $Process.Id -or -not $family[[int]$x.ProcessId] -or -not $x.ExecutablePath) { continue }
      $path = [IO.Path]::GetFullPath($x.ExecutablePath)
      if ($folders | Where-Object { $path.StartsWith($_, 'OrdinalIgnoreCase') }) { $alive = $true }
    }
    if (-not $alive) { return $true }
    Start-Sleep -Milliseconds 500
  }
}

# ---------------------------------------------------------------- already on?

# One condition from the list: a registry value, a key that is (not) there, or a file (any of several places)
function Test-ToolboxCheck($Check) {
  if ($Check.file) {
    return [bool]@($Check.file | Where-Object { Test-Path -LiteralPath ([Environment]::ExpandEnvironmentVariables($_)) }).Count
  }
  $path = "Registry::$(Get-ToolboxRegistryPath $Check.key)"
  $key = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
  if ($null -ne $Check.exists) { return ([bool]$key -eq [bool]$Check.exists) }
  if (-not $key) { return $false }
  $value = $key.GetValue($Check.name, $null)
  $null -ne $value -and "$value" -eq "$($Check.value)"
}

function Get-ToolboxRegistryPath([string]$Key) {
  $root, $rest = $Key -split '\\', 2
  "$(@{ HKCU = 'HKEY_CURRENT_USER'; HKLM = 'HKEY_LOCAL_MACHINE'; HKU = 'HKEY_USERS' }[$root])\$rest"
}

function Test-ToolboxOn($File) {
  $checks = @($File.check | Where-Object { $_ })
  if (-not $checks.Count) { return $false }
  foreach ($c in $checks) { if (-not (Test-ToolboxCheck $c)) { return $false } }
  $true
}

# ---------------------------------------------------------------- the items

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
  Start-Process cmd.exe -ArgumentList "/c `"`"$Path`"$end`"" -WorkingDirectory $WorkingDirectory -PassThru
}

# Waits and turns the exit code into words. $File: if its check says "on" now and not before, the work is done whatever
# the exit code is (scripts often end with the code of their last, unimportant command)
function Complete-ToolboxProcess($Process, $File, [bool]$WasOn, [int[]]$OkCodes = @(0)) {
  if (-not (Wait-ToolboxProcess $Process)) { return @{ Ok = $true; Open = $true; Message = T 'NotWaited' } }
  $r = Get-ExitResult $Process $OkCodes
  if (-not $r.Ok -and -not $WasOn -and (Test-ToolboxOn $File)) { return @{ Ok = $true; Message = T 'Done' } }
  $r
}

# 3010 and 1641 mean "done, restart needed"
function Get-ExitResult($Process, [int[]]$OkCodes = @(0)) {
  $code = [int]$Process.ExitCode
  if ($code -eq -1073741510) { return @{ Ok = $false; Message = T 'WindowClosed' } }   # 0xC000013A: closed with the cross
  # Installers made with Microsoft's IExpress (DirectX) answer 0xAA000000 + flags: done; bit 1 = restart needed
  if ($OkCodes -contains 3010 -and ('{0:X8}' -f $code) -match '^AA00000[0-7]$') { return @{ Ok = $true; Message = T 'Done'; Restart = [bool]($code -band 1) } }
  if ($code -in $OkCodes) { @{ Ok = $true; Message = T 'Done'; Restart = ($code -in 3010, 1641) } } else { @{ Ok = $false; Message = "$(T 'Failed'): exit code $code" } }
}

function Get-SystemDriveCommand {
  $letter = $env:SystemDrive.TrimEnd(':')
  $media = try { (Get-Partition -DriveLetter $letter | Get-Disk | Get-PhysicalDisk -ErrorAction Stop).MediaType } catch { 'SSD' }
  if ("$media" -eq 'HDD') { "Optimize-Volume -DriveLetter $letter -Defrag -Verbose" } else { "Optimize-Volume -DriveLetter $letter -ReTrim -Verbose" }
}

# Runs one item. $File is one entry of $Item.files (or of $Item.commands for command items).
function Invoke-ToolboxItem($Item, $File, [scriptblock]$Log) {
  try {
    $wasOn = Test-ToolboxOn $File
    switch (Get-ItemAction $Item) {
      'reg' {
        $dest = Save-ToolboxFile $File.url (Join-Path $WorkDir $File.name) $File.sha256
        Write-ToolboxStage 'run'
        $p = Start-Process reg.exe -ArgumentList "import `"$dest`"" -Wait -PassThru -WindowStyle Hidden
        return (Get-ExitResult $p)
      }
      'script' {
        $dest = Save-ToolboxFile $File.url (Join-Path $WorkDir $File.name) $File.sha256
        Write-ToolboxStage 'run'
        return (Complete-ToolboxProcess (Start-ToolboxCmd $dest $WorkDir -NoPause) $File $wasOn)
      }
      'exe' {
        $dest = Save-ToolboxFile $File.url (Join-Path $WorkDir $File.name) $File.sha256
        Write-ToolboxStage 'install'
        return (Complete-ToolboxProcess (Start-Process $dest -PassThru) $File $wasOn 0, 3010, 1641)
      }
      'archive-run' {
        # In the work folder: only administrators can write there, and nothing is left behind
        $folder = Join-Path $WorkDir $Item.id
        $dest = Save-ToolboxFile $File.url (Join-Path $WorkDir $File.name) $File.sha256
        try { Expand-ToolboxArchive $dest $folder }
        catch {
          if ($dest -like '*.zip' -or (Test-ToolboxCancel)) { throw }
          $folder = Join-Path $ArchiveDir $Item.id   # an old tar.exe cannot read .rar: the user unpacks it
          New-Item -ItemType Directory -Force $folder | Out-Null
          Move-Item $dest $folder -Force
          Start-Process explorer.exe "`"$folder`""
          return @{ Ok = $false; Message = T 'ArchiveOpened' }
        }
        Remove-Item $dest -Force -ErrorAction SilentlyContinue
        Write-ToolboxStage 'install'
        $start = $(if ($Item.run) { $Item.run } else { $Item.start })
        $r = Complete-ToolboxProcess (Start-ToolboxCmd (Join-Path $folder $start) $folder) $File $wasOn 0, 3010, 1641
        if (-not $r.Open) { Remove-Item $folder -Recurse -Force -ErrorAction SilentlyContinue }
        return $r
      }
      'archive-open' {
        $folder = Join-Path $ArchiveDir $Item.id
        $dest = Save-ToolboxFile $File.url (Join-Path $WorkDir $File.name) $File.sha256
        Expand-ToolboxArchive $dest $folder
        Remove-Item $dest -Force -ErrorAction SilentlyContinue
        Start-Process explorer.exe "`"$folder`""
        return @{ Ok = $true; Message = T 'FolderOpened' }
      }
      'commands' {
        Write-ToolboxStage 'run'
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
    if ($_.Exception -is [OperationCanceledException]) { return @{ Ok = $false; Cancelled = $true; Message = T 'Cancelled' } }
    if ($Item.id -eq 'defender-remover') {
      Start-Process 'windowsdefender://threatsettings'
      return @{ Ok = $false; Message = T 'DefenderHint' }
    }
    $text = "$_"
    Write-ToolboxLog "$($Item.id): $($_.Exception.GetType().Name): $_ ($($_.InvocationInfo.ScriptLineNumber))"
    if ($_.Exception -is [System.Net.WebException] -and -not $_.Exception.Response) { $text = T 'NoInternet' }
    return @{ Ok = $false; Message = "$(T 'Failed'): $text" }
  }
}

# Runs the ticked items one after another; one failure never stops the rest.
function Invoke-ToolboxBatch($Selections, [scriptblock]$Log) {
  $done = 0; $failed = @(); $cancelled = 0
  foreach ($s in $Selections) {
    if (Test-ToolboxCancel) { $r = @{ Ok = $false; Cancelled = $true; Message = T 'Cancelled' } }
    else {
      if ($script:Cancel) { $script:Cancel.Skip = $false }
      Write-ToolboxStage 'start'
      try { $r = Invoke-ToolboxItem -Item $s.Item -File $s.File -Log $Log }
      catch { $r = @{ Ok = $false; Message = "$_" } }
    }
    if ($r.Ok) { $done++ } elseif ($r.Cancelled) { $cancelled++ } else { $failed += $s.Item.id }
    $code = $(if ($r.Ok) { 'ok' } elseif ($r.Cancelled) { 'cancelled' } else { 'FAILED' })
    Write-ToolboxLog "$($s.Item.id) $($s.File.name): $code. $($r.Message)"
    & $Log $s.Item $r
  }
  @{ Done = $done; Failed = $failed; Cancelled = $cancelled }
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
  <!-- The title bar is drawn here, dark like the rest; moving, snapping and resizing stay with Windows -->
  <WindowChrome.WindowChrome>
    <WindowChrome CaptionHeight="36" ResizeBorderThickness="6" GlassFrameThickness="0,0,0,1" CornerRadius="0" UseAeroCaptionButtons="False"/>
  </WindowChrome.WindowChrome>
  <Window.Resources>
    <!-- Where the keyboard is (Tab): a light blue frame -->
    <Style x:Key="Focus"><Setter Property="Control.Template"><Setter.Value><ControlTemplate><Rectangle Margin="-3" Stroke="#8fb4ff" StrokeThickness="1.5" RadiusX="9" RadiusY="9"/></ControlTemplate></Setter.Value></Setter></Style>
    <SolidColorBrush x:Key="Muted" Color="#a9b0bc"/>
    <SolidColorBrush x:Key="Line" Color="#262a33"/>
    <Style x:Key="Quiet" TargetType="Button">
      <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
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
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Foreground" Value="#6b7280"/></Trigger>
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
    <Style x:Key="Caption" TargetType="Button">
      <Setter Property="Width" Value="46"/>
      <Setter Property="Height" Value="32"/>
      <Setter Property="Foreground" Value="#c9d0db"/>
      <Setter Property="FontFamily" Value="Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="10"/>
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="WindowChrome.IsHitTestVisibleInChrome" Value="True"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="Transparent"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}}"/><Setter Property="Foreground" Value="White"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ListBoxItem">
      <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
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
      <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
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
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="box" Property="Opacity" Value="0.45"/></Trigger>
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
  <Grid x:Name="Root" Background="#0f1115">
  <Grid x:Name="MainArea" Margin="28,38,28,20">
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
      <Border x:Name="RestartBanner" Background="#121c30" BorderBrush="#24417a" BorderThickness="1" CornerRadius="10" Padding="16,10" Margin="0,0,0,16" Visibility="Collapsed">
        <Grid>
          <TextBlock x:Name="RestartText" Foreground="#c9d3e4" TextWrapping="Wrap" VerticalAlignment="Center" Margin="0,0,160,0"/>
          <Button x:Name="RestartButton" Style="{StaticResource Quiet}" HorizontalAlignment="Right"/>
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
        <TextBlock x:Name="ProgressText" Foreground="{StaticResource Muted}" TextWrapping="Wrap" TextTrimming="CharacterEllipsis" MaxHeight="58"/>
        <ProgressBar x:Name="DownloadBar" Height="6" Margin="0,8,0,0" Maximum="1" Visibility="Collapsed">
          <ProgressBar.Template>
            <ControlTemplate TargetType="ProgressBar">
              <Grid>
                <Border x:Name="PART_Track" Background="#20242d" CornerRadius="3"/>
                <Border x:Name="PART_Indicator" Background="#2563eb" CornerRadius="3" HorizontalAlignment="Left"/>
              </Grid>
            </ControlTemplate>
          </ProgressBar.Template>
        </ProgressBar>
        <TextBlock x:Name="DownloadText" Foreground="#f0f2f5" FontSize="12.5" Margin="0,6,0,0" Visibility="Collapsed"/>
        <TextBox x:Name="LogBox" Background="Transparent" BorderThickness="0" Foreground="{StaticResource Muted}" FontSize="12" IsReadOnly="True" TextWrapping="Wrap" MaxHeight="84" VerticalScrollBarVisibility="Auto" Margin="0,4,0,0"/>
      </StackPanel>
      <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Bottom">
        <Button x:Name="ClearButton" Style="{StaticResource Quiet}" Margin="0,0,10,0" Padding="16,10" Visibility="Hidden"/>
        <Button x:Name="LogButton" Style="{StaticResource Quiet}" Margin="0,0,10,0" Padding="16,10" Visibility="Collapsed"/>
        <Button x:Name="SkipButton" Style="{StaticResource Quiet}" Margin="0,0,10,0" Padding="16,10" Visibility="Collapsed"/>
        <Button x:Name="CancelButton" Style="{StaticResource Quiet}" Margin="0,0,10,0" Padding="16,10" Visibility="Collapsed"/>
        <Button x:Name="ApplyButton" Style="{StaticResource Accent}"/>
      </StackPanel>
    </Grid>
  </Grid>
  <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Top">
    <Button x:Name="MinButton" Style="{StaticResource Caption}" Content="&#xE921;" Tag="#20242d"/>
    <Button x:Name="MaxButton" Style="{StaticResource Caption}" Content="&#xE922;" Tag="#20242d"/>
    <Button x:Name="CloseButton" Style="{StaticResource Caption}" Content="&#xE8BB;" Tag="#c42b1c"/>
  </StackPanel>
  <Grid x:Name="Dialog" Background="#c0090b0f" Visibility="Collapsed" KeyboardNavigation.TabNavigation="Cycle">
    <Border Background="#171a21" BorderBrush="#2b303a" BorderThickness="1" CornerRadius="14" Padding="26,22" Width="460" HorizontalAlignment="Center" VerticalAlignment="Center">
      <StackPanel>
        <TextBlock x:Name="DialogTitle" FontSize="18" FontWeight="SemiBold" TextWrapping="Wrap"/>
        <TextBlock x:Name="DialogText" Foreground="{StaticResource Muted}" TextWrapping="Wrap" Margin="0,10,0,22" LineHeight="21"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
          <Button x:Name="DialogNo" Style="{StaticResource Quiet}" Padding="16,10" Margin="0,0,10,0"/>
          <Button x:Name="DialogYes" Style="{StaticResource Accent}"/>
        </StackPanel>
      </StackPanel>
    </Border>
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

# "On" / "Installed" and "Undo" at the right of a tick box. Update-ToolboxStates shows and hides them
function Add-ToolboxState($Row, $Item, $File, [string]$Title) {
  if (-not $File.check) { return }
  $program = (Get-ItemAction $Item) -in 'exe', 'archive-run'
  $badge = New-Object System.Windows.Controls.Border
  $badge.CornerRadius = '6'; $badge.Padding = '8,1,8,2'; $badge.Margin = '12,0,0,0'; $badge.VerticalAlignment = 'Center'
  $badge.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#12291f')
  $badge.Child = New-TextBlock (T $(if ($program) { 'IsInstalled' } else { 'IsOn' })) '#6ee7a8' 12
  [void]$Row.Children.Add($badge)
  $undo = $null
  if ($Item.undo) {
    $undo = New-Object System.Windows.Controls.Button
    $undo.Style = $script:Window.FindResource('Quiet'); $undo.Content = T 'Undo'; $undo.ToolTip = T 'UndoTip'
    $undo.FontSize = 12; $undo.Padding = '9,1,9,2'; $undo.Margin = '8,0,0,0'; $undo.VerticalAlignment = 'Center'
    $undo.Tag = @{ Item = [pscustomobject]@{ id = "undo-$($Item.id)"; kind = 'reg'; restart = $Item.restart }; File = $Item.undo; Title = (T 'UndoTitle') -f $Title }
    $undo.Add_Click({ param($s) if (-not $script:Applying) { Start-ToolboxApply $s.Tag } })
    [void]$Row.Children.Add($undo)
  }
  [void]$script:States.Add(@{ File = $File; Badge = $badge; Undo = $undo })
}

# One item: tick box(es) or an "Open on the site" button, the description and the warning
function New-ItemBlock($Item, [string]$Lang, [string]$Tab) {
  $panel = New-Object System.Windows.Controls.StackPanel
  $panel.Margin = '0,0,0,20'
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
  if (@($choices).Count -gt 1) { $panel.Children.Add((New-TextBlock $title '#f0f2f5' 14 'SemiBold')) | Out-Null }
  if ($choices) {
    foreach ($c in @($choices)) {
      $cb = New-Object System.Windows.Controls.CheckBox
      $label = New-TextBlock $c.Label '#f0f2f5' 14 $(if (@($choices).Count -gt 1) { 'Normal' } else { 'SemiBold' })
      if ($c.File.size -ge 1MB) {
        $size = New-Object System.Windows.Documents.Run ("   " + ((T 'MB') -f [Math]::Round($c.File.size / 1MB)))
        $size.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#7d8696'); $size.FontSize = 12.5; $size.FontWeight = 'Normal'
        $label.Inlines.Add($size)
      }
      $cb.Content = $label
      $cb.Tag = @{ Item = $Item; File = $c.File; Title = $c.Label }
      $cb.Add_Checked({ Update-ToolboxSelection }); $cb.Add_Unchecked({ Update-ToolboxSelection })
      [void]$script:Checks.Add($cb); [void]$script:PanelChecks[$Tab].Add($cb)
      # A wrap panel: in a narrow window a long title pushes the badge to the next line
      $row = New-Object System.Windows.Controls.WrapPanel
      $row.Margin = '0,4,0,0'
      [void]$row.Children.Add($cb)
      Add-ToolboxState $row $Item $c.File $c.Label
      $panel.Children.Add($row) | Out-Null
    }
  } else {
    $t = New-TextBlock $title '#f0f2f5' 14 'SemiBold'; $t.Margin = '28,4,0,0'
    $panel.Children.Add($t) | Out-Null
  }
  if ($Item.desc.$Lang) {
    $desc = New-TextBlock $Item.desc.$Lang
    $desc.Margin = '28,4,0,0'
    $panel.Children.Add($desc) | Out-Null
  }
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

# Looks at the computer again: at the start, after every run and when the user comes back to the window
function Update-ToolboxStates {
  foreach ($s in $script:States) {
    $on = Test-ToolboxOn $s.File
    $s.Badge.Visibility = $(if ($on) { 'Visible' } else { 'Collapsed' })
    if ($s.Undo) { $s.Undo.Visibility = $s.Badge.Visibility }
  }
}

function Get-ToolboxChecks($Window) { $script:Checks }

function Get-TickedChecks { foreach ($c in $script:Checks) { if ($c.IsChecked) { $c } } }

function Get-CheckTitle($Check) { $Check.Tag.Title }

# Shows what is ticked: a number on every tab and on the Apply button, the names next to it
function Update-ToolboxSelection {
  $w = $script:Window
  $ticked = @(Get-TickedChecks)
  foreach ($id in @($script:TabCounts.Keys)) {
    $n = @($script:PanelChecks[$id] | Where-Object { $_.IsChecked }).Count
    $script:TabCounts[$id].Text = $(if ($n) { "$n" } else { '' })
  }
  $w.FindName('ApplyButton').Content = $(if ($script:Applying) { T 'Running' } elseif ($ticked.Count) { "$(T 'Apply') ($($ticked.Count))" } else { T 'Apply' })
  $w.FindName('ClearButton').Visibility = $(if ($script:Applying) { 'Collapsed' } elseif ($ticked.Count) { 'Visible' } else { 'Hidden' })
  if (-not $script:Applying) {
    $w.FindName('ProgressText').Text = $(if ($ticked.Count) { (T 'Selected') -f ((@($ticked) | ForEach-Object { Get-CheckTitle $_ }) -join ', ') } else { '' })
  }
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

# A question over the window. $Action runs when the answer is yes
function Show-ToolboxDialog([string]$Title, [string]$Text, [string]$Yes, [string]$No, [scriptblock]$Action) {
  $w = $script:Window
  $script:DialogAction = $Action
  $w.FindName('DialogTitle').Text = $Title; $w.FindName('DialogText').Text = $Text
  $w.FindName('DialogYes').Content = $Yes; $w.FindName('DialogNo').Content = $No
  $w.FindName('Dialog').Visibility = 'Visible'
  [void]$w.FindName('DialogNo').Focus()
}

function Hide-ToolboxDialog { $script:Window.FindName('Dialog').Visibility = 'Collapsed' }

# Not larger than the screen: 1920x1080 at 150 % leaves about 1280x670
function Set-ToolboxSize($Window, [double]$Width, [double]$Height) {
  $Window.MinWidth = [Math]::Min($Window.MinWidth, $Width); $Window.MinHeight = [Math]::Min($Window.MinHeight, $Height)
  $Window.Width = [Math]::Min($Window.Width, $Width); $Window.Height = [Math]::Min($Window.Height, $Height)
}

# Closing during the work asks first. "Stop and close" lets the job end by itself and closes after that
function Confirm-ToolboxClose($Arguments) {
  if (-not $script:Applying) { return }
  $Arguments.Cancel = $true
  if ($script:Closing) { return }
  Show-ToolboxDialog (T 'CloseAsk') (T 'CloseText') (T 'CloseYes') (T 'CloseNo') {
    if (-not $script:Applying) { $script:Window.Close(); return }
    $script:Closing = $true
    Stop-ToolboxApply
    $script:CancelState.Skip = $true
  }
}

# The tabs and items of $Model. Called again when the internet comes back; what was ticked stays ticked
function Show-ToolboxItems($Model) {
  $w = $script:Window
  $lang = $script:Lang
  $key = { param($c) "$($c.Tag.Item.id)|$($c.Tag.Title)" }
  $before = @(foreach ($c in @(Get-TickedChecks)) { & $key $c })
  $script:Checks = New-Object System.Collections.ArrayList
  $script:States = New-Object System.Collections.ArrayList
  $script:PanelChecks = @{}
  $script:TabCounts = @{}
  $script:Panels = [ordered]@{}   # one panel per tab, built once so ticks survive switching
  $sel = $Model.Selection
  $tabs = [ordered]@{}
  if (@($sel.Recommended).Count) { $tabs['recommended'] = $sel.Recommended }
  foreach ($id in $sel.Categories.Keys) { $tabs[$id] = $sel.Categories[$id] }
  if (@($sel.Advanced).Count) { $tabs['advanced'] = $sel.Advanced }
  $list = $w.FindName('CategoryList')
  $list.Items.Clear()
  foreach ($id in $tabs.Keys) {
    $p = New-Object System.Windows.Controls.StackPanel
    $script:PanelChecks[$id] = New-Object System.Collections.ArrayList
    if ($id -eq 'advanced') {
      $note = New-TextBlock (T 'AdvancedNote') '#f5d38a' 13; $note.Margin = '0,0,0,18'
      $p.Children.Add($note) | Out-Null
    }
    foreach ($i in $tabs[$id]) { $p.Children.Add((New-ItemBlock $i $lang $id)) | Out-Null }
    $script:Panels[$id] = $p

    $li = New-Object System.Windows.Controls.ListBoxItem
    $li.Tag = $id
    $name = New-Object System.Windows.Controls.TextBlock
    $name.Text = $(switch ($id) { 'recommended' { T 'Recommended' } 'advanced' { T 'Advanced' } default { ($Model.Feed.categories | Where-Object id -eq $id).title.$lang } })
    $number = New-TextBlock '' '#8fb4ff' 13 'SemiBold'
    [System.Windows.Controls.DockPanel]::SetDock($number, 'Right')
    $row = New-Object System.Windows.Controls.DockPanel
    [void]$row.Children.Add($number); [void]$row.Children.Add($name)
    $script:TabCounts[$id] = $number
    $li.Content = $row
    [void]$list.Items.Add($li)
  }
  foreach ($c in $script:Checks) { if ((& $key $c) -in $before) { $c.IsChecked = $true } }
  if ($list.Items.Count) { $list.SelectedIndex = 0 }
  Show-ToolboxTab
  Update-ToolboxStates
  Update-ToolboxSelection
}

function Show-ToolboxTab {
  $item = $script:Window.FindName('CategoryList').SelectedItem
  if (-not $item) { return }
  $box = $script:Window.FindName('ItemsHost')
  $box.Children.Clear()
  [void]$box.Children.Add($script:Panels[$item.Tag])
  $script:Window.FindName('ItemsScroll').ScrollToTop()
}

function New-ToolboxWindow($Model, [string]$Lang) {
  Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
  $script:Lang = $Lang
  $w = [Windows.Markup.XamlReader]::Parse($Xaml)
  $script:Window = $w
  $script:Checks = @()
  $script:Os = $Model.Os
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

  $script:Applying = $false
  $script:Closing = $false
  $w.FindName('CategoryList').Add_SelectionChanged({ Show-ToolboxTab })
  Show-ToolboxItems $Model

  Set-ToolboxOnline $w $Model.Offline
  $w.FindName('RetryButton').Add_Click({
    $script:Window.FindName('RetryButton').IsEnabled = $false
    $script:Window.FindName('OfflineText').Text = T 'Loading'
    $r = Get-ToolboxStartData
    $script:Window.FindName('RetryButton').IsEnabled = $true
    $script:Window.FindName('OfflineText').Text = T 'Offline'
    if ($r.Offline -or $script:Applying) { return }
    Show-ToolboxItems @{ Feed = $r.Feed; Selection = (Select-ToolboxItems -Feed $r.Feed -Os $script:Os) }
    Set-ToolboxOnline $script:Window $false
  })
  $w.FindName('ApplyButton').Add_Click({ Start-ToolboxApply })
  $w.FindName('CancelButton').Content = T 'Cancel'
  $w.FindName('CancelButton').Add_Click({ Stop-ToolboxApply })
  $w.FindName('ClearButton').Content = T 'ClearAll'
  $w.FindName('ClearButton').Add_Click({ foreach ($c in @(Get-TickedChecks)) { $c.IsChecked = $false } })
  $w.FindName('SkipButton').Content = T 'Skip'; $w.FindName('SkipButton').ToolTip = T 'SkipTip'
  $w.FindName('SkipButton').Add_Click({ $script:CancelState.Skip = $true })
  $w.FindName('LogButton').Content = T 'OpenLog'
  $w.FindName('LogButton').Add_Click({ if ($script:LogPath -and (Test-Path $script:LogPath)) { Start-Process notepad.exe "`"$script:LogPath`"" } })
  $w.FindName('RestartText').Text = T 'Restart'
  $w.FindName('RestartButton').Content = T 'RestartNow'
  $w.FindName('RestartButton').Add_Click({
    if ($script:Applying) { return }
    Show-ToolboxDialog (T 'RestartAsk') (T 'RestartText') (T 'RestartNow') (T 'Later') { Restart-ToolboxPc }
  })
  $w.FindName('DialogNo').Add_Click({ Hide-ToolboxDialog })
  $w.FindName('DialogYes').Add_Click({ Hide-ToolboxDialog; & $script:DialogAction })
  $w.Add_PreviewKeyDown({ param($s, $e) if ($e.Key -eq 'Escape' -and $script:Window.FindName('Dialog').Visibility -eq 'Visible') { Hide-ToolboxDialog; $e.Handled = $true } })

  $w.FindName('MinButton').Add_Click({ $script:Window.WindowState = 'Minimized' })
  $w.FindName('MaxButton').Add_Click({ $script:Window.WindowState = $(if ($script:Window.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' }) })
  $w.FindName('CloseButton').Add_Click({ $script:Window.Close() })
  $w.Add_StateChanged({
    $max = $script:Window.WindowState -eq 'Maximized'
    $script:Window.FindName('Root').Margin = $(if ($max) { '8' } else { '0' })   # Windows hangs the frame of a maximized window over the edge
    $script:Window.FindName('MaxButton').Content = [string][char]$(if ($max) { 0xE923 } else { 0xE922 })
  })
  $w.Add_Closing({ param($s, $e) Confirm-ToolboxClose $e })
  $w.Add_Activated({ if (-not $script:Applying) { Update-ToolboxStates } })
  Set-ToolboxSize $w ([System.Windows.SystemParameters]::WorkArea.Width) ([System.Windows.SystemParameters]::WorkArea.Height)
  $icon = Join-Path $PSScriptRoot 'somov.ico'
  if (Test-Path $icon) { try { $w.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create([uri]$icon, 'None', 'OnLoad') } catch { } }
  $w
}

# The body of the background job. Self-contained (it runs as text in a new runspace): it loads the script,
# runs the batch, reports every line to $Queue and ALWAYS ends with the ::done:: marker, even after an error.
function Invoke-ToolboxApplyJob($ScriptPath, $Selections, $Queue, $Lang, $Cancel) {
  $done = 0; $failed = 0; $cancelled = 0
  $asked = @{ Lang = $Lang; Cancel = $Cancel }   # in a runspace these names ARE the script's own variables: loading it resets them
  try {
    . $ScriptPath
    $script:Lang = $asked.Lang
    $script:Cancel = $asked.Cancel
    if ($Cancel) { $script:LogPath = $Cancel.Log }
    $step = @{ Index = 0 }   # the batch takes the items in the order they were ticked
    $script:Report = { param($Stage, $Got, $Total) $Queue.Enqueue("::stage::$($step.Index)::$Stage::$Got::$Total") }
    $log = { param($Item, $r)
      $state = if ($r.Ok) { 'ok' } elseif ($r.Cancelled) { 'cancelled' } else { 'failed' }
      $Queue.Enqueue("::item::$($step.Index)::$state::$($r.Message)")
      if ($r.Ok -and ($Item.restart -or $r.Restart)) { $Queue.Enqueue('::restart::') }
      $step.Index++
    }
    $res = Invoke-ToolboxBatch -Selections $Selections -Log $log
    $done = $res.Done; $failed = @($res.Failed).Count; $cancelled = $res.Cancelled
  } catch {
    $Queue.Enqueue("✗ $_")
    $failed = [Math]::Max(1, @($Selections).Count - $done)
  } finally {
    $Queue.Enqueue("::done::$done::$failed::$cancelled")
  }
}

# "312 из 555 МБ · 56% · 8,0 МБ/с · осталось 30 с"; $Speed is in bytes per second, 0 = not known yet
function Format-ToolboxDownload([long]$Got, [long]$Total, [double]$Speed) {
  $culture = [Globalization.CultureInfo]::GetCultureInfo($(if ($script:Lang -eq 'ru') { 'ru-RU' } else { 'en-US' }))
  $mb = { param($v) $m = $v / 1MB; $m.ToString($(if ($m -lt 10) { '0.0' } else { '0' }), $culture) }
  $parts = @()
  if ($Total -gt 0) {
    $parts += (T 'Of') -f (& $mb $Got), (& $mb $Total)
    $parts += "$([Math]::Floor(100 * $Got / $Total))%"
  } else { $parts += (T 'MB') -f (& $mb $Got) }
  if ($Speed -gt 0 -and $Got -ne $Total) {
    $parts += (T 'Speed') -f ($Speed / 1MB).ToString('0.0', $culture)
    if ($Total -gt 0) {
      $left = [Math]::Ceiling(($Total - $Got) / $Speed)
      $parts += $(if ($left -lt 60) { (T 'LeftSec') -f $left } else { (T 'LeftMin') -f [Math]::Ceiling($left / 60) })
    }
  }
  $parts -join ' · '
}

# The list under the progress: one line for every item of this run
function Show-ToolboxRows([int]$Active = -1) {
  $box = $script:Window.FindName('LogBox')
  $box.Text = (@($script:Rows | ForEach-Object { "$($_.Mark) $($_.Title) — $($_.Text)" }) + @($script:ExtraLines)) -join "`r`n"
  if ($Active -ge 0 -and $Active -lt $box.LineCount) { $box.ScrollToLine($Active) }
}

function Show-ToolboxDownload([bool]$Visible) {
  $v = $(if ($Visible) { 'Visible' } else { 'Collapsed' })
  $script:Window.FindName('DownloadBar').Visibility = $v
  $script:Window.FindName('DownloadText').Visibility = $v
}

# One line from the background job changes the window. Returns $true for the last one.
function Step-ToolboxApply([string]$Line) {
  $w = $script:Window
  $progress = $w.FindName('ProgressText')
  if ($Line -like '::stage::*') {
    $null, $null, $index, $stage, $got, $total = $Line -split '::'
    $index = [int]$index; $got = [long]$got; $total = [long]$total
    $row = $script:Rows[$index]
    $mark, $text, $head = switch ($stage) {
      'download' { '↓', 'StDownload', 'Downloading' }
      'retry'    { '↓', 'StRetry', 'Downloading' }
      'check'    { '●', 'StCheck', 'Checking' }
      'unpack'   { '●', 'StUnpack', 'Unpacking' }
      'install'  { '●', 'StInstall', 'Installing' }
      'run'      { '●', 'StRun', 'Working' }
      default    { '●', 'StStart', 'Working' }
    }
    $script:Stage = $stage
    if (-not $script:CancelState.Requested) { $progress.Text = (T $head) -f $row.Title, ($index + 1), @($script:Rows).Count }
    $w.FindName('SkipButton').Visibility = $(if ($stage -eq 'install') { 'Visible' } else { 'Collapsed' })
    if ($stage -eq 'unpack' -and $total -gt 0) {
      $w.FindName('DownloadBar').Value = $got / $total
      $w.FindName('DownloadText').Text = "$([Math]::Floor(100 * $got / $total))%"
    }
    if ($stage -eq 'download') {
      # The speed of the last 5 seconds: steady enough to read, quick enough to be true
      $now = [DateTime]::UtcNow
      if ($script:Samples.Count -and $got -lt $script:Samples[$script:Samples.Count - 1].Got) { $script:Samples.Clear() }
      [void]$script:Samples.Add(@{ At = $now; Got = $got })
      while ($script:Samples.Count -gt 2 -and ($now - $script:Samples[0].At).TotalSeconds -gt 5) { $script:Samples.RemoveAt(0) }
      $seconds = ($now - $script:Samples[0].At).TotalSeconds
      $speed = $(if ($seconds -ge 1) { ($got - $script:Samples[0].Got) / $seconds } else { 0 })
      $w.FindName('DownloadBar').Value = $(if ($total -gt 0) { $got / $total } else { 0 })
      $w.FindName('DownloadText').Text = Format-ToolboxDownload $got $total $speed
    } else { $script:Samples.Clear() }
    if ($row.Stage -ne $stage) {
      $row.Stage = $stage; $row.Mark = $mark; $row.Text = T $text
      Show-ToolboxDownload ($stage -in 'download', 'retry' -or ($stage -eq 'unpack' -and $total -gt 0))
      Show-ToolboxRows $index
    }
    return $false
  }
  if ($Line -like '::item::*') {
    $null, $null, $index, $state, $message = $Line -split '::', 5
    $row = $script:Rows[[int]$index]
    $row.Mark = @{ ok = '✓'; failed = '✗'; cancelled = '–' }[$state]
    $row.Text = $(if ($message) { $message } else { T 'Done' })
    $row.Stage = 'end'
    $script:Samples.Clear()
    Show-ToolboxDownload $false
    $check = $script:ApplyTicked[[int]$index]
    if ($state -eq 'ok' -and $check) { $check.IsChecked = $false }   # done: not run again by the next Apply
    if ($state -eq 'failed' -and $script:LogPath) { $w.FindName('LogButton').Visibility = 'Visible' }
    Show-ToolboxRows ([int]$index)
    return $false
  }
  if ($Line -eq '::restart::') { $w.FindName('RestartBanner').Visibility = 'Visible'; return $false }
  if ($Line -like '::done::*') {
    $parts = $Line -split '::'
    $script:Applying = $false
    foreach ($c in $script:Checks) { $c.IsEnabled = $true }
    foreach ($s in $script:States) { if ($s.Undo) { $s.Undo.IsEnabled = $true } }
    $w.FindName('RestartButton').IsEnabled = $true
    $w.FindName('SkipButton').Visibility = 'Collapsed'
    Update-ToolboxStates
    Show-ToolboxDownload $false
    $w.FindName('CancelButton').Visibility = 'Collapsed'
    $w.FindName('ApplyButton').IsEnabled = $true
    Update-ToolboxSelection
    $progress.Text = ((T 'Summary') -f $parts[2], $parts[3]) + $(if ([int]$parts[4]) { ' ' + ((T 'SummaryCancel') -f $parts[4]) })
    if ($script:Closing) { $w.Close() }
    return $true
  }
  [void]$script:ExtraLines.Add($Line)
  Show-ToolboxRows
  $false
}

# Cancel: a download stops at once; an installer that is already open is left to finish
function Stop-ToolboxApply {
  $script:CancelState.Requested = $true
  $w = $script:Window
  $w.FindName('CancelButton').IsEnabled = $false
  $w.FindName('ProgressText').Text = T $(if ($script:Stage -in 'install', 'run', 'unpack') { 'CancelAfter' } else { 'Cancelling' })
}

function Restart-ToolboxPc { Start-Process shutdown.exe -ArgumentList '/r /t 0' -WindowStyle Hidden }

# Runs the ticked items, or only $One (the Undo button), in a background runspace so the window stays alive while
# installers run. The tick boxes are locked until the end
function Start-ToolboxApply($One) {
  $w = $script:Window
  $ticked = $(if ($One) { @() } else { @(Get-TickedChecks) })
  if (-not $One -and -not $ticked.Count) { $w.FindName('ProgressText').Text = T 'NothingTicked'; return }
  $selections = $(if ($One) { @($One) } else { @($ticked | ForEach-Object { $_.Tag }) })
  foreach ($c in $script:Checks) { $c.IsEnabled = $false }
  foreach ($s in $script:States) { if ($s.Undo) { $s.Undo.IsEnabled = $false } }
  $w.FindName('RestartButton').IsEnabled = $false
  $w.FindName('LogButton').Visibility = 'Collapsed'
  $script:Applying = $true
  $script:ApplyTicked = $ticked
  $script:Rows = @($selections | ForEach-Object { @{ Title = $_.Title; Mark = '·'; Text = T 'StWaiting'; Stage = '' } })
  $script:ExtraLines = New-Object System.Collections.ArrayList
  $script:Samples = New-Object System.Collections.ArrayList
  $script:Stage = 'start'
  $script:CancelState = [hashtable]::Synchronized(@{ Requested = $false; Skip = $false; Log = $script:LogPath })
  $w.FindName('ApplyButton').IsEnabled = $false
  $cancel = $w.FindName('CancelButton'); $cancel.IsEnabled = $true; $cancel.Visibility = 'Visible'
  Update-ToolboxSelection
  Show-ToolboxRows 0
  $queue = [System.Collections.Concurrent.ConcurrentQueue[string]]::new()
  $script:ApplyQueue = $queue
  $rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open()
  $ps = [powershell]::Create(); $ps.Runspace = $rs
  [void]$ps.AddScript(${function:Invoke-ToolboxApplyJob}.ToString()).AddArgument($PSCommandPath).AddArgument($selections).AddArgument($queue).AddArgument($script:Lang).AddArgument($script:CancelState)
  $script:ApplyHandle = $ps.BeginInvoke()
  $script:ApplyPs = $ps
  $script:ApplyRs = $rs
  $timer = New-Object System.Windows.Threading.DispatcherTimer
  $timer.Interval = [TimeSpan]::FromMilliseconds(200)
  $timer.Add_Tick({
    $line = $null
    # The job died without its done marker (should not happen, the job always sends one): end here
    if ($script:ApplyQueue.IsEmpty -and "$($script:ApplyPs.InvocationStateInfo.State)" -in 'Failed', 'Completed', 'Stopped') {
      $script:ApplyQueue.Enqueue("✗ $($script:ApplyPs.InvocationStateInfo.Reason)")
      $script:ApplyQueue.Enqueue('::done::0::1::0')
    }
    while ($script:ApplyQueue.TryDequeue([ref]$line)) {
      if (Step-ToolboxApply $line) {
        $this.Stop()
        $script:ApplyPs.Dispose(); $script:ApplyRs.Dispose()
        break
      }
    }
  })
  $timer.Start()
}

# ---------------------------------------------------------------- update and install

$VersionUrl = 'https://somov.org/toolbox/version.json'
$ScriptUrl = 'https://somov.org/toolbox/somov-toolbox.ps1'
$IconUrl = 'https://somov.org/toolbox/somov.ico'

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
  $icon = Join-Path (Split-Path -Parent $Script) 'somov.ico'
  $lnk.IconLocation = $(if (Test-Path $icon) { $icon } else { "$env:SystemRoot\System32\imageres.dll,109" })
  $lnk.Description = 'somov Toolbox'
  $lnk.Save()
}

# A copy started from a downloaded zip moves into ProgramData, so every copy updates in one place.
# Returns the installed script path, or $null when this already is the installed copy.
function Install-ToolboxCopy([string]$From = $PSScriptRoot, [string]$To = $InstallDir) {
  if ([IO.Path]::GetFullPath($From).TrimEnd('\') -eq [IO.Path]::GetFullPath($To).TrimEnd('\')) { return $null }
  New-Item -ItemType Directory -Force $To | Out-Null
  foreach ($f in 'somov-toolbox.ps1', 'Start somov Toolbox.cmd', 'items.json', 'somov.ico') {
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

# The installed folder holds what later runs as administrator, so only administrators may write there. (A folder made in
# ProgramData lets every program add files.) Done once; SIDs instead of names, which differ by language
function Protect-ToolboxFolder([string]$Path = (Split-Path -Parent $InstallDir)) {
  try {
    if (-not (Test-Path $Path) -or (Get-Acl $Path).AreAccessRulesProtected) { return }
    $quiet = { param($a) Start-Process icacls.exe -ArgumentList $a -WindowStyle Hidden -Wait }
    & $quiet "`"$Path`" /setowner *S-1-5-32-544 /T /C /Q"
    & $quiet "`"$Path`" /inheritance:r /grant:r *S-1-5-18:(OI)(CI)F *S-1-5-32-544:(OI)(CI)F *S-1-5-32-545:(OI)(CI)RX /C /Q"
    & $quiet "`"$Path\*`" /reset /T /C /Q"
  } catch { }
}

# Copies from before 1.1.0 have no icon of their own: it is downloaded once, and the shortcut on the desktop gets it
function Update-ToolboxIcon([string]$Folder = $InstallDir, [string[]]$Desktops = @([Environment]::GetFolderPath('CommonDesktopDirectory'), [Environment]::GetFolderPath('Desktop'))) {
  try {
    $icon = Join-Path $Folder 'somov.ico'
    if (-not (Test-Path $icon)) { Receive-ToolboxFile $IconUrl $icon 1 1 5 }
    foreach ($d in $Desktops) {
      $link = Join-Path $d 'somov Toolbox.lnk'
      if ((Test-Path $link) -and (New-Object -ComObject WScript.Shell).CreateShortcut($link).IconLocation -notlike "$icon*") {
        New-ToolboxShortcut (Join-Path $Folder 'somov-toolbox.ps1') $link
      }
    }
  } catch { }
}

# ---------------------------------------------------------------- start

# One toolbox at a time: two would delete each other's downloads. $false: another one is running, and it was asked to show itself
function Enter-ToolboxInstance([string]$Name = 'Global\somov-toolbox', [int]$Wait = 5000) {
  try {
    $script:Wake = New-Object Threading.EventWaitHandle $false, 'AutoReset', "$Name-show"
    $script:Mutex = New-Object Threading.Mutex $false, $Name
    try {
      if ($script:Mutex.WaitOne(0)) { return $true }
      [void]$script:Wake.Set()
      return $script:Mutex.WaitOne($Wait)   # it may be the same toolbox, just starting its new version
    } catch [Threading.AbandonedMutexException] { return $true }
  } catch { return $true }   # started by another user: work without the lock
}

function Exit-ToolboxInstance {
  if ($script:Mutex) { try { $script:Mutex.ReleaseMutex() } catch { }; $script:Mutex.Dispose(); $script:Mutex = $null }
  if ($script:Wake) { $script:Wake.Dispose(); $script:Wake = $null }
}

# Without a name of its own the window counts as PowerShell: the taskbar shows the PowerShell icon
function Set-ToolboxAppId([string]$Id = 'somov.Toolbox') {
  try {
    Add-Type -Namespace Somov -Name Taskbar -MemberDefinition '[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);'
    [void][Somov.Taskbar]::SetCurrentProcessExplicitAppUserModelID($Id)
  } catch { }
}

# The body of the background job at the start: the new version, the icon, the list
function Invoke-ToolboxStartJob($ScriptPath, $Full) {
  . $ScriptPath
  if ($Full) {
    Set-ToolboxAppId
    if (Update-Toolbox) { return @{ Updated = $true } }
    Update-ToolboxIcon
  }
  Get-ToolboxFeed -Url $FeedUrl -CachePath (Join-Path $InstallDir 'items.json')
}

# Runs it while the window (or the small "loading" one) stays alive. After $Seconds the list kept from the last time is used
function Get-ToolboxStartData([bool]$Full, [int]$Seconds = 20) {
  $ps = [powershell]::Create()
  [void]$ps.AddScript(${function:Invoke-ToolboxStartJob}.ToString()).AddArgument($PSCommandPath).AddArgument($Full)
  $job = $ps.BeginInvoke()
  $clock = [Diagnostics.Stopwatch]::StartNew()
  $frame = New-Object System.Windows.Threading.DispatcherFrame
  $timer = New-Object System.Windows.Threading.DispatcherTimer
  $timer.Interval = [TimeSpan]::FromMilliseconds(40)
  $timer.Add_Tick({ if ($job.IsCompleted -or $clock.Elapsed.TotalSeconds -gt $Seconds) { $timer.Stop(); $frame.Continue = $false } }.GetNewClosure())
  $timer.Start()
  [System.Windows.Threading.Dispatcher]::PushFrame($frame)
  $r = $null
  if ($job.IsCompleted) { try { $r = $ps.EndInvoke($job) | Where-Object { $_ -is [hashtable] } | Select-Object -Last 1 } catch { }; $ps.Dispose() }
  else { [void]$ps.BeginStop($null, $null) }
  if ($r) { return $r }
  $cache = Join-Path $InstallDir 'items.json'
  $feed = try { Get-Content $cache -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json } catch { [pscustomobject]@{ categories = @(); items = @() } }
  @{ Feed = $feed; Offline = $true }
}

# Something to look at while the list is loading
function New-ToolboxSplash {
  Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
  $w = [Windows.Markup.XamlReader]::Parse(@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="somov Toolbox" Width="340" Height="120" WindowStyle="None" ResizeMode="NoResize" ShowInTaskbar="False" AllowsTransparency="True" Background="Transparent"
        WindowStartupLocation="CenterScreen" FontFamily="Segoe UI" UseLayoutRounding="True">
  <Border Background="#0f1115" BorderBrush="#2b303a" BorderThickness="1" CornerRadius="14" Padding="26,0">
    <StackPanel VerticalAlignment="Center">
      <TextBlock Text="somov Toolbox" FontSize="20" FontWeight="Bold" Foreground="#f0f2f5"/>
      <TextBlock x:Name="Text" FontSize="13" Foreground="#a9b0bc" Margin="0,4,0,12"/>
      <Grid Height="4" ClipToBounds="True">
        <Border Background="#20242d" CornerRadius="2"/>
        <Border Background="#2563eb" CornerRadius="2" Width="90" HorizontalAlignment="Left">
          <Border.RenderTransform><TranslateTransform x:Name="Move" X="-90"/></Border.RenderTransform>
          <Border.Triggers><EventTrigger RoutedEvent="Border.Loaded"><BeginStoryboard><Storyboard RepeatBehavior="Forever">
            <DoubleAnimation Storyboard.TargetProperty="(UIElement.RenderTransform).(TranslateTransform.X)" From="-90" To="290" Duration="0:0:1.1"/>
          </Storyboard></BeginStoryboard></EventTrigger></Border.Triggers>
        </Border>
      </Grid>
    </StackPanel>
  </Border>
</Window>
'@)
  $w.FindName('Text').Text = T 'Loading'
  $w
}

function Start-Toolbox {
  if (-not (Test-IsAdmin)) {
    try { Start-Process powershell.exe -Verb RunAs -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$PSCommandPath`"" } catch { }
    return
  }
  if (-not (Enter-ToolboxInstance)) { return }
  # A downloaded copy installs itself and continues from ProgramData; the installed copy updates itself
  $installed = try { Install-ToolboxCopy } catch { $null }
  if ($installed) { Protect-ToolboxFolder; Restart-Toolbox $installed; return }
  Protect-ToolboxFolder
  $script:LogPath = Join-Path $InstallDir 'toolbox.log'
  $splash = New-ToolboxSplash
  $splash.Show()
  Clear-ToolboxWork
  $r = Get-ToolboxStartData $true
  if ($r.Updated) { $splash.Close(); Restart-Toolbox (Join-Path $InstallDir 'somov-toolbox.ps1'); return }
  $os = Get-OsFamily ([int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuild)
  $model = @{ Feed = $r.Feed; Offline = $r.Offline; Os = $os; Selection = (Select-ToolboxItems -Feed $r.Feed -Os $os); OsText = (Get-OsText); Updated = (Test-ToolboxUpdated) }
  Write-ToolboxLog "start $ToolboxVersion, $($model.OsText)$(if ($r.Offline) { ', offline' })"
  $w = New-ToolboxWindow -Model $model -Lang (Get-ToolboxLanguage (Get-UICulture).Name)
  $script:Splash = $splash
  $w.Add_ContentRendered({ $script:Splash.Close() })
  # A second start of the toolbox only brings this window to the front
  $timer = New-Object System.Windows.Threading.DispatcherTimer
  $timer.Interval = [TimeSpan]::FromMilliseconds(300)
  $timer.Add_Tick({
    if ($script:Wake -and $script:Wake.WaitOne(0)) {
      if ($script:Window.WindowState -eq 'Minimized') { $script:Window.WindowState = 'Normal' }
      $script:Window.Topmost = $true; [void]$script:Window.Activate(); $script:Window.Topmost = $false
    }
  })
  $timer.Start()
  [void]$w.ShowDialog()
  $timer.Stop()
  Exit-ToolboxInstance
}

function Restart-Toolbox([string]$Script) {
  Exit-ToolboxInstance
  Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$Script`""
}

if ($MyInvocation.InvocationName -ne '.') { Start-Toolbox }
