@echo off
call "%~dp0Claude-Toolkit.cmd" Run
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" pause
exit /b %RC%
