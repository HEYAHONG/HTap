@echo off
setlocal DisableDelayedExpansion

rem htap.bat - Manage TAP-Windows adapters named htap0, htap1, ...
rem Run "htap.bat help" for usage.

set "HTAP_ROOT=%~dp0"
set "HTAP_NETKEY=HKLM\SYSTEM\CurrentControlSet\Control\Network\{4D36E972-E325-11CE-BFC1-08002BE10318}"
set "HTAP_RC=0"
set "HTAP_TMPDIR="

if "%~1"=="" goto :usage_error
if /i "%~1"=="help" goto :show_help
if /i "%~1"=="--help" goto :show_help
if /i "%~1"=="-h" goto :show_help
if "%~1"=="/?" goto :show_help
if /i "%~1"=="list" goto :cmd_list
if /i "%~1"=="add" goto :cmd_add
if /i "%~1"=="del" goto :cmd_del
if /i "%~1"=="delete" goto :cmd_del
if /i "%~1"=="remove" goto :cmd_del
goto :usage_error

:show_help
call :print_usage
goto :cleanup_exit

:usage_error
call :print_usage
set "HTAP_RC=1"
goto :cleanup_exit

:cmd_add
if not "%~3"=="" goto :usage_error
if "%~2"=="" goto :add_args_ok
call :normalize_name "%~2"
if errorlevel 1 goto :err_bad_name
:add_args_ok
call :ensure_admin
if errorlevel 1 goto :admin_error
call :resolve_tool
if errorlevel 1 goto :err_tool

if "%~2"=="" goto :add_auto_name
call :name_in_use "%HTAP_TARGET%"
if not errorlevel 1 goto :err_name_used
goto :add_name_ready

:add_auto_name
call :choose_name
if errorlevel 1 goto :err_no_name

:add_name_ready
call :make_temp_dir
if errorlevel 1 goto :err_temp
set "HTAP_BEFORE=%HTAP_TMPDIR%\before.txt"
set "HTAP_AFTER=%HTAP_TMPDIR%\after.txt"
set "HTAP_NEW_LIST=%HTAP_TMPDIR%\new.txt"
set "HTAP_INSTALL_LOG=%HTAP_TMPDIR%\install.log"
call :dump_tap_ids "%HTAP_BEFORE%"
if errorlevel 1 goto :err_enum

"%HTAP_TOOL%" install "%HTAP_INF%" "root\tap0901" > "%HTAP_INSTALL_LOG%" 2>&1
set "HTAP_INSTALL_RC=%errorlevel%"
if "%HTAP_INSTALL_RC%"=="0" goto :add_installed
if "%HTAP_INSTALL_RC%"=="1" goto :add_installed
goto :err_install

:add_installed
call :wait_for_new_tap
if errorlevel 3 goto :err_multiple_new_tap
if errorlevel 2 goto :err_unknown_after_install
if errorlevel 1 goto :err_no_new_tap

call :rename_new_tap
if errorlevel 1 goto :err_rename

echo [htap] Added TAP adapter: %HTAP_TARGET% (%HTAP_NEW_ID%)
if "%HTAP_INSTALL_RC%"=="1" echo [htap] NOTE: Windows reported that a reboot is required.
goto :cleanup_exit

:cmd_del
if "%~2"=="" goto :usage_error
if not "%~3"=="" goto :usage_error
call :normalize_name "%~2"
if errorlevel 1 goto :err_bad_name
call :ensure_admin
if errorlevel 1 goto :admin_error
call :resolve_tool
if errorlevel 1 goto :err_tool
call :make_temp_dir
if errorlevel 1 goto :err_temp

set "HTAP_LIST=%HTAP_TMPDIR%\list.txt"
call :dump_tap_ids "%HTAP_LIST%"
if errorlevel 1 goto :err_enum
set "HTAP_TARGET_ID="
for /f "usebackq delims=" %%I in ("%HTAP_LIST%") do call :match_tap_name "%%I" "%HTAP_TARGET%"
if not defined HTAP_TARGET_ID goto :err_not_found

