@echo off
rem Copyright (c) 2026 Alex313031
rem
rem Updates an installed Git for Windows 2.10 -- the last release that runs
rem on Windows XP and Vista -- with the Git built from this repository.
rem
rem Only the native part is replaced: the mingw32 (or mingw64) directory,
rem which holds git.exe and what it runs. The MSYS side -- bash, perl, ssh,
rem the launchers in cmd\ and bin\ -- stays as installed, with two additions:
rem nano.exe in usr\bin, and GnuPG 2.4 in a gnupg directory of its own.
rem
rem   install.bat [/y] [directory Git is installed in]
rem
rem   /y    Do not ask before changing anything.
rem
rem Without a directory, the usual places under Program Files are tried.
rem
rem What it does, in order:
rem   1. deletes the files named in delete-list.txt, which 2.10 installed
rem      and which would otherwise shadow the new git.exe;
rem   2. copies the mingw32 (or mingw64) directory next to this file over
rem      the installed one, what is in usr into the installed usr, and
rem      the gnupg directory and use_new_tools.bat next to them.
rem
rem Git goes on using the ssh, editor and gpg of 2.10 afterwards. The newer
rem ones this package brings are switched on with use_new_tools.bat.
rem
rem There is no uninstall. To go back, install Git for Windows 2.10 again.
rem
rem Written for cmd.exe as it is in Windows XP: no blocks in parentheses
rem around paths (Program Files (x86) would end them early), xcopy and not
rem robocopy.

setlocal enableextensions

set "SRC=%~dp0"
set "ASSUME_YES=0"
set "DEST="

:parse_args
if "%~1"=="" goto args_done
if /i "%~1"=="/y" set "ASSUME_YES=1"& shift & goto parse_args
if /i "%~1"=="/?" goto usage
if not "%DEST%"=="" goto usage
set "DEST=%~1"
shift
goto parse_args
:args_done

rem Which architecture this package is.
set "PFX="
if exist "%SRC%mingw32\bin\git.exe" set "PFX=mingw32"
if exist "%SRC%mingw64\bin\git.exe" set "PFX=mingw64"
if "%PFX%"=="" goto no_payload
if not exist "%SRC%delete-list.txt" goto no_payload
if not exist "%SRC%usr\bin\nano.exe" goto no_payload
if not exist "%SRC%gnupg\bin\gpg.exe" goto no_payload
if not exist "%SRC%use_new_tools.bat" goto no_payload

rem Where Git is installed, unless it was given.
if not "%DEST%"=="" goto have_dest
if exist "%ProgramFiles%\Git\%PFX%\bin\git.exe" set "DEST=%ProgramFiles%\Git"
if not "%DEST%"=="" goto have_dest
rem These two are only set on 64-bit Windows. Unset, they would expand to
rem nothing and leave \Git, on whatever drive is current.
if defined ProgramFiles(x86) if exist "%ProgramFiles(x86)%\Git\%PFX%\bin\git.exe" set "DEST=%ProgramFiles(x86)%\Git"
if not "%DEST%"=="" goto have_dest
if defined ProgramW6432 if exist "%ProgramW6432%\Git\%PFX%\bin\git.exe" set "DEST=%ProgramW6432%\Git"
if not "%DEST%"=="" goto have_dest
echo No Git install with a %PFX% directory was found under Program Files.
echo Give the directory Git is installed in:
echo   install.bat "C:\path\to\Git"
goto fail

:have_dest
rem Drop a trailing backslash, so the paths built below have one each.
if "%DEST:~-1%"=="\" set "DEST=%DEST:~0,-1%"

if not exist "%DEST%\%PFX%\bin\git.exe" goto bad_dest
if not exist "%DEST%\usr\bin\msys-2.0.dll" goto bad_dest

rem Can this user write there? Not without elevation on Vista and later,
rem and not as a limited user on XP.
echo.>"%DEST%\%PFX%\install-write-test.tmp" 2>nul
if not exist "%DEST%\%PFX%\install-write-test.tmp" goto no_access
del /f /q "%DEST%\%PFX%\install-write-test.tmp" >nul 2>&1

echo Git install:   "%DEST%"
echo Installed:
"%DEST%\%PFX%\bin\git.exe" --version
echo.
echo This replaces the contents of "%DEST%\%PFX%"
echo with the Git in this package, adds nano to "%DEST%\usr\bin"
echo and GnuPG 2.4 as "%DEST%\gnupg".
echo There is no uninstall; to go back, install Git for Windows 2.10 again.
echo.
echo Close every Git Bash window and anything else that is using Git first.
echo.
if "%ASSUME_YES%"=="1" goto confirmed
set "ANSWER="
set /p "ANSWER=Continue? [y/N] "
if /i "%ANSWER%"=="y" goto confirmed
if /i "%ANSWER%"=="yes" goto confirmed
echo Nothing was changed.
goto fail

:confirmed
rem A git.exe that is running cannot be replaced. Find out now, before
rem anything is deleted, by opening it for writing.
copy /b "%DEST%\%PFX%\bin\git.exe"+,, "%DEST%\%PFX%\bin\git.exe" >nul 2>&1
if errorlevel 1 goto in_use

echo Removing files the new Git replaces...
for /f "usebackq eol=# delims=" %%F in ("%SRC%delete-list.txt") do call :remove "%DEST%\%PFX%\%%F"

echo Copying the new files...
xcopy "%SRC%%PFX%" "%DEST%\%PFX%" /e /i /y /q /r /h
if errorlevel 1 goto copy_failed
xcopy "%SRC%usr" "%DEST%\usr" /e /i /y /q /r /h
if errorlevel 1 goto copy_failed
xcopy "%SRC%gnupg" "%DEST%\gnupg" /e /i /y /q /r /h
if errorlevel 1 goto copy_failed
copy /y "%SRC%use_new_tools.bat" "%DEST%\use_new_tools.bat" >nul
if errorlevel 1 goto copy_failed

echo.
echo Now installed:
"%DEST%\%PFX%\bin\git.exe" --version
if errorlevel 1 goto run_failed
echo.
echo Git still uses the ssh, editor and gpg that came with 2.10. The newer
echo ones in this package -- PuTTY's plink, nano, GnuPG 2.4 -- are installed
echo but not switched on. To choose which of them Git should use, open
echo   "%DEST%\use_new_tools.bat"
echo in an editor, follow the notes in it, and run it.
echo.
echo To check the result, open Git Bash in this directory and run:
echo   sh git_legacy_test.sh
echo.
echo Done.
endlocal
exit /b 0

:remove
if exist "%~1" del /f /q "%~1"
if exist "%~1" echo   could not remove "%~1"
goto :eof

:usage
echo Usage: install.bat [/y] [directory Git is installed in]
goto fail

:no_payload
echo The mingw32 or mingw64 directory, usr, gnupg and delete-list.txt have
echo to be next to install.bat. Unpack the whole .zip and run it from there.
goto fail

:bad_dest
echo "%DEST%"
echo is not a Git for Windows install with a %PFX% directory.
echo This package is for the %PFX% flavour of Git for Windows 2.10.
goto fail

:no_access
echo Cannot write to "%DEST%\%PFX%".
echo Run install.bat from an administrator's command prompt.
goto fail

:in_use
echo "%DEST%\%PFX%\bin\git.exe" is in use.
echo Close everything that is running Git and try again.
echo Nothing was changed.
goto fail

:copy_failed
echo.
echo Copying failed, and the install is now incomplete. Close anything
echo that is using Git and run install.bat again.
goto fail

:run_failed
echo.
echo The new git.exe did not start.
goto fail

:fail
endlocal
exit /b 1
