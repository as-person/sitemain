# Pester 3.4 tests for the final-review fixes.
# Run: powershell -NoProfile -Command "Invoke-Pester _src/toolbox-tests/Fixes.Tests.ps1"
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$scriptPath = Join-Path $root 'toolbox\somov-toolbox.ps1'
. $scriptPath
$feed = Get-Content (Join-Path $root 'toolbox\items.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$item = { param($id) $feed.items | Where-Object id -eq $id }

Describe 'TLS 1.2 is on (Windows 10 PowerShell 5.1 may default to SSL3/TLS 1.0)' {
  It 'enables Tls12' { ([Net.ServicePointManager]::SecurityProtocol -band [Net.SecurityProtocolType]::Tls12) | Should Be ([Net.SecurityProtocolType]::Tls12) }
}

Describe 'installer exit codes' {
  It 'a script that exits 1 is reported as failed' {
    Mock Save-ToolboxFile { $Dest }
    Mock Start-Process { [pscustomobject]@{ ExitCode = 1 } }
    $i = [pscustomobject]@{ id = 'x'; kind = 'script'; title = @{ ru = 'x' } }
    (Invoke-ToolboxItem -Item $i -File ([pscustomobject]@{ url = 'https://dl3.somov.org/x.bat'; name = 'x.bat' }) -Log { }).Ok | Should Be $false
  }
  It 'an exe that asks for a reboot (3010) is a success' {
    Mock Save-ToolboxFile { $Dest }
    Mock Start-Process { [pscustomobject]@{ ExitCode = 3010 } }
    $i = [pscustomobject]@{ id = 'x'; kind = 'exe' }
    (Invoke-ToolboxItem -Item $i -File ([pscustomobject]@{ url = 'https://dl3.somov.org/x.exe'; name = 'x.exe' }) -Log { }).Ok | Should Be $true
  }
  It 'a failing install_all.bat is reported as failed' {
    Mock Save-ToolboxFile { $Dest }
    Mock Expand-ToolboxArchive { }
    Mock Start-Process { [pscustomobject]@{ ExitCode = 5 } }
    $vc = & $item 'vcpp-runtimes'
    (Invoke-ToolboxItem -Item $vc -File $vc.files[0] -Log { }).Ok | Should Be $false
  }
}

Describe 'cmd quoting survives ( ) & in paths' {
  It 'wraps the whole command in an extra pair of quotes' {
    Mock Save-ToolboxFile { 'C:\Users\Ivan (Work)\AppData\Local\Temp\somov-toolbox\x.bat' }
    Mock Start-Process { [pscustomobject]@{ ExitCode = 0 } }
    $i = [pscustomobject]@{ id = 'x'; kind = 'script' }
    Invoke-ToolboxItem -Item $i -File ([pscustomobject]@{ url = 'https://dl3.somov.org/x.bat'; name = 'x.bat' }) -Log { } | Out-Null
    Assert-MockCalled Start-Process -Scope It -ParameterFilter { "$ArgumentList" -eq '/c ""C:\Users\Ivan (Work)\AppData\Local\Temp\somov-toolbox\x.bat" <nul"' }
  }
}

Describe 'PowerShell commands with spaces in folder names' {
  It 'passes the code as -EncodedCommand so quotes and Cyrillic survive' {
    Mock Start-Process { $script:args_ = $ArgumentList; [pscustomobject]@{ ExitCode = 0 } }
    Invoke-ToolboxPowerShell 'Export-WindowsDriver -Online -Destination "D:\Мои драйверы"' | Out-Null
    $list = @($script:args_)
    $i = [array]::IndexOf($list, '-EncodedCommand')
    $i | Should BeGreaterThan -1
    [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($list[$i + 1])) | Should Match 'D:\\Мои драйверы'
  }
  It 'a command that fails is reported as failed' {
    Mock Start-Process { [pscustomobject]@{ ExitCode = 1 } }
    Invoke-ToolboxPowerShell 'throw 1' | Should Be $false
  }
}

Describe 'links open in the normal (not elevated) browser' {
  It 'opens a page through explorer.exe' {
    Mock Start-Process { }
    Open-ToolboxUrl 'https://somov.org/tweaks/defrag-tools'
    Assert-MockCalled Start-Process -Scope It -ParameterFilter { $FilePath -eq 'explorer.exe' -and "$ArgumentList" -like '*somov.org/tweaks/defrag-tools*' }
  }
}

Describe 'the apply job always finishes' {
  It 'a broken script path still reports an error and the done marker' {
    $q = [System.Collections.Concurrent.ConcurrentQueue[string]]::new()
    Invoke-ToolboxApplyJob -ScriptPath 'C:\no\such\script.ps1' -Selections @() -Queue $q -Lang 'ru'
    $lines = @(); $line = $null; while ($q.TryDequeue([ref]$line)) { $lines += $line }
    ($lines | Where-Object { $_ -like '✗*' }) | Should Not BeNullOrEmpty
    $lines[-1] | Should Match '^::done::'
  }
}

Describe 'the apply job in a real runspace (as Start-ToolboxApply runs it)' {
  It 'loads the script from its text and reports done' {
    $q = [System.Collections.Concurrent.ConcurrentQueue[string]]::new()
    $rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript(${function:Invoke-ToolboxApplyJob}.ToString()).AddArgument($scriptPath).AddArgument(@()).AddArgument($q).AddArgument('ru')
    $ps.Invoke() | Out-Null
    $lines = @(); $line = $null; while ($q.TryDequeue([ref]$line)) { $lines += $line }
    $ps.Dispose(); $rs.Dispose()
    ($lines -join ' | ') | Should Be '::done::0::0::0'
  }
}

# Starts it as the toolbox does and waits for the end
function Get-CmdExitCode([string]$Path, [string]$Folder) { $p = Start-ToolboxCmd $Path $Folder -NoPause; [void](Wait-ToolboxProcess $p); $p.ExitCode }

Describe 'script windows (1.0.2)' {
  $dir = Join-Path $env:TEMP 'somov pause test'
  New-Item -ItemType Directory -Force $dir | Out-Null
  It 'a script that ends with "Press any key" finishes by itself, also with spaces and brackets in its name' {
    $f = Join-Path $dir 'Clear(Run As Admin).bat'
    Set-Content $f "@echo off`r`necho ran> `"%~dp0ran.txt`"`r`npause" -Encoding ASCII
    Get-CmdExitCode $f $dir | Should Be 0
    Test-Path (Join-Path $dir 'ran.txt') | Should Be $true
  }
  It 'the exit code of a failed script still comes through' {
    $f = Join-Path $dir 'bad.cmd'
    Set-Content $f "@echo off`r`npause`r`nexit /b 7" -Encoding ASCII
    Get-CmdExitCode $f $dir | Should Be 7
  }
  It 'a window closed with the cross is explained in words' {
    $r = Get-ExitResult ([pscustomobject]@{ ExitCode = -1073741510 })
    $r.Ok | Should Be $false
    $r.Message | Should Not Match '1073741510'
  }
  It 'DirectX: 0xAA...... from a Microsoft IExpress package is a success, other negative codes are errors' {
    foreach ($code in -1442840576, -1442840575, -1442840574) { (Get-ExitResult ([pscustomobject]@{ ExitCode = $code }) 0, 3010, 1641).Ok | Should Be $true }
    foreach ($code in -2147467259, -1, -1442840320) { (Get-ExitResult ([pscustomobject]@{ ExitCode = $code }) 0, 3010, 1641).Ok | Should Be $false }
    (Get-ExitResult ([pscustomobject]@{ ExitCode = -1442840576 })).Ok | Should Be $false
  }
  It 'script items run without the pause' {
    Mock Save-ToolboxFile { $Dest }
    Mock Start-Process { [pscustomobject]@{ ExitCode = 0 } }
    $i = [pscustomobject]@{ id = 'x'; kind = 'script' }
    (Invoke-ToolboxItem -Item $i -File ([pscustomobject]@{ url = 'https://dl3.somov.org/x.cmd'; name = 'x.cmd' }) -Log { }).Ok | Should Be $true
    Assert-MockCalled Start-Process -Scope It -ParameterFilter { "$ArgumentList" -like '*<nul*' }
  }
  Remove-Item $dir -Recurse -Force
}

Describe 'the script that cleans %TEMP% (1.0.3)' {
  $dir = Join-Path $env:TEMP 'somov-clean-test'
  $temp = Join-Path $dir 'temp'; $work = Join-Path $dir 'work'
  New-Item -ItemType Directory -Force $temp, $work | Out-Null
  $code = "@echo off`r`ndel /s /f /q `"$temp\*.*`" >nul`r`npause"
  It 'kept in the folder it cleans, it deletes itself and fails: the bug' {
    Set-Content (Join-Path $temp 'clean.bat') $code -Encoding ASCII
    Get-CmdExitCode (Join-Path $temp 'clean.bat') $temp | Should Be 1
  }
  It 'kept elsewhere, it cleans and succeeds' {
    Set-Content (Join-Path $temp 'junk.txt') 'x' -Encoding ASCII
    Set-Content (Join-Path $work 'clean.bat') $code -Encoding ASCII
    Get-CmdExitCode (Join-Path $work 'clean.bat') $work | Should Be 0
    Test-Path (Join-Path $temp 'junk.txt') | Should Be $false
  }
  It 'the toolbox does not keep its downloads in %TEMP%' {
    $WorkDir.StartsWith([IO.Path]::GetFullPath($env:TEMP), 'OrdinalIgnoreCase') | Should Be $false
  }
  It 'old downloads are removed at the start' {
    Clear-ToolboxWork $work
    Test-Path $work | Should Be $false
    { Clear-ToolboxWork $work } | Should Not Throw
  }
  Remove-Item $dir -Recurse -Force
}