"%HTAP_TOOL%" remove "@%HTAP_TARGET_ID%" > "%HTAP_TMPDIR%\remove.log" 2>&1
set "HTAP_REMOVE_RC=%errorlevel%"
if %HTAP_REMOVE_RC% GEQ 2 goto :err_remove

call :dump_tap_ids "%HTAP_LIST%"
if errorlevel 1 goto :err_enum
findstr /x /i /c:"%HTAP_TARGET_ID%" "%HTAP_LIST%" >nul 2>&1
if not errorlevel 1 goto :del_present

if "%HTAP_REMOVE_RC%"=="1" echo [htap] NOTE: Windows reported that a reboot is required.
echo [htap] Deleted TAP adapter: %HTAP_TARGET% (%HTAP_TARGET_ID%)
goto :cleanup_exit

:del_present
if "%HTAP_REMOVE_RC%"=="1" goto :del_pending
goto :err_remove_verify

:del_pending
echo [htap] NOTE: Windows accepted the removal but reported that a reboot is required.
echo [htap] Deleted TAP adapter: %HTAP_TARGET% (%HTAP_TARGET_ID%) - pending reboot
goto :cleanup_exit

:cmd_list
if not "%~2"=="" goto :usage_error
call :resolve_tool
if errorlevel 1 goto :err_tool
call :make_temp_dir
if errorlevel 1 goto :err_temp

set "HTAP_LIST=%HTAP_TMPDIR%\list.txt"
call :dump_tap_ids "%HTAP_LIST%"
if errorlevel 1 goto :err_enum
set "HTAP_COUNT=0"
echo NAME	INSTANCE_ID
for /f "usebackq delims=" %%I in ("%HTAP_LIST%") do call :print_adapter "%%I"
if "%HTAP_COUNT%"=="0" echo [htap] No TAP-Windows adapters found.
goto :cleanup_exit

:print_usage
echo Usage:
echo   htap.bat add [N]     Add a TAP adapter as htapN. With no N, use the first free index.
echo   htap.bat del NAME    Delete htapN. NAME can be named htapN or just the index N.
echo   htap.bat list        List all TAP-Windows adapters and their instance IDs.
echo   htap.bat help        Show this help.
echo.
echo Adding and deleting require Administrator privileges.
exit /b 0

:print_adapter
call :get_connection_name "%~1"
if not defined HTAP_CONN_NAME set "HTAP_CONN_NAME=(unnamed)"
call :is_canonical_htap_name "%HTAP_CONN_NAME%"
if errorlevel 1 goto :print_adapter_quoted
echo %HTAP_CONN_NAME%	%~1
goto :print_adapter_count
:print_adapter_quoted
echo "%HTAP_CONN_NAME%"	%~1
:print_adapter_count
set /a HTAP_COUNT+=1
exit /b 0

:ensure_admin
fltmc >nul 2>&1
if errorlevel 1 exit /b 1
exit /b 0

:resolve_tool
set "HTAP_ARCH=%PROCESSOR_ARCHITECTURE%"
if defined PROCESSOR_ARCHITEW6432 set "HTAP_ARCH=%PROCESSOR_ARCHITEW6432%"
if /i "%HTAP_ARCH%"=="AMD64" set "HTAP_ARCH=amd64"
if /i "%HTAP_ARCH%"=="ARM64" set "HTAP_ARCH=arm64"
if /i "%HTAP_ARCH%"=="x86" set "HTAP_ARCH=i386"
if /i "%HTAP_ARCH%"=="amd64" goto :resolve_tool_arch_ok
if /i "%HTAP_ARCH%"=="arm64" goto :resolve_tool_arch_ok
if /i "%HTAP_ARCH%"=="i386" goto :resolve_tool_arch_ok
goto :resolve_tool_bad_arch

