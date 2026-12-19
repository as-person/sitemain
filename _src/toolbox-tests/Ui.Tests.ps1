# Pester 3.4 tests for the toolbox window. WPF needs STA: powershell.exe 5.1 runs STA by default.
# Run: powershell -NoProfile -Command "Invoke-Pester _src/toolbox-tests/Ui.Tests.ps1"
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $root 'toolbox\somov-toolbox.ps1')
$feed = Get-Content (Join-Path $root 'toolbox\items.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$model = { param([bool]$offline) @{ Feed = $feed; Offline = $offline; Os = '11'; Selection = (Select-ToolboxItems -Feed $feed -Os '11'); OsText = 'Windows 11 IoT Enterprise LTSC 24H2 · 26100.9974' } }

Describe 'Start-Toolbox elevation' {
  It 'without admin rights it restarts itself elevated' {
    Mock Test-IsAdmin { $false }
    Mock Start-Process { }
    Start-Toolbox
    Assert-MockCalled Start-Process -Times 1 -Scope It -ParameterFilter { $Verb -eq 'RunAs' -and "$ArgumentList" -like '*somov-toolbox.ps1*' }
  }
  It 'a cancelled UAC prompt ends quietly' {
    Mock Test-IsAdmin { $false }
    Mock Start-Process { throw 'The operation was canceled by the user' }
    { Start-Toolbox } | Should Not Throw
  }
}

Describe 'New-ToolboxWindow' {
  $w = New-ToolboxWindow -Model (& $model $false) -Lang 'ru'
  It 'is the somov Toolbox window' { $w.Title | Should Match 'somov Toolbox' }
  It 'lists Recommended, the 6 site categories and Advanced' {
    $list = $w.FindName('CategoryList')
    $list.Items.Count | Should Be 8
    $list.Items[0].Tag | Should Be 'recommended'
    $list.Items[7].Tag | Should Be 'advanced'
  }
  It 'opens on the first category, not on Advanced' { $w.FindName('CategoryList').SelectedIndex | Should Be 0 }
  It 'links to the Telegram channel' { $w.FindName('TelegramButton').Tag | Should Match 't.me/windows_by_somov' }
  It 'shows the Windows line' { $w.FindName('OsText').Text | Should Match '26100' }
  It 'online: no banner, Apply enabled' {
    $w.FindName('OfflineBanner').Visibility | Should Be 'Collapsed'
    $w.FindName('ApplyButton').IsEnabled | Should Be $true
  }
  It 'the first category starts with the recommended items' {
    ($w.FindName('ItemsHost').Children[0] | Out-String) -ne '' | Should Be $true
    (Get-ToolboxChecks $w | Where-Object { $_.Tag.Item.id -eq 'vcpp-runtimes' }) | Should Not BeNullOrEmpty
  }
  It 'browsers get one tick box per browser' {
    @(Get-ToolboxChecks $w | Where-Object { $_.Tag.Item.id -eq 'browsers' }).Count | Should Be 4
  }
}

Describe 'Offline' {
  $w = New-ToolboxWindow -Model (& $model $true) -Lang 'ru'
  It 'says the internet is needed and blocks Apply' {
    $w.FindName('OfflineBanner').Visibility | Should Be 'Visible'
    $w.FindName('OfflineText').Text | Should Match 'нужен интернет'
    $w.FindName('ApplyButton').IsEnabled | Should Be $false
    $w.FindName('RetryButton') | Should Not BeNullOrEmpty
  }
  It 'Check again with the internet back hides the banner and enables Apply' {
    Mock Get-ToolboxStartData { @{ Feed = $feed; Offline = $false } }
    @(Get-ToolboxChecks $w | Where-Object { $_.Tag.Item.id -eq 'winrar' })[0].IsChecked = $true
    $btn = $w.FindName('RetryButton')
    $btn.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
    $w.FindName('OfflineBanner').Visibility | Should Be 'Collapsed'
    $w.FindName('ApplyButton').IsEnabled | Should Be $true
    @(Get-TickedChecks).Tag.Item.id | Should Be 'winrar'   # the new list keeps what was ticked
  }
}

Describe 'Version and news' {
  $click = { param($b) $b.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }
  It 'both languages have news' { @($News.ru).Count | Should Be @($News.en).Count; @($News.ru).Count | Should BeGreaterThan 0 }
  It 'an ordinary start shows the version and no banner; the version opens and closes the news' {
    $w = New-ToolboxWindow -Model (& $model $false) -Lang 'ru'
    $w.FindName('VersionButton').Content | Should Be "Версия $ToolboxVersion"
    $w.FindName('NewsBanner').Visibility | Should Be 'Collapsed'
    & $click $w.FindName('VersionButton')
    $w.FindName('NewsBanner').Visibility | Should Be 'Visible'
    $w.FindName('NewsTitle').Text | Should Match 'Что нового'
    & $click $w.FindName('VersionButton')
    $w.FindName('NewsBanner').Visibility | Should Be 'Collapsed'
  }
  It 'after an update the banner is there until it is closed' {
    $m = & $model $false; $m.Updated = $true
    $w = New-ToolboxWindow -Model $m -Lang 'ru'
    $w.FindName('NewsBanner').Visibility | Should Be 'Visible'
    $w.FindName('NewsTitle').Text | Should Match 'обновлён'
    & $click $w.FindName('NewsClose')
    $w.FindName('NewsBanner').Visibility | Should Be 'Collapsed'
  }
}

Describe 'What is ticked (1.0.2)' {
  $w = New-ToolboxWindow -Model (& $model $false) -Lang 'ru'
  $box = { param($id) Get-ToolboxChecks $w | Where-Object { $_.Tag.Item.id -eq $id } }
  $clear = { foreach ($c in Get-ToolboxChecks $w) { $c.IsChecked = $false } }
  It 'ticks in different tabs are counted on the tabs, on the button and named' {
    & $clear
    @(& $box 'num-lock')[0].IsChecked = $true
    @(& $box 'winrar')[0].IsChecked = $true
    $TabCounts['tweaks'].Text | Should Be '1'
    $TabCounts['apps'].Text | Should Be '1'
    $TabCounts['privacy'].Text | Should Be ''
    $w.FindName('ApplyButton').Content | Should Match '\(2\)'
    $w.FindName('ProgressText').Text | Should Match 'Num Lock.*WinRAR'
    $w.FindName('ClearButton').Visibility | Should Be 'Visible'
  }
  It 'every item stands in one tab only (1.1.0)' {
    @(Get-ToolboxChecks $w | Group-Object { "$($_.Tag.Item.id)|$($_.Tag.Title)" } | Where-Object Count -gt 1).Count | Should Be 0
    & $clear
    @(& $box 'directx')[0].IsChecked = $true
    $TabCounts['recommended'].Text | Should Be '1'
    $TabCounts['drivers'].Text | Should Be ''
  }
  It 'two browsers are two ticks' {
    & $clear
    @(& $box 'browsers')[0].IsChecked = $true; @(& $box 'browsers')[1].IsChecked = $true
    @(Get-TickedChecks).Count | Should Be 2
  }
  It 'Clear all empties every tab' {
    $w.FindName('ClearButton').RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
    @(Get-TickedChecks).Count | Should Be 0
    $TabCounts['apps'].Text | Should Be ''
    $w.FindName('ClearButton').Visibility | Should Be 'Hidden'
    $w.FindName('ProgressText').Text | Should Be ''
  }
}
