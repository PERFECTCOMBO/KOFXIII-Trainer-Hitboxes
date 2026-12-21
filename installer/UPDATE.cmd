@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Update.ps1" %*
rem no pause when the game launched us with -Auto: nobody is there to press a key
if "%~1"=="" pause
