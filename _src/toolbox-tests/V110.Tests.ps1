# Pester 3.4 tests for 1.1.0: waiting, hashes, unpacking, "On" and "Undo", one window, closing, the size of the window.
# Run: powershell -NoProfile -STA -Command "Invoke-Pester _src/toolbox-tests/V110.Tests.ps1"
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$scriptPath = Join-Path $root 'toolbox\somov-toolbox.ps1'
. $scriptPath
$feed = Get-Content (Join-Path $root 'toolbox\items.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$dir = Join-Path $env:TEMP 'somov-v110-test'
if (Test-Path $dir) { & icacls.exe $dir /reset /T /C /Q | Out-Null }   # left by a broken run
Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory $dir | Out-Null
$WorkDir = Join-Path $dir 'work'; $ArchiveDir = Join-Path $dir 'downloads'; New-Item -ItemType Directory $WorkDir | Out-Null

Describe 'Wait-ToolboxProcess' {
  $own = Join-Path $dir 'own'; New-Item -ItemType Directory $own | Out-Null
  Copy-Item "$env:SystemRoot\System32\PING.EXE" (Join-Path $own 'setup-copy.exe')
  $time = { param($code) $c = [Diagnostics.Stopwatch]::StartNew(); & $code | Out-Null; $c.Elapsed.TotalSeconds }
  It 'does not wait for the program an installer opens at the end' {
    (& $time { Wait-ToolboxProcess (Start-Process cmd.exe -ArgumentList '/c start /b ping -n 9 127.0.0.1 >nul' -PassThru -WindowStyle Hidden) @($own) }) | Should BeLessThan 5
  }
  It 'waits for a copy of the installer started from its own folder' {
    (& $time { Wait-ToolboxProcess (Start-Process cmd.exe -ArgumentList "/c start /b $own\setup-copy.exe -n 5 127.0.0.1 >nul & ping -n 2 127.0.0.1 >nul" -PassThru -WindowStyle Hidden) @($own) }) | Should BeGreaterThan 3
  }
  It 'Do not wait lets go at once' {
    $script:Cancel = @{ Requested = $false; Skip = $true }
    $p = Start-Process ping.exe -ArgumentList '-n 9 127.0.0.1' -PassThru -WindowStyle Hidden
    $r = Wait-ToolboxProcess $p @($own)
    $p.Kill(); $script:Cancel = $null
    $r | Should Be $false
  }
}

Describe 'results' {
  It 'a restart is asked for by 3010 and by the restart bit of IExpress, not by 0' {
    (Get-ExitResult ([pscustomobject]@{ ExitCode = 3010 }) 0, 3010, 1641).Restart | Should Be $true
    (Get-ExitResult ([pscustomobject]@{ ExitCode = -1442840575 }) 0, 3010, 1641).Restart | Should Be $true
    (Get-ExitResult ([pscustomobject]@{ ExitCode = -1442840576 }) 0, 3010, 1641).Restart | Should Be $false
    (Get-ExitResult ([pscustomobject]@{ ExitCode = 0 }) 0, 3010, 1641).Restart | Should Be $false
  }
  It 'the check decides when a script ends with the code of an unimportant command' {
    $f = Join-Path $dir 'made.txt'; Set-Content $f 'x'
    $file = [pscustomobject]@{ check = @([pscustomobject]@{ file = @($f) }) }
    $bad = [pscustomobject]@{ ExitCode = 1 }
    (Complete-ToolboxProcess $bad $file $false).Ok | Should Be $true
    (Complete-ToolboxProcess $bad $file $true).Ok | Should Be $false
    (Complete-ToolboxProcess $bad ([pscustomobject]@{ name = 'x' }) $false).Ok | Should Be $false
  }
}

Describe 'a downloaded file is compared with the checked one' {
  Mock Receive-ToolboxFile { [IO.File]::WriteAllText($Dest, 'abc') }
  It 'the right one stays' {
    Save-ToolboxFile 'https://dl3.somov.org/a' (Join-Path $dir 'a') 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad' | Should Be (Join-Path $dir 'a')
  }
  It 'another one is deleted and not started' {
    { Save-ToolboxFile 'https://dl3.somov.org/b' (Join-Path $dir 'b') ('0' * 64) } | Should Throw
    Test-Path (Join-Path $dir 'b') | Should Be $false
  }
}

Describe 'Expand-ToolboxArchive' {
  Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
  function New-Zip([string]$Path, $Entries) {
    $z = [IO.Compression.ZipFile]::Open($Path, 'Create')
    foreach ($n in $Entries.Keys) { $s = $z.CreateEntry($n).Open(); $b = [Text.Encoding]::UTF8.GetBytes($Entries[$n]); $s.Write($b, 0, $b.Length); $s.Dispose() }
    $z.Dispose()
  }
  It 'unpacks folders, Russian names and both kinds of slashes' {
    New-Zip "$dir\ok.zip" ([ordered]@{ 'a.txt' = 'one'; 'sub/b.txt' = 'two'; 'win\c.txt' = 'three'; 'Папка/файл.txt' = 'four'; 'empty/' = '' })
    Expand-ToolboxArchive "$dir\ok.zip" "$dir\ok"
    Get-Content "$dir\ok\sub\b.txt" | Should Be 'two'
    Get-Content "$dir\ok\win\c.txt" | Should Be 'three'
    Get-Content "$dir\ok\Папка\файл.txt" | Should Be 'four'
    Test-Path "$dir\ok\empty" | Should Be $true
  }
  It 'a name with ..\ does not get out of the folder' {
    New-Zip "$dir\slip.zip" ([ordered]@{ '../slip.txt' = 'bad' })
    { Expand-ToolboxArchive "$dir\slip.zip" "$dir\slip" } | Should Throw
    Test-Path "$dir\slip.txt" | Should Be $false
  }
  It 'Cancel stops it' {
    $script:Cancel = @{ Requested = $true }
    $e = $null; try { Expand-ToolboxArchive "$dir\ok.zip" "$dir\c" } catch { $e = $_.Exception }
    $script:Cancel = $null
    $e.GetBaseException().GetType().Name | Should Be 'OperationCanceledException'
  }
  It 'everything else goes to tar of Windows, and its failure is an error' {
    & "$env:SystemRoot\System32\tar.exe" -cf "$dir\t.tar" -C "$dir\ok" a.txt
    Expand-ToolboxArchive "$dir\t.tar" "$dir\t"
    Get-Content "$dir\t\a.txt" | Should Be 'one'
    Set-Content "$dir\broken.rar" 'no archive'
    { Expand-ToolboxArchive "$dir\broken.rar" "$dir\r" } | Should Throw
  }
}

Describe 'archives' {
  $zip = [pscustomobject]@{ id = 'x'; kind = 'archive'; run = 'go.cmd' }
  $file = [pscustomobject]@{ url = 'https://dl3.somov.org/x.zip'; name = 'x.zip' }
  It 'an installer runs in the work folder and leaves nothing behind' {
    Mock Save-ToolboxFile { Set-Content $Dest 'zip'; $Dest }
    Mock Expand-ToolboxArchive { New-Item -ItemType Directory -Force $Folder | Out-Null; Set-Content (Join-Path $Folder 'go.cmd') "@echo off`r`nexit /b 3010" -Encoding ASCII }
    $r = Invoke-ToolboxItem -Item $zip -File $file -Log { }
    $r.Ok | Should Be $true; $r.Restart | Should Be $true
    @(Get-ChildItem $WorkDir).Count | Should Be 0
    Test-Path $ArchiveDir | Should Be $false
  }
  It 'a program without an installer: the folder opens, the words say so, the archive is gone' {
    Mock Save-ToolboxFile { Set-Content $Dest 'zip'; $Dest }
    Mock Expand-ToolboxArchive { New-Item -ItemType Directory -Force $Folder | Out-Null }
    Mock Start-Process { }
    $r = Invoke-ToolboxItem -Item ([pscustomobject]@{ id = 'x'; kind = 'archive' }) -File $file -Log { }
    $r.Ok | Should Be $true; $r.Message | Should Be (T 'FolderOpened')
    @(Get-ChildItem $WorkDir).Count | Should Be 0
    Assert-MockCalled Start-Process -Times 1 -Scope It -ParameterFilter { $FilePath -eq 'explorer.exe' }
  }
}

# The real tweak files and the real undo files, in a branch of their own: HKCU\Software\somov-toolbox-test
Describe 'On and Undo' {
  $branch = 'HKEY_CURRENT_USER\Software\somov-toolbox-test'
  $clean = { Remove-Item "Registry::$branch" -Recurse -Force -ErrorAction SilentlyContinue }
  $realPath = ${function:Get-ToolboxRegistryPath}
  Mock Get-ToolboxRegistryPath { "$branch\$(& $realPath $Key)" }
  $apply = { param($path)
    $b = [IO.File]::ReadAllBytes($path)
    $text = $(if ($b[0] -eq 0xFF -and $b[1] -eq 0xFE) { [Text.Encoding]::Unicode.GetString($b) } else { [Text.Encoding]::UTF8.GetString($b) })
    if ($path -like '*.reg') {
      $f = Join-Path $dir 'test.reg'
      Set-Content $f ([regex]::Replace($text, '(?m)^\[(-?)(HKEY_)', "[`$1$branch\`$2")) -Encoding Unicode
      & reg.exe import $f 2>&1 | Out-Null
    } else {
      $f = Join-Path $dir 'test.cmd'
      Set-Content $f ($text.Replace('"HKCU\', "`"$branch\HKEY_CURRENT_USER\").Replace('"HKLM\', "`"$branch\HKEY_LOCAL_MACHINE\")) -Encoding ASCII
      & cmd.exe /c "`"$f`" <nul >nul 2>&1"
    }
  }
  # The print command of the photo viewer is the same in a clean Windows: the tweak writes it again, Undo leaves it
  $print = 'Registry::' + $branch + '\HKEY_CLASSES_ROOT\Applications\photoviewer.dll\shell\print'
  $snapshot = { Remove-Item $print -Recurse -Force -ErrorAction SilentlyContinue; (& reg.exe query $branch /s 2>$null | Where-Object { $_ -match 'REG_' -and $_ -notmatch 'ITBar7Layout' }) -join "`n" }
  $get = { param($file)
    if ($file.url -like 'https://somov.org/*') { return (Join-Path $root ([uri]$file.url).AbsolutePath.TrimStart('/').Replace('/', '\')) }
    $f = Join-Path $dir $file.name; if (-not (Test-Path -LiteralPath $f)) { Receive-ToolboxFile $file.url $f }; $f
  }
  foreach ($i in @($feed.items | Where-Object { $_.undo })) {
    It "$($i.id): the tweak shows as on, Undo brings everything back" {
      $tweak = & $get $i.files[0]; $undo = & $get $i.undo
      & $clean
      & $apply $undo
      $default = & $snapshot
      Test-ToolboxOn $i.files[0] | Should Be $false
      & $apply $tweak
      Test-ToolboxOn $i.files[0] | Should Be $true
      & $apply $undo
      Test-ToolboxOn $i.files[0] | Should Be $false
      & $snapshot | Should Be $default
      & $clean
    }
  }
  foreach ($i in @($feed.items | Where-Object { $_.kind -eq 'reg' -and -not $_.undo })) {
    It "$($i.id): the tweak shows as on" {
      & $clean; & $apply (& $get $i.files[0])
      Test-ToolboxOn $i.files[0] | Should Be $true
      & $clean
    }
  }
}

Describe 'one window' {
  It 'a second start is told to leave and wakes the first one; after it ends the next start works' {
    $name = "Local\somov-test-$PID"
    $other = { param($p, $n) . $p; Enter-ToolboxInstance $n 300; Exit-ToolboxInstance }
    $run = { $ps = [powershell]::Create(); [void]$ps.AddScript($other.ToString()).AddArgument($scriptPath).AddArgument($name); $r = $ps.Invoke(); $ps.Dispose(); $r[0] }
    Enter-ToolboxInstance $name 300 | Should Be $true
    & $run | Should Be $false
    $script:Wake.WaitOne(0) | Should Be $true
    Exit-ToolboxInstance
    & $run | Should Be $true
  }
}

Describe 'the window' {
  $model = @{ Feed = $feed; Offline = $false; Os = '11'; Selection = (Select-ToolboxItems -Feed $feed -Os '11'); OsText = 'x' }
  $w = New-ToolboxWindow -Model $model -Lang 'ru'
  $click = { param($n) $w.FindName($n).RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }
  It 'fits a small screen' {
    $s = New-Object System.Windows.Window; $s.Width = 1080; $s.Height = 720; $s.MinWidth = 820; $s.MinHeight = 560
    Set-ToolboxSize $s 800 552
    "$($s.Width) $($s.Height) $($s.MinWidth) $($s.MinHeight)" | Should Be '800 552 800 552'
    Set-ToolboxSize $s 1920 1040
    $s.Width | Should Be 800
  }
  It 'closing during the work asks; Keep going changes nothing, Stop cancels the work' {
    $script:Applying = $true; $script:Stage = 'download'
    $script:CancelState = @{ Requested = $false; Skip = $false }
    $e = New-Object ComponentModel.CancelEventArgs
    Confirm-ToolboxClose $e
    $e.Cancel | Should Be $true
    $w.FindName('Dialog').Visibility | Should Be 'Visible'
    & $click 'DialogNo'
    $w.FindName('Dialog').Visibility | Should Be 'Collapsed'
    $script:CancelState.Requested | Should Be $false
    Confirm-ToolboxClose $e
    & $click 'DialogYes'
    $script:CancelState.Requested | Should Be $true
    $script:CancelState.Skip | Should Be $true
    $script:Applying = $false; $script:Closing = $false
  }
  It 'without work it closes without a question' {
    $e = New-Object ComponentModel.CancelEventArgs; Confirm-ToolboxClose $e
    $e.Cancel | Should Be $false
  }
  It 'the restart button asks first' {
    Mock Restart-ToolboxPc { }
    [void](Step-ToolboxApply '::restart::')
    $w.FindName('RestartBanner').Visibility | Should Be 'Visible'
    & $click 'RestartButton'; & $click 'DialogNo'
    Assert-MockCalled Restart-ToolboxPc -Times 0 -Exactly -Scope It
    & $click 'RestartButton'; & $click 'DialogYes'
    Assert-MockCalled Restart-ToolboxPc -Times 1 -Exactly -Scope It
  }
  It 'the badge and Undo follow the state of the computer' {
    Mock Test-ToolboxOn { $true }
    Update-ToolboxStates
    @($script:States | Where-Object { $_.Badge.Visibility -ne 'Visible' }).Count | Should Be 0
    Mock Test-ToolboxOn { $false }
    Update-ToolboxStates
    @($script:States | Where-Object { $_.Badge.Visibility -eq 'Visible' }).Count | Should Be 0
    @($script:States | Where-Object { $_.Undo -and $_.Undo.Visibility -eq 'Visible' }).Count | Should Be 0
  }
}

Describe 'the log' {
  It 'is written only when the toolbox is really running, and does not grow for ever' {
    $f = Join-Path $dir 'toolbox.log'
    $script:LogPath = $null; Write-ToolboxLog 'x'; Test-Path $f | Should Be $false
    Set-Content $f (('a' * 99 + "`r`n") * 4000) -Encoding UTF8
    $script:LogPath = $f; Write-ToolboxLog 'последняя строка'; $script:LogPath = $null
    (Get-Item $f).Length | Should BeLessThan 60KB
    (Get-Content $f -Encoding UTF8)[-1] | Should Match 'последняя строка'
  }
}

Describe 'the installed folder' {
  It 'ordinary programs can read it but not write there' {
    $f = Join-Path $dir 'prot'; New-Item -ItemType Directory "$f\Toolbox" | Out-Null; Set-Content "$f\Toolbox\a.ps1" 'x'
    Protect-ToolboxFolder $f
    $acl = Get-Acl $f
    $acl.AreAccessRulesProtected | Should Be $true
    $users = @($acl.Access | Where-Object { $_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value -eq 'S-1-5-32-545' })
    $users.Count | Should Be 1
    ($users[0].FileSystemRights -band [Security.AccessControl.FileSystemRights]::Write) | Should Be 0
    @($acl.Access).Count | Should Be 3
    & icacls.exe $f /reset /T /C /Q | Out-Null   # so the test can delete it
  }
}

Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue
