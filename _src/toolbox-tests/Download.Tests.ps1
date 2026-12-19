# Pester 3.4 tests for downloads: progress, resuming, cancel, errors. A small server on this PC plays the bad connection.
# Run: powershell -NoProfile -Command "Invoke-Pester _src/toolbox-tests/Download.Tests.ps1"
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $root 'toolbox\somov-toolbox.ps1')

$probe = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback, 0); $probe.Start()
$port = $probe.LocalEndpoint.Port; $probe.Stop()
$base = "http://localhost:$port"
$data = New-Object byte[] 3000000; (New-Object Random 1).NextBytes($data)
$seen = [Collections.ArrayList]::Synchronized((New-Object Collections.ArrayList))
$listener = New-Object Net.HttpListener; $listener.Prefixes.Add("$base/"); $listener.Start()
$serve = {
  param($listener, $data, $seen)
  $hits = @{}; $open = @()
  while ($listener.IsListening) {
    try { $c = $listener.GetContext() } catch { break }
    $path = $c.Request.Url.AbsolutePath; $hits[$path]++
    $range = $c.Request.Headers['Range']
    [void]$seen.Add("$path $range $($c.Request.Headers['If-Range']) $($c.Request.UserAgent)")
    $a = $c.Response
    try {
      if ($path -eq '/missing') { $a.StatusCode = 404; $a.Close(); continue }
      if ($path -eq '/dead') { $a.Abort(); continue }
      $from = 0
      if ($range -match 'bytes=(\d+)-' -and $path -ne '/norange') { $from = [int]$Matches[1]; $a.StatusCode = 206; $a.AddHeader('Content-Range', "bytes $from-$($data.Length - 1)/$($data.Length)") }
      $a.AddHeader('ETag', '"v1"')
      $a.ContentLength64 = $data.Length - $from
      $cut = ($path -in '/drop', '/norange' -and $hits[$path] -le 2) -or $path -eq '/stall'
      $count = $(if ($cut) { 1000000 } else { $data.Length - $from })
      $a.OutputStream.Write($data, $from, $count); $a.OutputStream.Flush()
      if ($path -eq '/stall') { $open += $a; continue }   # says nothing more and keeps the line open
      if ($cut) { $a.Abort() } else { $a.Close() }
    } catch { try { $a.Abort() } catch { } }
  }
  foreach ($a in $open) { try { $a.Abort() } catch { } }
}
$server = [powershell]::Create(); [void]$server.AddScript($serve.ToString()).AddArgument($listener).AddArgument($data).AddArgument($seen)
$null = $server.BeginInvoke()

$dir = Join-Path $env:TEMP 'somov-download-test'
Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory $dir | Out-Null
$sha = { param($bytes) [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes)) }
$want = & $sha $data
$same = { param($f) (& $sha ([IO.File]::ReadAllBytes($f))) -eq $want }
$stages = New-Object Collections.ArrayList

Describe 'Receive-ToolboxFile' {
  $script:Report = { param($s, $g, $t) [void]$stages.Add("$s $g $t") }
  $f = Join-Path $dir 'x.bin'
  BeforeEach { $seen.Clear(); $stages.Clear(); $script:Cancel = @{ Requested = $false }; Remove-Item "$f*" -Force -ErrorAction SilentlyContinue }

  It 'brings the whole file, reports the progress and leaves no .part' {
    Receive-ToolboxFile "$base/ok" $f
    & $same $f | Should Be $true
    $stages[0] | Should Be 'download 0 3000000'
    $stages[-1] | Should Be 'download 3000000 3000000'
    $seen[0] | Should Match 'somov-toolbox/'
    Test-Path "$f.part" | Should Be $false
  }
  It 'goes on from the same byte after a lost connection' {
    Receive-ToolboxFile "$base/drop" $f -Pause 0
    & $same $f | Should Be $true
    $seen.Count | Should Be 3
    $seen[2] | Should Match 'bytes=\d{5,}- "v1"'
    @($stages | Where-Object { $_ -like 'retry*' }).Count | Should Be 2
  }
  It 'starts again when the server cannot continue' {
    Receive-ToolboxFile "$base/norange" $f -Pause 0
    & $same $f | Should Be $true
  }
  It 'a missing file is an error at once, not five tries' {
    { Receive-ToolboxFile "$base/missing" $f -Pause 0 } | Should Throw '404'
    $seen.Count | Should Be 1
  }
  It 'a dead line is given up after the tries, as "no internet"' {
    $e = $null; try { Receive-ToolboxFile "$base/dead" $f -Attempts 3 -Pause 0 } catch { $e = $_.Exception }
    $e.GetType().Name | Should Be 'WebException'
    $e.Response | Should BeNullOrEmpty
    Test-Path $f | Should Be $false
  }
  It 'a silent server does not hold it for ever' {
    $e = $null; try { Receive-ToolboxFile "$base/stall" $f -Attempts 1 -Pause 0 -Silence 1 } catch { $e = $_.Exception }
    $e.GetType().Name | Should Be 'WebException'
  }
  It 'Cancel stops a silent download quickly' {
    $script:Report = { param($s, $g, $t) if ($g -gt 0 -or $s -eq 'download') { $script:Cancel.Requested = $true } }
    $clock = [Diagnostics.Stopwatch]::StartNew(); $e = $null
    try { Receive-ToolboxFile "$base/stall" $f } catch { $e = $_.Exception }
    $e.GetType().Name | Should Be 'OperationCanceledException'
    $clock.Elapsed.TotalSeconds | Should BeLessThan 3
    Test-Path $f | Should Be $false
    $script:Report = { param($s, $g, $t) [void]$stages.Add("$s $g $t") }
  }
  It 'Cancel stops a fast download too' {
    $script:Report = { param($s, $g, $t) [void]$stages.Add("$s $g $t"); $script:Cancel.Requested = $true }
    $e = $null; try { Receive-ToolboxFile "$base/ok" $f } catch { $e = $_.Exception }
    $e.GetType().Name | Should Be 'OperationCanceledException'
    $stages.Count | Should Be 1
    Test-Path $f | Should Be $false
    $script:Report = { param($s, $g, $t) [void]$stages.Add("$s $g $t") }
  }
  It 'a file that cannot be written is an error at once' {
    { Receive-ToolboxFile "$base/ok" (Join-Path $dir 'no\such\x.bin') -Pause 0 } | Should Throw
    $seen.Count | Should Be 1
  }
  $script:Report = $null; $script:Cancel = $null
}

Describe 'Cancel in a batch' {
  It 'the current item is cancelled and the rest does not start' {
    $script:Cancel = @{ Requested = $false }
    Mock Save-ToolboxFile { $script:Cancel.Requested = $true; throw (New-Object OperationCanceledException) }
    Mock Start-Process { [pscustomobject]@{ ExitCode = 0 } }
    $one = @{ Item = [pscustomobject]@{ id = 'a'; kind = 'exe' }; File = [pscustomobject]@{ url = 'https://dl3.somov.org/a.exe'; name = 'a.exe' } }
    $r = Invoke-ToolboxBatch -Selections @($one, $one, $one) -Log { }
    $r.Cancelled | Should Be 3
    @($r.Failed).Count | Should Be 0
    Assert-MockCalled Start-Process -Times 0 -Exactly -Scope It
    $script:Cancel = $null
  }
}

Describe 'Format-ToolboxDownload' {
  It 'Russian' { $script:Lang = 'ru'; Format-ToolboxDownload (312MB) (555MB) (8MB) | Should Be '312 из 555 МБ · 56% · 8,0 МБ/с · осталось 31 с' }
  It 'English, minutes' { $script:Lang = 'en'; Format-ToolboxDownload (5MB) (555MB) (1.5MB) | Should Be '5.0 of 555 MB · 0% · 1.5 MB/s · 7 min left' }
  It 'unknown size and speed' { $script:Lang = 'en'; Format-ToolboxDownload (3MB) (-1) 0 | Should Be '3.0 MB' }
}

$listener.Stop(); $listener.Close(); $server.Dispose()
Remove-Item $dir -Recurse -Force
