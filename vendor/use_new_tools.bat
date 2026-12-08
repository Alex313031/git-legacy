@echo off
rem Copyright (c) 2026 Alex313031
rem
rem Tells Git to use the newer tools that install.bat put next to it, in
rem place of the ones from Git for Windows 2.10. Nothing is switched over
rem by install.bat itself: each of these changes how something you may
rem already have set up behaves, so each is a choice.
rem
rem How to use it: open this file in an editor, put "rem " in front of the
rem "call :set" line of every tool you do NOT want, save, and run it.
rem
rem   use_new_tools.bat [directory Git is installed in]
rem
rem Without a directory it uses the Git it sits in, then the one on PATH,
rem then the usual places under Program Files.
rem
rem The settings go into your own Git configuration (git config --global),
rem so they apply to every repository of this user and to nobody else's.
rem Running it again is harmless. To undo one, use the command given with
rem it below.
rem
rem Written for cmd.exe as it is in Windows XP.

setlocal enableextensions

set "GITDIR=%~1"
if not "%GITDIR%"=="" goto have_dir
rem Next to this file, when it is run from inside the Git directory.
if exist "%~dp0cmd\git.exe" set "GITDIR=%~dp0"
if not "%GITDIR%"=="" goto have_dir
rem The git.exe on PATH is the one in Git's cmd directory: one level up.
for %%I in (git.exe) do set "ONPATH=%%~dp$PATH:I"
if not "%ONPATH%"=="" if exist "%ONPATH%..\usr\bin\msys-2.0.dll" set "GITDIR=%ONPATH%..\"
if not "%GITDIR%"=="" goto have_dir
if exist "%ProgramFiles%\Git\cmd\git.exe" set "GITDIR=%ProgramFiles%\Git"
if not "%GITDIR%"=="" goto have_dir
rem These two are only set on 64-bit Windows.
if defined ProgramFiles(x86) if exist "%ProgramFiles(x86)%\Git\cmd\git.exe" set "GITDIR=%ProgramFiles(x86)%\Git"
if not "%GITDIR%"=="" goto have_dir
if defined ProgramW6432 if exist "%ProgramW6432%\Git\cmd\git.exe" set "GITDIR=%ProgramW6432%\Git"
if not "%GITDIR%"=="" goto have_dir
echo Git was not found. Give the directory it is installed in:
echo   use_new_tools.bat "C:\path\to\Git"
goto fail

:have_dir
rem Make it a full path without a trailing backslash or "..".
for %%I in ("%GITDIR%\.") do set "GITDIR=%%~fI"
if "%GITDIR:~-1%"=="\" set "GITDIR=%GITDIR:~0,-1%"

set "GIT=%GITDIR%\cmd\git.exe"
if not exist "%GIT%" goto bad_dir
rem Git wants forward slashes in the paths it is configured with.
set "GITDIR_FWD=%GITDIR:\=/%"

echo Git: "%GITDIR%"
echo.
set "FAILED=0"


rem ===========================================================================
rem  SSH: PuTTY's plink, in place of OpenSSH 7.3
rem ===========================================================================
rem
rem  What it is for: git@host:... and ssh:// remotes. The ssh.exe that came
rem  with 2.10 is from 2016 and cannot be updated on Windows XP; plink is
rem  current. Switch when a server refuses the old one, or when you want to
rem  keep your keys in Pageant.
rem
rem  What changes for you: plink does not read ~/.ssh. Your keys, your
rem  ~/.ssh/config and the host keys you accepted are not seen.
rem    - Convert a key with puttygen.exe (Conversions - Import key, then
rem      Save private key), and load the .ppk into pageant.exe.
rem    - The first connection to each server asks you to accept its host
rem      key. Do that once from a console window:  plink git@github.com
rem  plink.exe, pageant.exe and puttygen.exe are in mingw32\bin (mingw64\bin).
rem
rem  Undo:  git config --global --unset core.sshCommand
rem
call :set core.sshCommand plink


rem ===========================================================================
rem  Editor: nano, in place of vim 7.4
rem ===========================================================================
rem
rem  What it is for: commit messages, git rebase -i, git config -e, and
rem  anything else Git opens an editor for.
rem
rem  What changes for you: the editor Git starts is nano 9 (usr\bin\nano.exe),
rem  which works both in Git Bash and in a cmd.exe window. vim is still
rem  installed and can still be run by name.
rem
rem  Undo:  git config --global --unset core.editor
rem
call :set core.editor nano


rem ===========================================================================
rem  Signing: GnuPG 2.4, in place of gpg 1.4
rem ===========================================================================
rem
rem  What it is for: git commit -S, git tag -s, and verifying signatures.
rem  The gpg that came with 2.10 knows RSA and DSA keys only. GnuPG 2.4 also
rem  knows ed25519 and the other elliptic curve keys, has an agent that
rem  remembers the passphrase, and asks for it in a small window.
rem
rem  What changes for you: GnuPG 2.4 keeps its keys in %APPDATA%\gnupg, not
rem  in ~/.gnupg, so it starts out with none. To carry the old ones over,
rem  in Git Bash:
rem      gpg --export-secret-keys -o keys.gpg
rem      "C:/Program Files/Git/gnupg/bin/gpg.exe" --import keys.gpg
rem  (with the path Git is installed in), and delete keys.gpg afterwards.
rem
rem  On Windows XP, with a user name longer than about 15 characters, its
rem  agent may refuse to start ("socket name ... is too long"): the path
rem  under Local Settings\Application Data gets too long for two sockets it
rem  does not need. If so, create the file gpg-agent.conf in the directory
rem  gnupg under Application Data, with these two lines in it:
rem      extra-socket none
rem      browser-socket none
rem
rem  Undo:  git config --global --unset gpg.program
rem
call :set gpg.program "%GITDIR_FWD%/gnupg/bin/gpg.exe"


rem ===========================================================================

echo.
if "%FAILED%"=="1" goto some_failed
echo Done. What is set now:
"%GIT%" config --global --get-regexp "^(core\.sshcommand|core\.editor|gpg\.program)$"
endlocal
exit /b 0

rem :set name value -- sets one value in the user's configuration.
:set
"%GIT%" config --global %1 %2
if errorlevel 1 goto set_failed
echo   set %~1 = %~2
goto :eof
:set_failed
echo   FAILED to set %~1
set "FAILED=1"
goto :eof

:bad_dir
echo "%GITDIR%"
echo is not a Git for Windows install: there is no cmd\git.exe in it.
goto fail

:some_failed
echo Not everything could be set; see above.
goto fail

:fail
endlocal
exit /b 1
