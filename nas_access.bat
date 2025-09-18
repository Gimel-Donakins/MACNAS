@echo off
setlocal

REM Configuration - Update these values
set NAS_SERVER_IP=your.nas.server.ip
set API_ENDPOINT=http://%NAS_SERVER_IP%:3000/api
set API_KEY=your_api_key_here

echo NAS Access Manager
echo ==================
echo.

:menu
echo 1. Grant Access (14 hours)
echo 2. Check Access Status
echo 3. Revoke Access
echo 4. Open NAS in File Explorer
echo 5. Map NAS as Network Drive
echo 6. Exit
echo.
set /p choice="Enter your choice (1-6): "

if "%choice%"=="1" goto grant_access
if "%choice%"=="2" goto check_status
if "%choice%"=="3" goto revoke_access
if "%choice%"=="4" goto open_nas
if "%choice%"=="5" goto map_drive
if "%choice%"=="6" goto exit

goto menu

:grant_access
echo.
echo Requesting access...
curl -X POST "%API_ENDPOINT%/grant-access" ^
     -H "Content-Type: application/json" ^
     -d "{\"apiKey\":\"%API_KEY%\"}" ^
     -w "\n"
echo.
echo Access request sent. You should now be able to access the NAS.
pause
goto menu

:check_status
echo.
echo Checking access status...
curl -X GET "%API_ENDPOINT%/status" -w "\n"
echo.
pause
goto menu

:revoke_access
echo.
echo Revoking access...
curl -X POST "%API_ENDPOINT%/revoke-access" ^
     -H "Content-Type: application/json" ^
     -d "{\"apiKey\":\"%API_KEY%\"}" ^
     -w "\n"
echo.
pause
goto menu

:open_nas
echo.
echo Opening NAS in File Explorer...
start explorer "\\%NAS_SERVER_IP%"
goto menu

:map_drive
echo.
echo Mapping NAS as network drive Z:...
net use Z: "\\%NAS_SERVER_IP%\NAS" /persistent:yes
if %errorlevel%==0 (
    echo Drive Z: mapped successfully!
    start explorer Z:
) else (
    echo Failed to map drive. Make sure you have access first.
)
pause
goto menu

:exit
echo.
echo Goodbye!
exit /b 0