:resolve_tool_arch_ok
set "HTAP_WINMAJOR="
for /f "tokens=4 delims=. " %%A in ('ver') do set "HTAP_WINMAJOR=%%A"
if not defined HTAP_WINMAJOR goto :resolve_tool_bad_version
if %HTAP_WINMAJOR% GEQ 10 goto :resolve_tool_win10
set "HTAP_TOOL=%HTAP_ROOT%dist.win7\%HTAP_ARCH%\tapinstall.exe"
set "HTAP_INF=%HTAP_ROOT%dist.win7\%HTAP_ARCH%\OemVista.inf"
goto :resolve_tool_check

:resolve_tool_win10
set "HTAP_TOOL=%HTAP_ROOT%dist.win10\%HTAP_ARCH%\devcon.exe"
set "HTAP_INF=%HTAP_ROOT%dist.win10\%HTAP_ARCH%\OemVista.inf"

:resolve_tool_check
if not exist "%HTAP_TOOL%" goto :resolve_tool_fail
if not exist "%HTAP_INF%" goto :resolve_tool_fail
exit /b 0

:resolve_tool_bad_arch
>&2 echo [htap] ERROR: Unsupported processor architecture: %HTAP_ARCH%
exit /b 1

:resolve_tool_bad_version
>&2 echo [htap] ERROR: Could not determine the Windows version.
exit /b 1

:resolve_tool_fail
>&2 echo [htap] ERROR: Required driver files are missing for this platform.
>&2 echo [htap]        Tool: %HTAP_TOOL%
>&2 echo [htap]        INF : %HTAP_INF%
exit /b 1

:normalize_name
set "HTAP_TARGET=%~1"
if /i "%HTAP_TARGET:~0,4%"=="htap" goto :normalize_check
call :is_decimal "%HTAP_TARGET%"
if errorlevel 1 exit /b 1
set "HTAP_TARGET=htap%HTAP_TARGET%"
:normalize_check
call :is_canonical_htap_name "%HTAP_TARGET%"
if errorlevel 1 exit /b 1
set "HTAP_TARGET=htap%HTAP_TARGET:~4%"
exit /b 0

:is_decimal
set "HTAP_DIGITS=%~1"
if not defined HTAP_DIGITS exit /b 1
for /f "delims=0123456789" %%A in ("0%HTAP_DIGITS%") do exit /b 1
exit /b 0

:is_canonical_htap_name
set "HTAP_NAME_TO_TEST=%~1"
if /i not "%HTAP_NAME_TO_TEST:~0,4%"=="htap" exit /b 1
set "HTAP_NAME_TO_TEST=%HTAP_NAME_TO_TEST:~4%"
if not defined HTAP_NAME_TO_TEST exit /b 1
for /f "delims=0123456789" %%A in ("0%HTAP_NAME_TO_TEST%") do exit /b 1
if "%HTAP_NAME_TO_TEST:~0,1%"=="0" if not "%HTAP_NAME_TO_TEST%"=="0" exit /b 1
exit /b 0

:choose_name
set /a HTAP_INDEX=0
:choose_name_loop
set "HTAP_TARGET=htap%HTAP_INDEX%"
call :name_in_use "%HTAP_TARGET%"
if errorlevel 1 goto :choose_name_found
set /a HTAP_INDEX+=1
goto :choose_name_loop
:choose_name_found
exit /b 0

:name_in_use
set "HTAP_NAME_HIT="
for /f "delims=" %%K in ('reg query "%HTAP_NETKEY%" 2^>nul ^| findstr /b /i /c:"HKEY_"') do call :check_key_name "%%K" "%~1"
if defined HTAP_NAME_HIT exit /b 0
exit /b 1

:check_key_name
if defined HTAP_NAME_HIT exit /b 0
set "HTAP_CHECK_NAME="
for /f "tokens=2*" %%A in ('reg query "%~1\Connection" /v Name 2^>nul ^| find "REG_SZ"') do set "HTAP_CHECK_NAME=%%B"
if not defined HTAP_CHECK_NAME exit /b 0
if /i "%HTAP_CHECK_NAME%"=="%~2" set "HTAP_NAME_HIT=1"
exit /b 0

