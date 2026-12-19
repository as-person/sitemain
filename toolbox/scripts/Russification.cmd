@echo off
rem somov Toolbox: the Russian language for Windows. No restart here: the toolbox offers it when everything is done
echo Installing the Russian language. It takes several minutes, please wait...
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference = 'Stop'; try { Install-Language -Language ru-RU -CopyToSettings -ExcludeFeatures | Out-Null; Set-SystemPreferredUILanguage -Language ru-RU; exit 0 } catch { Write-Host $_; exit 1 }"
exit /b %errorlevel%
