Git for legacy Windows
======================

Git 2.46 for Windows XP, Server 2003 and Vista.

This is a fork of [Git for Windows](https://github.com/git-for-windows/git),
on the branch `legacy`, based on `v2.46.2.windows.2`. Upstream dropped
Windows XP after 2.10 and Vista after 2.37; this fork puts that support
back, and builds a package that brings an installed Git for Windows 2.10.0,
the last release that runs on those systems, up to date.

Tested on Windows XP SP3 (32-bit), where the package's smoke test passes
in full. On Server 2003 x64 everything this fork builds passes, but the
64-bit MSYS runtime of Git for Windows 2.10 is unreliable there, with or
without this package: now and then a pipe in a shell script delivers
nothing, which breaks the commands of Git that are shell scripts
(submodule, filter-branch, request-pull) at random. The 32-bit package on
the same system does not have the problem, and is the one to use there.
The 64-bit package passes in full on Vista x64.

## What you get

The package is a `.zip` holding an update for Git for Windows 2.10.0. It
replaces the native half of that install, `mingw32/` or `mingw64/`: `git.exe`
and everything it runs. The MSYS half (Git Bash, perl, OpenSSH, the Start
menu entries) stays as installed, because 2.10 is the last one whose MSYS
runtime works on Windows XP.

| Part | Version | Notes |
|---|---|---|
| Git | 2.46.2 | with git-gui, gitk, the perl commands, bash completion, HTML manual pages |
| OpenSSL | 3.5 (LTS) | static; TLS 1.3 on Windows XP, independent of what Windows offers |
| curl | 8.18.0 | static; the last release that builds for Windows XP |
| zlib, libiconv, expat, PCRE2 | 1.3.2, 1.19.1, 2.11.0, 10.49 | static |
| `curl.exe`, `openssl.exe` | as above | in place of the curl 7.50 and OpenSSL 1.0.2 programs of 2.10 |
| `git-credential-wincred.exe` | 2.46.2 | passwords in the Windows credential store |
| PuTTY | 0.85 | prebuilt `plink`, `pageant`, `puttygen`: an ssh client newer than OpenSSH 7.3 |
| GnuPG | 2.4.0 | prebuilt; the last release that loads on Windows XP and Server 2003 alike |

Not included, and not planned: the file system monitor (`core.fsmonitor`),
Git LFS and git-p4. There are no translations: Git speaks English only.

Installing, choosing the newer tools and checking the result are described
in [`vendor/README.txt`](vendor/README.txt), which is also in the package.
In short: unpack, run `install.bat` as an administrator, then
`sh git_legacy_test.sh` from Git Bash.

## What the fork changes in Git

- Reverts the upstream commits that removed Windows XP and Vista support,
  and sets the target back to Windows XP (`_WIN32_WINNT` 0x0501).
- `compat/win32/pthread.c`: condition variables emulated for Windows
  versions that have none of their own.
- `compat/mingw.c`: the functions that arrived with Vista (symbolic links,
  final path names, process attribute lists) are looked up at run time and
  done without when missing; `unsetenv()` is fixed for Windows XP.
- `compat/win32/lazyload.h`: loads system DLLs by full path where
  `LoadLibraryEx()` does not know the system-directory flag yet.
- `compat/win32/secure-crt.c`: the C runtime functions libcurl needs and
  the `msvcrt.dll` of Windows XP does not export.
- nedmalloc in place of mimalloc, which needs newer Windows; with
  `compat/win32/ned-strdup.c` so that the statically linked libraries
  allocate and free on the same heap.
- `http.c`: falls back on the CA bundle installed with Git when the
  configuration names none.
- The built-in file system monitor is not built: its Windows backend needs
  functions Windows XP does not have.
- `build_legacy.sh` and `vendor/`: the build and the package, below.

## Building

The build is a cross build from Linux. Nothing is built on Windows.

```sh
./build_legacy.sh x86 --package    # or x64
./build_legacy.sh --all            # both, one after the other, packaged
```

This downloads and builds the libraries (checksums are pinned in the
script), builds Git against them, builds the HTML documentation, and writes
`out/git-legacy-<version>-<arch>.zip`. Without `--package` it stops after
building Git. `--clean` removes one architecture's build products, or
both with `--all`.

It needs:

- MinGW-w64 toolchains for `i686-w64-mingw32` and `x86_64-w64-mingw32`,
  either on `PATH` or under `$MINGW_ROOT/i686/bin` and `$MINGW_ROOT/x64/bin`.
  Their C runtime has to be `msvcrt.dll`, not UCRT, which Windows XP
  does not have.
- `make`, `curl`, `perl`, `tclsh`, `sha256sum`.
- For `--package`: `asciidoc`, `zip` and `7z`.

Do not keep a `config.mak` in the tree: every setting is passed on the
command line, and the script refuses to run next to one.

### Layout

| Path | What |
|---|---|
| `build_legacy.sh` | the whole build |
| `vendor/` | what goes into the package without being built here: `install.bat`, `delete-list.txt` (files of 2.10 to remove), `use_new_tools.bat`, `git_legacy_test.sh`, `README.txt` |
| `zlib_build/`, `openssl_build/`, ... | downloads and per-architecture builds of the libraries (not in git) |
| `out/` | the staged installs and the `.zip` files (not in git) |

### Testing

`vendor/git_legacy_test.sh` is a smoke test for an installed package: some
75 checks of the commands and code paths this fork touches or replaces,
run in a scratch directory. It also runs on Linux against any git, where
the Windows-only checks skip, which is how it is checked before it goes to
a Windows machine. Git's own test suite (`t/`) has not been run on Windows
XP.

## Licence

Git is under the GNU General Public License, version 2: see
[COPYING](COPYING). The prebuilt programs in the package keep
their own licences.

---

What follows is the README of Git for Windows, as this fork found it.

Git for Windows
===============

[![Contributor Covenant](https://img.shields.io/badge/Contributor%20Covenant-2.1-4baaaa.svg)](CODE_OF_CONDUCT.md)
[![Open in Visual Studio Code](https://img.shields.io/static/v1?logo=visualstudiocode&label=&message=Open%20in%20Visual%20Studio%20Code&labelColor=2c2c32&color=007acc&logoColor=007acc)](https://open.vscode.dev/git-for-windows/git)
[![Build status](https://github.com/git-for-windows/git/workflows/CI/badge.svg)](https://github.com/git-for-windows/git/actions?query=branch%3Amain+event%3Apush)
[![Join the chat at https://gitter.im/git-for-windows/git](https://badges.gitter.im/Join%20Chat.svg)](https://gitter.im/git-for-windows/git?utm_source=badge&utm_medium=badge&utm_campaign=pr-badge&utm_content=badge)

This is [Git for Windows](http://git-for-windows.github.io/), the Windows port
of [Git](http://git-scm.com/).

The Git for Windows project is run using a [governance
model](http://git-for-windows.github.io/governance-model.html). If you
encounter problems, you can report them as [GitHub
issues](https://github.com/git-for-windows/git/issues), discuss them on Git
for Windows' [Google Group](http://groups.google.com/group/git-for-windows),
and [contribute bug
fixes](https://github.com/git-for-windows/git/wiki/How-to-participate).

To build Git for Windows, please either install [Git for Windows'
SDK](https://gitforwindows.org/#download-sdk), start its `git-bash.exe`, `cd`
to your Git worktree and run `make`, or open the Git worktree as a folder in
Visual Studio.

To verify that your build works, use one of the following methods:

- If you want to test the built executables within Git for Windows' SDK,
  prepend `<worktree>/bin-wrappers` to the `PATH`.
- Alternatively, run `make install` in the Git worktree.
- If you need to test this in a full installer, run `sdk build
  git-and-installer`.
- You can also "install" Git into an existing portable Git via `make install
  DESTDIR=<dir>` where `<dir>` refers to the top-level directory of the
  portable Git. In this instance, you will want to prepend that portable Git's
  `/cmd` directory to the `PATH`, or test by running that portable Git's
  `git-bash.exe` or `git-cmd.exe`.
- If you built using a recent Visual Studio, you can use the menu item
  `Build>Install git` (you will want to click on `Project>CMake Settings for
  Git` first, then click on `Edit JSON` and then point `installRoot` to the
  `mingw64` directory of an already-unpacked portable Git).

  As in the previous  bullet point, you will then prepend `/cmd` to the `PATH`
  or run using the portable Git's `git-bash.exe` or `git-cmd.exe`.
- If you want to run the built executables in-place, but in a CMD instead of
  inside a Bash, you can run a snippet like this in the `git-bash.exe` window
  where Git was built (ensure that the `EOF` line has no leading spaces), and
  then paste into the CMD window what was put in the clipboard:

  ```sh
  clip.exe <<EOF
  set GIT_EXEC_PATH=$(cygpath -aw .)
  set PATH=$(cygpath -awp ".:contrib/scalar:/mingw64/bin:/usr/bin:$PATH")
  set GIT_TEMPLATE_DIR=$(cygpath -aw templates/blt)
  set GITPERLLIB=$(cygpath -aw perl/build/lib)
  EOF
  ```
- If you want to run the built executables in-place, but outside of Git for
  Windows' SDK, and without an option to set/override any environment
  variables (e.g. in Visual Studio's debugger), you can call the Git executable
  by its absolute path and use the `--exec-path` option, like so:

  ```cmd
  C:\git-sdk-64\usr\src\git\git.exe --exec-path=C:\git-sdk-64\usr\src\git help
  ```

  Note: for this to work, you have to hard-link (or copy) the `.dll` files from
  the `/mingw64/bin` directory to the Git worktree, or add the `/mingw64/bin`
  directory to the `PATH` somehow or other.

To make sure that you are testing the correct binary, call `./git.exe version`
in the Git worktree, and then call `git version` in a directory/window where
you want to test Git, and verify that they refer to the same version (you may
even want to pass the command-line option `--build-options` to look at the
exact commit from which the Git version was built).

Git - fast, scalable, distributed revision control system
=========================================================

Git is a fast, scalable, distributed revision control system with an
unusually rich command set that provides both high-level operations
and full access to internals.

Git is an Open Source project covered by the GNU General Public
License version 2 (some parts of it are under different licenses,
compatible with the GPLv2). It was originally written by Linus
Torvalds with help of a group of hackers around the net.

Please read the file [INSTALL][] for installation instructions.

Many Git online resources are accessible from <https://git-scm.com/>
including full documentation and Git related tools.

See [Documentation/gittutorial.txt][] to get started, then see
[Documentation/giteveryday.txt][] for a useful minimum set of commands, and
`Documentation/git-<commandname>.txt` for documentation of each command.
If git has been correctly installed, then the tutorial can also be
read with `man gittutorial` or `git help tutorial`, and the
documentation of each command with `man git-<commandname>` or `git help
<commandname>`.

CVS users may also want to read [Documentation/gitcvs-migration.txt][]
(`man gitcvs-migration` or `git help cvs-migration` if git is
installed).

The user discussion and development of core Git take place on the Git
mailing list -- everyone is welcome to post bug reports, feature
requests, comments and patches to git@vger.kernel.org (read
[Documentation/SubmittingPatches][] for instructions on patch submission
and [Documentation/CodingGuidelines][]).

Those wishing to help with error message, usage and informational message
string translations (localization l10) should see [po/README.md][]
(a `po` file is a Portable Object file that holds the translations).

To subscribe to the list, send an email to <git+subscribe@vger.kernel.org>
(see https://subspace.kernel.org/subscribing.html for details). The mailing
list archives are available at <https://lore.kernel.org/git/>,
<https://marc.info/?l=git> and other archival sites.
The core git mailing list is plain text (no HTML!).

Issues which are security relevant should be disclosed privately to
the Git Security mailing list <git-security@googlegroups.com>.

The maintainer frequently sends the "What's cooking" reports that
list the current status of various development topics to the mailing
list.  The discussion following them give a good reference for
project status, development direction and remaining tasks.

The name "git" was given by Linus Torvalds when he wrote the very
first version. He described the tool as "the stupid content tracker"
and the name as (depending on your mood):

 - random three-letter combination that is pronounceable, and not
   actually used by any common UNIX command.  The fact that it is a
   mispronunciation of "get" may or may not be relevant.
 - stupid. contemptible and despicable. simple. Take your pick from the
   dictionary of slang.
 - "global information tracker": you're in a good mood, and it actually
   works for you. Angels sing, and a light suddenly fills the room.
 - "goddamn idiotic truckload of sh*t": when it breaks

[INSTALL]: INSTALL
[Documentation/gittutorial.txt]: Documentation/gittutorial.txt
[Documentation/giteveryday.txt]: Documentation/giteveryday.txt
[Documentation/gitcvs-migration.txt]: Documentation/gitcvs-migration.txt
[Documentation/SubmittingPatches]: Documentation/SubmittingPatches
[Documentation/CodingGuidelines]: Documentation/CodingGuidelines
[po/README.md]: po/README.md
