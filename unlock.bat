@echo off
setlocal
set "script=%~dp0scripts\unlock-device.ps1"
if not "%~1"=="" goto arguments
:menu
cls
echo =====================================================
echo       Android device tools / vivo-iQOO unlock guide
echo =====================================================
echo.
echo  1. Inspect device and Android-reported lock state
echo  2. Back up firmware partitions (requires root)
echo  3. List verified unlock profiles (offline)
echo  4. Unlock using an exact verified profile
echo  5. Check ADB and fastboot connections
echo  6. Requirements and help
echo  7. Experimental other vivo/iQOO model (same bootloader only)
echo  0. Exit
echo.
echo Inspection supports Android devices with working ADB.
echo Unlocking is NOT universal. Unknown bootloaders are refused.
echo.
choice /C 12345670 /N /M "Choose an option: "
if errorlevel 8 goto done
if errorlevel 7 goto experimental
if errorlevel 6 goto help
if errorlevel 5 goto connections
if errorlevel 4 goto unlock
if errorlevel 3 goto profiles
if errorlevel 2 goto backup
if errorlevel 1 goto inspect
goto done
:inspect
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "%script%"
goto result
:backup
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "%script%" -Backup
goto result
:profiles
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "%script%" -ListProfiles
goto result
:unlock
echo.
echo This requires existing root and an exact reviewed firmware profile.
echo The PowerShell script makes verified backups and asks for confirmation.
echo It may erase data or leave the phone unable to boot.
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "%script%" -Unlock
goto result
:experimental
echo Experimental mode is NOT verified for other models and may cause boot failure.
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "%script%" -Unlock -ExperimentalSharedBootloader
goto result
:connections
where adb.exe >nul 2>&1
if errorlevel 1 (echo ADB not found. Install Android Platform-Tools and add it to PATH.) else (adb devices -l)
where fastboot.exe >nul 2>&1
if errorlevel 1 (echo Fastboot not found on PATH.) else (fastboot devices)
echo.
echo ADB: enable USB debugging and authorize this computer.
echo Fastboot uses a separate USB driver. No reboot is performed here.
pause
goto menu
:help
echo.
echo Install official Android Platform-Tools and compatible USB drivers.
echo Enable USB debugging and authorize this PC for inspection.
echo Backup/unlock needs existing root and at least 50 percent battery.
echo Only the reviewed I2217 build currently has an unlock profile.
echo Unlock reboots automatically only after the write is verified.
echo No generic manufacturer unlock or relock is provided.
echo Read README.md and profiles\README.md for compatibility details.
echo.
echo CLI: unlock.bat -Serial YOUR_SERIAL -Backup
echo CLI: unlock.bat -ListProfiles
echo.
echo RemoteSigned is requested only for this PowerShell process.
echo User and system execution policies are not changed.
echo Organization policy or Internet-marked unsigned files may still block execution.
pause
goto menu
:result
set "result=%errorlevel%"
echo.
if not "%result%"=="0" echo Operation stopped with an error. Read the message above.
pause
goto menu
:arguments
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "%script%" %*
set "result=%errorlevel%"
exit /b %result%
:done
exit /b 0