:get_connection_name
set "HTAP_CONN_NAME="
set "HTAP_DRIVER="
set "HTAP_GUID="
for /f "tokens=2*" %%A in ('reg query "HKLM\SYSTEM\CurrentControlSet\Enum\%~1" /v Driver 2^>nul ^| find "REG_SZ"') do set "HTAP_DRIVER=%%B"
if not defined HTAP_DRIVER exit /b 1
for /f "tokens=2*" %%A in ('reg query "HKLM\SYSTEM\CurrentControlSet\Control\Class\%HTAP_DRIVER%" /v NetCfgInstanceId 2^>nul ^| find "REG_SZ"') do set "HTAP_GUID=%%B"
if not defined HTAP_GUID exit /b 1
for /f "tokens=2*" %%A in ('reg query "%HTAP_NETKEY%\%HTAP_GUID%\Connection" /v Name 2^>nul ^| find "REG_SZ"') do set "HTAP_CONN_NAME=%%B"
if not defined HTAP_CONN_NAME exit /b 1
exit /b 0

:match_tap_name
if defined HTAP_TARGET_ID exit /b 0
call :get_connection_name "%~1"
if /i "%HTAP_CONN_NAME%"=="%~2" set "HTAP_TARGET_ID=%~1"
exit /b 0

:make_temp_dir
if not defined TEMP goto :make_temp_dir_fail
set "HTAP_TMPDIR=%TEMP%\htap_%RANDOM%_%RANDOM%"
if exist "%HTAP_TMPDIR%" goto :make_temp_dir
mkdir "%HTAP_TMPDIR%" >nul 2>&1
if not exist "%HTAP_TMPDIR%" goto :make_temp_dir_fail
exit /b 0
:make_temp_dir_fail
set "HTAP_TMPDIR="
exit /b 1

:dump_tap_ids
set "HTAP_DUMP_FILE=%~1"
set "HTAP_DUMP_RAW=%HTAP_DUMP_FILE%.raw"
set "HTAP_DUMP_FILTERED=%HTAP_DUMP_FILE%.filtered"
set "HTAP_DUMP_ERR=%HTAP_DUMP_FILE%.err"
"%HTAP_TOOL%" find "*tap0901*" > "%HTAP_DUMP_RAW%" 2> "%HTAP_DUMP_ERR%"
set "HTAP_FIND_RC=%errorlevel%"
if not "%HTAP_FIND_RC%"=="0" goto :dump_tap_fail
findstr /b /i /c:"ROOT" "%HTAP_DUMP_RAW%" > "%HTAP_DUMP_FILTERED%"
> "%HTAP_DUMP_FILE%" (
    for /f "usebackq tokens=1 delims= " %%I in ("%HTAP_DUMP_FILTERED%") do echo %%I
)
del "%HTAP_DUMP_RAW%" >nul 2>&1
del "%HTAP_DUMP_FILTERED%" >nul 2>&1
del "%HTAP_DUMP_ERR%" >nul 2>&1
exit /b 0

:dump_tap_fail
>&2 echo [htap] ERROR: Failed to enumerate TAP adapters (tool exit code %HTAP_FIND_RC%).
if exist "%HTAP_DUMP_ERR%" type "%HTAP_DUMP_ERR%" >&2
> "%HTAP_DUMP_FILE%" type nul
del "%HTAP_DUMP_RAW%" >nul 2>&1
del "%HTAP_DUMP_ERR%" >nul 2>&1
exit /b 1

:collect_new_ids
call :dump_tap_ids "%HTAP_AFTER%"
if errorlevel 1 exit /b 1
> "%HTAP_NEW_LIST%" type nul
for /f "usebackq delims=" %%I in ("%HTAP_AFTER%") do call :collect_new_id "%%I"
exit /b 0

