@echo off

setlocal EnableExtensions EnableDelayedExpansion

cd /d "%~dp0"

set "ENTRY_SCRIPT=%~dp0app.ps1"

set "INI_FILE=%~dp0config\powershell.ini"



rem ── Resolve PowerShell: [powershell] path= in powershell.ini (portable

rem    PS7) -> installed PS7 (known locations / registry / PATH) -> PS 5.1 ──

set "PS_EXE="

set "PS_INI="

if exist "%INI_FILE%" (

  set "IN_PS="

  for /f "usebackq tokens=1,* delims==" %%A in ("%INI_FILE%") do (

    set "TOK=%%A"

    set "TOK=!TOK: =!"

    if /i "!TOK!"=="[powershell]" set "IN_PS=1"

    if defined IN_PS if /i not "!TOK!"=="[powershell]" if "!TOK:~0,1!"=="[" set "IN_PS="

    if defined IN_PS if /i "!TOK!"=="path" if not defined PS_INI set "PS_INI=%%B"

  )

)

if defined PS_INI set "PS_INI=!PS_INI:"=!"

:psini_trim

if not defined PS_INI goto psini_done

if "!PS_INI:~0,1!"==" " (set "PS_INI=!PS_INI:~1!" & goto psini_trim)

:psini_done

if defined PS_INI (

  for /f "tokens=1 delims=;" %%V in ("!PS_INI!") do set "PS_INI=%%V"

  if exist "!PS_INI!" (

    if /i "!PS_INI:~-4!"==".exe" (set "PS_EXE=!PS_INI!") else (set "PS_EXE=!PS_INI!\pwsh.exe")

  )

)

if not defined PS_EXE if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "PS_EXE=%ProgramFiles%\PowerShell\7\pwsh.exe"

if not defined PS_EXE if exist "%LOCALAPPDATA%\Microsoft\PowerShell\7\pwsh.exe" set "PS_EXE=%LOCALAPPDATA%\Microsoft\PowerShell\7\pwsh.exe"

if not defined PS_EXE (

  for /f "tokens=2,* delims= " %%A in ('reg query "HKLM\SOFTWARE\Microsoft\PowerShellCore\PowerShell\7" /v InstallLocation 2^>nul') do if not defined PS_EXE if exist "%%B\pwsh.exe" set "PS_EXE=%%B\pwsh.exe"

)

if not defined PS_EXE (

  for /f "delims=" %%I in ('where pwsh 2^>nul') do if not defined PS_EXE set "PS_EXE=%%I"

)

if not defined PS_EXE set "PS_EXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"

"%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -File "%ENTRY_SCRIPT%" %*

exit /b %ERRORLEVEL%

