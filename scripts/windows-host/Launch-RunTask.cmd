@echo off
setlocal EnableExtensions EnableDelayedExpansion
REM Shortcuts-like launcher for Invoke-RunTask.ps1
REM Usage:
REM   Launch-RunTask.cmd
REM   Launch-RunTask.cmd demo
REM   Launch-RunTask.cmd Local json-demo
REM   Launch-RunTask.cmd Phone demo
REM   Launch-RunTask.cmd HostRun sh "echo hello"
REM
REM Optional env (Phone / HostRun):
REM   ASHELL_TARGET, ASHELL_HOST, ASHELL_PORT, ASHELL_TOKEN
REM   ASHELL_CERT, ASHELL_CLIENT_CERT, ASHELL_CLIENT_KEY, ASHELL_CWD, ASHELL_RAW=1

set "SCRIPT_DIR=%~dp0"
set "PS1=%SCRIPT_DIR%Invoke-RunTask.ps1"

if not exist "%PS1%" (
  echo Launch-RunTask: Invoke-RunTask.ps1 not found at "%PS1%" 1>&2
  exit /b 2
)

set "TARGET=%ASHELL_TARGET%"
if "%TARGET%"=="" set "TARGET=Local"

set "TASK="
set "REST="

if "%~1"=="" goto :build_args

REM First arg may be Target (Local|Phone|HostRun|Host) or a task name.
set "ARG1=%~1"
if /I "%ARG1%"=="Local" goto :explicit_target
if /I "%ARG1%"=="Phone" goto :explicit_target
if /I "%ARG1%"=="HostRun" goto :explicit_target
if /I "%ARG1%"=="Host" goto :explicit_target

set "TASK=%ARG1%"
shift
goto :collect_rest

:explicit_target
set "TARGET=%ARG1%"
shift
if "%~1"=="" goto :build_args
set "TASK=%~1"
shift

:collect_rest
:rest_loop
if "%~1"=="" goto :build_args
if defined REST (
  set "REST=!REST! %1"
) else (
  set "REST=%1"
)
shift
goto :rest_loop

:build_args
if "%TASK%"=="" set "TASK=demo"

set "EXTRA="
if /I not "%TARGET%"=="Local" (
  if defined ASHELL_HOST set "EXTRA=!EXTRA! -HostAddress !ASHELL_HOST!"
  if defined ASHELL_PORT set "EXTRA=!EXTRA! -Port !ASHELL_PORT!"
  if defined ASHELL_TOKEN set "EXTRA=!EXTRA! -Token !ASHELL_TOKEN!"
  if defined ASHELL_CWD set "EXTRA=!EXTRA! -Cwd !ASHELL_CWD!"
  if /I "!ASHELL_RAW!"=="1" set "EXTRA=!EXTRA! -Raw"
)

if /I "%TARGET%"=="Phone" (
  if defined ASHELL_CERT set "EXTRA=!EXTRA! -CertPath !ASHELL_CERT!"
  if defined ASHELL_CLIENT_CERT set "EXTRA=!EXTRA! -ClientCert !ASHELL_CLIENT_CERT!"
  if defined ASHELL_CLIENT_KEY set "EXTRA=!EXTRA! -ClientKey !ASHELL_CLIENT_KEY!"
)

if defined REST (
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%PS1%" -Target %TARGET% %TASK% %REST% %EXTRA%
) else (
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%PS1%" -Target %TARGET% %TASK% %EXTRA%
)
set "EC=!ERRORLEVEL!"
endlocal & exit /b %EC%