:collect_new_id
findstr /x /i /c:"%~1" "%HTAP_BEFORE%" >nul 2>&1
if not errorlevel 1 exit /b 0
>> "%HTAP_NEW_LIST%" echo %~1
exit /b 0

:wait_for_new_tap
set "HTAP_NEW_ID="
set /a HTAP_TRY=0
:wait_new_loop
call :collect_new_ids
if errorlevel 1 exit /b 2
set "HTAP_NEW_ID="
set /a HTAP_NEW_COUNT=0
for /f "usebackq delims=" %%I in ("%HTAP_NEW_LIST%") do call :take_new_id "%%I"
if %HTAP_NEW_COUNT% GTR 1 exit /b 3
if %HTAP_NEW_COUNT% EQU 1 exit /b 0
if %HTAP_TRY% GEQ 30 goto :wait_new_final
set /a HTAP_TRY+=1
call :sleep1
goto :wait_new_loop

:wait_new_final
call :sleep1
call :collect_new_ids
if errorlevel 1 exit /b 2
set "HTAP_NEW_ID="
set /a HTAP_NEW_COUNT=0
for /f "usebackq delims=" %%I in ("%HTAP_NEW_LIST%") do call :take_new_id "%%I"
if %HTAP_NEW_COUNT% GTR 1 exit /b 3
if %HTAP_NEW_COUNT% EQU 1 exit /b 0
exit /b 1

:take_new_id
set "HTAP_NEW_ID=%~1"
set /a HTAP_NEW_COUNT+=1
exit /b 0

:cleanup_new_instances
call :collect_new_ids
if errorlevel 1 exit /b 1
for /f "usebackq delims=" %%I in ("%HTAP_NEW_LIST%") do call :remove_new_instance "%%I"
call :collect_new_ids
if errorlevel 1 exit /b 1
set "HTAP_REMAINING_ID="
for /f "usebackq delims=" %%I in ("%HTAP_NEW_LIST%") do set "HTAP_REMAINING_ID=%%I"
if defined HTAP_REMAINING_ID exit /b 1
exit /b 0

:remove_new_instance
"%HTAP_TOOL%" remove "@%~1" >> "%HTAP_TMPDIR%\remove.log" 2>&1
exit /b 0

:rename_new_tap
set /a HTAP_TRY=0
:rename_new_loop
call :get_connection_name "%HTAP_NEW_ID%"
if not defined HTAP_CONN_NAME goto :rename_new_retry
netsh interface set interface name="%HTAP_CONN_NAME%" newname="%HTAP_TARGET%" >nul 2>&1
if errorlevel 1 goto :rename_new_retry
call :get_connection_name "%HTAP_NEW_ID%"
if /i "%HTAP_CONN_NAME%"=="%HTAP_TARGET%" exit /b 0
netsh interface show interface name="%HTAP_TARGET%" >nul 2>&1
if not errorlevel 1 exit /b 0
:rename_new_retry
if %HTAP_TRY% GEQ 30 exit /b 1
set /a HTAP_TRY+=1
call :sleep1
goto :rename_new_loop

:rollback_new_tap
if not defined HTAP_NEW_ID exit /b 0
if not defined HTAP_TOOL exit /b 0
set "HTAP_ROLLBACK_FILE=%HTAP_TMPDIR%\rollback.txt"
"%HTAP_TOOL%" remove "@%HTAP_NEW_ID%" > "%HTAP_TMPDIR%\rollback.log" 2>&1
set "HTAP_ROLLBACK_RC=%errorlevel%"
if "%HTAP_ROLLBACK_RC%"=="1" echo [htap] NOTE: Windows accepted removal of the unnamed adapter %HTAP_NEW_ID%, but reported that a reboot is required.
if "%HTAP_ROLLBACK_RC%"=="1" exit /b 0
call :dump_tap_ids "%HTAP_ROLLBACK_FILE%"
if errorlevel 1 exit /b 1
findstr /x /i /c:"%HTAP_NEW_ID%" "%HTAP_ROLLBACK_FILE%" >nul 2>&1
if not errorlevel 1 exit /b 1
exit /b 0

