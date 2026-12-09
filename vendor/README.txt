Git for legacy Windows
======================

Git 2.46 for Windows XP, Server 2003 and Vista.

Git for Windows 2.10.0 is the last release that installs and runs on these
Windows versions. This package updates an installed copy of it: it replaces
the Git inside (git.exe and everything it runs) with a current one built
for Windows XP, and leaves the rest of the install -- Git Bash, perl, ssh,
the Start menu entries -- as it is.

    Source:  https://github.com/Alex313031/git-legacy


What you need
-------------

  - Windows XP SP3 or later (Server 2003, XP x64, Vista, and newer).
  - Git for Windows 2.10.0, installed. The package named x86 is for the
    32-bit install (it has a mingw32 directory), x64 for the 64-bit one
    (mingw64). Git-2.10.0-32-bit.exe and Git-2.10.0-64-bit.exe are at
        https://github.com/git-for-windows/git/releases/tag/v2.10.0.windows.1


Installing
----------

  1. Unpack the whole .zip somewhere.
  2. Close every Git Bash window and anything else that is using Git.
  3. Run install.bat, as an administrator. It finds Git under Program
     Files; if yours is elsewhere, give the directory:

         install.bat "D:\Tools\Git"

     It shows what it found and asks before it changes anything.
     install.bat /y does not ask.

There is no uninstall. To go back, install Git for Windows 2.10.0 again
over it.


What is in it
-------------

Built from source, for Windows XP, linked statically:

  Git           2.46.2 (the Git for Windows flavour), with git-gui, gitk,
                the commands written in perl (svn, send-email, ...), bash
                completion and the HTML manual pages
  TLS           OpenSSL 3.5, with TLS 1.3; the list of certificate
                authorities is Mozilla's, in mingw32\etc\ssl\certs
  HTTP          curl 8.18
  Also          zlib 1.3.1, libiconv 1.19, expat 2.11, PCRE2 10.49
  curl.exe,     the command-line programs of the same curl and OpenSSL, in
  openssl.exe   place of the old ones in mingw32\bin

Prebuilt, added next to it:

  PuTTY 0.85    plink.exe, pageant.exe, puttygen.exe in mingw32\bin:
                an ssh client newer than the OpenSSH 7.3 of 2.10
  GnuPG 2.4.0   in a directory of its own, gnupg: knows ed25519 keys,
                has an agent
  nano 9        usr\bin\nano.exe: an editor, in place of vim 7.4

(In the x64 package, read mingw64 for mingw32.)

Not in it: the file system monitor (core.fsmonitor), Git LFS, git-p4,
and translations -- Git speaks English only.


Choosing the newer tools
------------------------

After install.bat, Git still uses the ssh, the editor and the gpg that came
with 2.10: switching would change how things you may have set up behave
(your ssh keys, for one). The newer ones are there, but each is a choice.

Open use_new_tools.bat -- install.bat puts a copy in the Git directory --
in an editor. It has one section per tool, saying what changes and how to
undo it. Put "rem " in front of the ones you do not want, save, and run it.


Passwords for HTTPS
-------------------

To have Git remember the user name and password (or token) of an HTTPS
remote in the Windows credential store:

    git config --global credential.helper wincred

They are then kept under Control Panel, User Accounts, "Manage my network
passwords" (XP) or the Credential Manager (Vista and later).

The "Git Credential Manager" that the 2.10 installer offers needs a newer
.NET than Windows XP has. If Git complains about git-credential-manager,
that setting is in the system configuration; remove it with

    git config --system --unset credential.helper


Checking the install
--------------------

Open Git Bash in the directory the .zip was unpacked to and run

    sh git_legacy_test.sh

It runs about 75 checks in a scratch directory and prints ok, FAIL or skip
for each. Your repositories and your configuration are not touched, and it
removes what it creates, except a log of every check's output, whose name
it prints at the end. Useful options:

    --offline        skip the checks that need the network
    --gui            also start git-gui and gitk for a few seconds
    --daemon         also clone from a local git daemon
    --real-keyring   run the signing check in your own GnuPG keyring
                     (needed on Windows XP; see the top of the script)

sh git_legacy_test.sh --help lists them all.


Known limits
------------

  - Windows XP x64 and Server 2003 x64, with the 64-bit Git: the shell of
    Git for Windows 2.10 is unreliable there, with or without this
    package. Now and then a pipe in a shell script delivers nothing, so
    the commands of Git that are shell scripts (submodule, filter-branch,
    request-pull) and scripts of your own fail at random. git.exe itself
    is not affected. Use the 32-bit Git for Windows 2.10 and the x86
    package on these systems: they do not have the problem.
  - Symbolic links: Windows XP has none. A link in a repository is checked
    out as a small file holding the target's name.
  - ssh: the OpenSSH of 2.10 is from 2016. Servers that have dropped the
    algorithms it knows refuse it; use plink (use_new_tools.bat).
  - GnuPG on Windows XP, with a long user name: its agent may not start
    ("socket name ... is too long"). use_new_tools.bat says what to do.
  - curl.exe does HTTP(S), FTP(S) and IMAP(S) only.
  - openssl.exe has no configuration file by default. Commands that want
    one (req, ca) take it with -config; a sample is mingw32\ssl\openssl.cnf.
  - The manual pages of commands that 2.10 had and Git no longer has are
    left in place.


Licences
--------

Git is under the GNU General Public License, version 2; see COPYING in the
source. The licences of the other parts are in mingw32\share\licenses and,
for GnuPG, in gnupg\share\doc.
