@echo off
rem GitHub access one-click repair: pick a reachable edge IP and write it to hosts (needs UAC)
rem Usage: double-click, approve the UAC prompt, wait 10-40 seconds
setlocal
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File','%~dp0github_hosts_selfheal.ps1'"
timeout /t 3 >nul