@echo off
rem somov Toolbox launcher: unpack the zip anywhere and double-click this file.
rem The toolbox asks for administrator rights, installs itself into C:\ProgramData\somov\Toolbox
rem and puts a "somov Toolbox" shortcut on the desktop.
powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0somov-toolbox.ps1"