:sleep1
ping -n 2 127.0.0.1 >nul 2>&1
exit /b 0

:admin_error
>&2 echo [htap] ERROR: Administrator privileges are required. Run this from an elevated command prompt.
set "HTAP_RC=1"
goto :cleanup_exit

:err_tool
set "HTAP_RC=1"
goto :cleanup_exit

:err_bad_name
>&2 echo [htap] ERROR: Invalid adapter name "%HTAP_TARGET%". Use htapN or N, where N is 0 or a positive integer without leading zeros.
set "HTAP_RC=1"
goto :cleanup_exit

:err_name_used
>&2 echo [htap] ERROR: Adapter name %HTAP_TARGET% is already in use.
set "HTAP_RC=1"
goto :cleanup_exit

:err_no_name
>&2 echo [htap] ERROR: No free htapN name was found.
set "HTAP_RC=1"
goto :cleanup_exit

:err_temp
>&2 echo [htap] ERROR: Could not create a temporary directory.
set "HTAP_RC=1"
goto :cleanup_exit

:err_enum
set "HTAP_RC=1"
goto :cleanup_exit

:err_install
>&2 echo [htap] ERROR: Failed to add the TAP adapter.
if exist "%HTAP_INSTALL_LOG%" type "%HTAP_INSTALL_LOG%" >&2
call :cleanup_new_instances
if errorlevel 1 >&2 echo [htap] WARNING: The failed install left a TAP adapter behind or its state could not be verified. Check Device Manager.
set "HTAP_RC=1"
goto :cleanup_exit

:err_no_new_tap
>&2 echo [htap] ERROR: The adapter was installed but its device instance was not found.
call :cleanup_new_instances
if errorlevel 1 >&2 echo [htap] WARNING: Could not verify cleanup of the new TAP adapter. Check Device Manager.
if not errorlevel 1 >&2 echo [htap] WARNING: Check Device Manager to make sure no unnamed TAP adapter was left behind.
set "HTAP_RC=1"
goto :cleanup_exit

:err_unknown_after_install
>&2 echo [htap] ERROR: Failed to enumerate TAP adapters after installation.
call :cleanup_new_instances
if errorlevel 1 >&2 echo [htap] WARNING: The new TAP adapter may have been left behind. Check Device Manager.
set "HTAP_RC=1"
goto :cleanup_exit

:err_multiple_new_tap
>&2 echo [htap] ERROR: More than one new TAP adapter appeared after installation; refusing to remove them automatically.
set "HTAP_RC=1"
goto :cleanup_exit

:err_rename
>&2 echo [htap] ERROR: Failed to name the new adapter %HTAP_TARGET%.
call :rollback_new_tap
if errorlevel 1 >&2 echo [htap] WARNING: Could not remove the unnamed adapter %HTAP_NEW_ID%.
set "HTAP_RC=1"
goto :cleanup_exit

:err_not_found
>&2 echo [htap] ERROR: TAP adapter %HTAP_TARGET% was not found.
set "HTAP_RC=1"
goto :cleanup_exit

:err_remove
>&2 echo [htap] ERROR: Failed to delete TAP adapter %HTAP_TARGET% (%HTAP_TARGET_ID%).
if exist "%HTAP_TMPDIR%\remove.log" type "%HTAP_TMPDIR%\remove.log" >&2
set "HTAP_RC=1"
goto :cleanup_exit

:err_remove_verify
>&2 echo [htap] ERROR: TAP adapter %HTAP_TARGET% (%HTAP_TARGET_ID%) is still present after removal.
set "HTAP_RC=1"
goto :cleanup_exit

:cleanup_exit
if not defined HTAP_TMPDIR exit /b %HTAP_RC%
if exist "%HTAP_TMPDIR%" rd /s /q "%HTAP_TMPDIR%" >nul 2>&1
exit /b %HTAP_RC%
