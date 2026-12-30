@echo off
rem ============================================================================
rem  GSI FLASH & SERVICE TOOL (launcher)
rem  Flash GSI, manage A/B slots, back up /data, service partitions.
rem
rem  Repository: https://codeberg.org
rem  Mirror:     https://github.com (read-only)
rem  License:    MIT
rem ============================================================================
chcp 65001 >nul
title GSI Flash Tool 1.2.0

set "PS1=%~dp0gsi-tool.ps1"
set "PS_EXE=powershell.exe"
where pwsh.exe >nul 2>&1 && set "PS_EXE=pwsh.exe"

rem Prefer Windows Terminal (better resize, tabs, Unicode) if available.
where wt.exe >nul 2>&1
if not errorlevel 1 (
    wt.exe --size 120,40 %PS_EXE% -NoProfile -ExecutionPolicy Bypass -File "%PS1%" %*
    goto :check_rc
)

%PS_EXE% -NoProfile -ExecutionPolicy Bypass -File "%PS1%" %*

:check_rc
set "RC=%ERRORLEVEL%"
if %RC% neq 0 (
    echo.
    echo Exit code: %RC%
    pause
)
exit /b %RC%
