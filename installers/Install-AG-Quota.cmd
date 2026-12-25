@echo off
setlocal EnableExtensions
chcp 65001 >nul 2>&1
title AG - Quota - Indicateur Antigravity (Windows)

echo.
echo ==============================================
echo    AG - Quota - Installation autonome
echo    Windows System Tray (sans Git / GitHub)
echo ==============================================
echo.

set "EXIT_CODE=0"
set "TMP_SCRIPT="
set "SCRIPT_TO_RUN="
set "LOCAL_SETUP=%~dp0..\setup-quota.ps1"
if defined AG_QUOTA_SETUP_URL (
    set "SETUP_URL=%AG_QUOTA_SETUP_URL%"
) else (
    set "SETUP_URL=https://raw.githubusercontent.com/goulvant/Ranx-AG-Skills/main/setup-quota.ps1"
)

where powershell.exe >nul 2>&1
if errorlevel 1 (
    echo [X] PowerShell est introuvable dans le PATH.
    set "EXIT_CODE=1"
    goto :done
)

if not defined AG_QUOTA_FORCE_REMOTE (
    if exist "%LOCAL_SETUP%" (
        echo [OK] Utilisation du script local : "%LOCAL_SETUP%"
        set "SCRIPT_TO_RUN=%LOCAL_SETUP%"
        goto :run_setup
    )
)

set "TMP_SCRIPT=%TEMP%\ag-quota-setup-%RANDOM%-%RANDOM%.ps1"
echo [..] Telechargement de l'assistant AG - Quota depuis GitHub...

where curl.exe >nul 2>&1
if not errorlevel 1 (
    curl.exe -fsSL "%SETUP_URL%" -o "%TMP_SCRIPT%"
    if not errorlevel 1 goto :verify_download
)

echo [!] curl indisponible ou echec reseau, tentative via PowerShell...
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$ProgressPreference='SilentlyContinue'; try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}; Invoke-WebRequest -UseBasicParsing -Uri $env:SETUP_URL -OutFile $env:TMP_SCRIPT"
if errorlevel 1 (
    echo [X] Echec du telechargement depuis : %SETUP_URL%
    echo     Verifiez votre connexion Internet ou votre proxy d'entreprise.
    set "EXIT_CODE=1"
    goto :cleanup
)

:verify_download
if not exist "%TMP_SCRIPT%" (
    echo [X] Le fichier telecharge est introuvable.
    set "EXIT_CODE=1"
    goto :cleanup
)
for %%I in ("%TMP_SCRIPT%") do set "FILE_SIZE=%%~zI"
if "%FILE_SIZE%"=="" set "FILE_SIZE=0"
if %FILE_SIZE% LEQ 0 (
    echo [X] Le fichier telecharge semble invalide ou vide : %FILE_SIZE% octets.
    set "EXIT_CODE=1"
    goto :cleanup
)
set "SCRIPT_TO_RUN=%TMP_SCRIPT%"

:run_setup
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_TO_RUN%" %*
set "EXIT_CODE=%ERRORLEVEL%"

:cleanup
if defined TMP_SCRIPT (
    if exist "%TMP_SCRIPT%" del /f /q "%TMP_SCRIPT%" >nul 2>&1
)

:done
echo.
if "%EXIT_CODE%"=="0" (
    echo [OK] Assistant AG - Quota termine avec succes.
) else (
    echo [X] Assistant AG - Quota termine avec le code d'erreur %EXIT_CODE%.
)
if not "%AG_SKILLS_NO_PAUSE%"=="1" (
    echo.
    echo Appuyez sur une touche pour fermer cette fenetre...
    pause >nul
)
endlocal & exit /b %EXIT_CODE%
