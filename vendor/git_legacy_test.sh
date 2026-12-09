#!/bin/sh
# Copyright (c) 2026 Alex313031
#
# Smoke test for Git for legacy Windows: runs the commands and code paths
# this fork changes, or replaces in a Git for Windows 2.10 install, and says
# which work and which do not.
#
# Run it from Git Bash, after install.bat:
#
#   sh git_legacy_test.sh [options]
#
#   --offline     Skip the tests that need the network.
#   --gui         Also start git-gui and gitk. Their windows open for a few
#                 seconds and close by themselves.
#   --daemon      Also serve a clone from a local git daemon. Windows may ask
#                 whether to let git-daemon through the firewall.
#   --real-keyring
#                 Run the signing test in your own GnuPG keyring instead of
#                 a scratch one: a throwaway key is added to it, used, and
#                 deleted again. Needed on Windows XP, where GnuPG's agent
#                 cannot serve a keyring outside the default place (the
#                 path of its sockets gets too long).
#   --keep        Keep the scratch directory when done.
#   --git PATH    Test this git instead of the one on PATH.
#   --gpg PATH    Sign with this gpg (2.1 or later) instead of the GnuPG
#                 that install.bat puts next to mingw32.
#   -v            Show each test's output, not only that of failures.
#   -h, --help    This text.
#
# Unless --real-keyring is given (see there), it changes nothing outside a
# scratch directory under the temp directory:
# every repository it makes is in there, HOME points into it for the
# duration, so the user's own .gitconfig is neither read nor written, and
# credential helpers that would store anything are switched off. The scratch
# directory is removed at the end. One test does reach outside it: the one
# of git-credential-wincred keeps a made-up password for a made-up host
# (git-legacy-test.invalid) in the Windows credential store for a moment,
# and removes it again.
#
# Each test prints one line: ok, FAIL or skip. A test is skipped when what it
# needs is not there (the network, perl, a Windows-only file), which is not a
# failure. The exit status is 0 when nothing failed. The output of every
# test is in the log named at the end, which is kept whether or not
# something failed.
#
# Written for the bash 4.3 of Git for Windows 2.10. It also runs on Linux,
# against any git, where the Windows-only tests skip.

TEST_VERSION="1.6"

OFFLINE=0
WITH_GUI=0
WITH_DAEMON=0
KEEP=0
REAL_KEYRING=0
VERBOSE=0
GIT_BIN=""
GPG_BIN=""

usage() {
  sed -n '2,/^$/p' "$0" | sed -e 's/^# \{0,1\}//' -e '/^Copyright/d'
}

while [ $# -gt 0 ]; do
  case "$1" in
    --offline) OFFLINE=1 ;;
    --gui) WITH_GUI=1 ;;
    --daemon) WITH_DAEMON=1 ;;
    --keep) KEEP=1 ;;
    --real-keyring) REAL_KEYRING=1 ;;
    --git) shift; GIT_BIN="$1" ;;
    --gpg) shift; GPG_BIN="$1" ;;
    -v) VERBOSE=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

if [ -n "$GIT_BIN" ]; then
  [ -x "$GIT_BIN" ] || { echo "not an executable: $GIT_BIN" >&2; exit 2; }
  PATH="$(cd "$(dirname "$GIT_BIN")" && pwd):$PATH"
  export PATH
fi
command -v git > /dev/null 2>&1 || { echo "no git on PATH" >&2; exit 2; }

case "$(uname -s)" in
  MINGW*|MSYS*) ON_WINDOWS=1 ;;
  *) ON_WINDOWS=0 ;;
esac

# The version this fork is based on. On another git only the one test of
# the version fails.
WANT_VERSION='2\.46\.'

# --- scratch directory and isolation ---------------------------------------

SCRATCH=$(mktemp -d "${TMPDIR:-/tmp}/git-legacy-test.XXXXXX") \
  || { echo "cannot create a scratch directory" >&2; exit 2; }
LOG="${TMPDIR:-/tmp}/git-legacy-test-$$.log"
: > "$LOG" || { echo "cannot write $LOG" >&2; exit 2; }

cleanup() {
  if [ -n "$DAEMON_PID" ]; then
    kill "$DAEMON_PID" > /dev/null 2>&1
  fi
  # A gpg-agent started by the signing test keeps its directory open.
  if [ -n "$GPGCONF_BIN" ] && [ -d "$SCRATCH/gnupghome" ]; then
    GNUPGHOME="$SCRATCH/gnupghome" "$GPGCONF_BIN" --kill all > /dev/null 2>&1
  fi
  if [ "$KEEP" -eq 0 ]; then
    cd / && rm -rf "$SCRATCH"
  fi
}
DAEMON_PID=""
GPGCONF_BIN=""
trap cleanup EXIT
trap 'exit 130' INT TERM

mkdir -p "$SCRATCH/home" "$SCRATCH/work"
HOME="$SCRATCH/home"
export HOME
# Nothing of the caller's Git environment may leak into the tests.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY \
  GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_CONFIG GIT_CONFIG_GLOBAL \
  GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL \
  GIT_EDITOR GIT_SEQUENCE_EDITOR GIT_PAGER GIT_SSH GIT_SSH_COMMAND \
  GIT_EXEC_PATH GIT_TEMPLATE_DIR
# Never wait for somebody to type a password.
GIT_TERMINAL_PROMPT=0
GIT_ASKPASS=true
SSH_ASKPASS=true
GCM_INTERACTIVE=never
export GIT_TERMINAL_PROMPT GIT_ASKPASS SSH_ASKPASS GCM_INTERACTIVE

# The system configuration stays in effect on purpose: it is part of the
# install being tested. What the tests depend on is set here, where it
# overrides it.
git config --global user.name "Legacy Tester"
git config --global user.email "tester@example.invalid"
git config --global init.defaultBranch main
git config --global core.autocrlf false
git config --global core.fsmonitor false
git config --global commit.gpgSign false
git config --global tag.gpgSign false
git config --global gc.auto 0
git config --global advice.detachedHead false
git config --global protocol.file.allow always
# An empty value clears the helpers the system configuration names, so that
# no test can write to the Windows credential store.
git config --global credential.helper ""

EXEC_PATH=$(git --exec-path 2> /dev/null)
# The mingw32 (or mingw64) directory of the install.
GIT_PREFIX_DIR=$(cd "$EXEC_PATH/../.." 2> /dev/null && pwd)

# The gpg to sign with: the one given, or the one the package installs next
# to the mingw32 directory. Not the gpg on PATH, which in a 2.10 install is
# 1.4 and cannot do what the test asks.
if [ -z "$GPG_BIN" ] && [ -x "$GIT_PREFIX_DIR/../gnupg/bin/gpg.exe" ]; then
  GPG_BIN="$(cd "$GIT_PREFIX_DIR/../gnupg/bin" && pwd)/gpg.exe"
fi
if [ -n "$GPG_BIN" ]; then
  GPGCONF_BIN="$(dirname "$GPG_BIN")/gpgconf"
  [ -x "$GPGCONF_BIN" ] || GPGCONF_BIN="$GPGCONF_BIN.exe"
  [ -x "$GPGCONF_BIN" ] || GPGCONF_BIN=""
fi

# --- helpers ----------------------------------------------------------------

N_OK=0
N_FAIL=0
N_SKIP=0
FAILED=""
SKIP=77

if command -v timeout > /dev/null 2>&1; then
  tmo() { timeout "$@"; }
else
  tmo() { shift; "$@"; }
fi

# run <name> <function>: runs the function in a subshell, in a directory of
# its own, with errors fatal. 0 is ok, 77 is skip, anything else is FAIL.
run() {
  name="$1"
  fn="$2"
  dir="$SCRATCH/work/$fn"
  out="$SCRATCH/$fn.out"
  mkdir -p "$dir"
  (
    cd "$dir" || exit 1
    set -e
    # A failure anywhere in a pipeline counts, where the shell can tell.
    if [ -n "$BASH_VERSION" ]; then set -o pipefail; fi
    "$fn"
  ) > "$out" 2>&1 < /dev/null
  rc=$?
  {
    echo "=== $name [$fn] -> $rc"
    cat "$out"
    echo
  } >> "$LOG"
  if [ "$rc" -eq 0 ]; then
    N_OK=$((N_OK + 1)); verdict="ok  "
  elif [ "$rc" -eq "$SKIP" ]; then
    N_SKIP=$((N_SKIP + 1)); verdict="skip"
  else
    N_FAIL=$((N_FAIL + 1)); verdict="FAIL"
    FAILED="$FAILED
  $name"
  fi
  if [ "$rc" -eq "$SKIP" ]; then
    printf '  %s  %s  (%s)\n' "$verdict" "$name" "$(tail -n 1 "$out")"
  else
    printf '  %s  %s\n' "$verdict" "$name"
  fi
  if [ "$VERBOSE" -eq 1 ] || { [ "$rc" -ne 0 ] && [ "$rc" -ne "$SKIP" ]; }; then
    sed -e 's/^/        | /' "$out" | tail -n 25
  fi
}

section() {
  printf '\n%s\n' "$1"
}

# skip <reason>: the last line a skipped test prints is shown as the reason.
skip() {
  echo "$*"
  exit "$SKIP"
}

need_windows() {
  [ "$ON_WINDOWS" -eq 1 ] || skip "Windows only"
}

need_network() {
  [ "$OFFLINE" -eq 0 ] || skip "--offline"
}

need_cmd() {
  command -v "$1" > /dev/null 2>&1 || skip "no $1"
}

# has <pattern>: true when standard input has a line matching. It reads all
# of its input, unlike grep -q, so the writer never gets a broken pipe.
has() {
  grep -c -e "$1" > /dev/null
}

# winpath <path>: the path as a Windows program wants it.
winpath() {
  if command -v cygpath > /dev/null 2>&1; then
    cygpath -m "$1"
  else
    echo "$1"
  fi
}

absent() {
  if [ -e "$1" ]; then
    echo "should not exist: $1"
    return 1
  fi
}

present() {
  if [ ! -e "$1" ]; then
    echo "missing: $1"
    return 1
  fi
}

# says_usage <command...>: the program starts and prints its usage text. That
# is all that can be asked of a program whose real work needs a server.
says_usage() {
  "$@" > usage.out 2>&1 || true
  cat usage.out
  grep -i -c -e 'usage' usage.out > /dev/null
}

# mkrepo <dir>: a repository with three commits on main.
mkrepo() {
  git init -q "$1"
  (
    cd "$1"
    echo "alpha foo1" > a.txt
    echo "beta" > b.txt
    mkdir sub
    echo "gamma foo22" > sub/c.txt
    git add .
    git commit -q -m "first"
    echo "alpha two" >> a.txt
    git commit -q -a -m "second"
    echo "delta" > d.txt
    git add d.txt
    git commit -q -m "third"
  )
}

# --- the install ------------------------------------------------------------

t_version() {
  git --version
  git --version | has "git version $WANT_VERSION"
}

t_build_options() {
  git version --build-options
}

t_exec_path() {
  echo "exec path: $EXEC_PATH"
  present "$EXEC_PATH"
  present "$EXEC_PATH/git-sh-setup"
  present "$EXEC_PATH/git-submodule"
}

t_new_programs() {
  need_windows
  for f in git.exe git-remote-https.exe git-remote-http.exe git-http-fetch.exe \
      git-http-push.exe git-imap-send.exe git-daemon.exe git-http-backend.exe \
      scalar.exe headless-git.exe; do
    present "$EXEC_PATH/$f"
  done
  present "$GIT_PREFIX_DIR/bin/git-upload-pack.exe"
  present "$GIT_PREFIX_DIR/bin/git-receive-pack.exe"
}

t_no_stale_files() {
  need_windows
  # What install.bat should have removed: 2.10 programs and scripts that
  # would be found before, or instead of, the new git.exe's built-ins.
  for f in git-add.exe git-rebase git-stash git-bisect git-difftool \
      git-add--interactive git-upload-pack.exe git-fast-import.exe \
      git-credential-store.exe libcurl-4.dll libeay32.dll; do
    absent "$EXEC_PATH/$f"
  done
  # And the libraries of the curl and openssl programs of 2.10.
  for f in libcurl-4.dll libeay32.dll ssleay32.dll libssh2-1.dll; do
    absent "$GIT_PREFIX_DIR/bin/$f"
  done
}

t_html_docs() {
  # "git help <command>" opens these on Windows. switch and restore are
  # commands 2.10 did not have: their pages are there only if the
  # documentation is this version's.
  d="$GIT_PREFIX_DIR/share/doc/git-doc"
  [ -d "$d" ] || skip "no HTML documentation in this install"
  echo "html path: $(git --html-path)"
  present "$d/git-switch.html"
  present "$d/git-restore.html"
  present "$d/git.html"
  has 'git-switch' < "$d/git-switch.html"
}

t_ca_bundle() {
  need_windows
  present "$GIT_PREFIX_DIR/etc/ssl/certs/ca-bundle.crt"
  grep -c -e 'BEGIN CERTIFICATE' "$GIT_PREFIX_DIR/etc/ssl/certs/ca-bundle.crt"
  echo "http.sslCAInfo: $(git config --show-origin --get http.sslcainfo || echo '(not set)')"
}

t_shortcut_icon() {
  need_windows
  present "$GIT_PREFIX_DIR/share/git/git-for-windows.ico"
}

t_completion() {
  f="$GIT_PREFIX_DIR/share/git/completion/git-completion.bash"
  [ -f "$f" ] || skip "no completion script in this install"
  need_cmd bash
  # In a bash of its own: this script may be running as "sh", where bash
  # turns off the syntax the completion script is written in.
  cat > load.sh <<'EOF'
. "$1/git-completion.bash"
. "$1/git-prompt.sh"
declare -F _git_restore || exit 1
declare -F _git_switch || exit 1
declare -F __git_ps1 || exit 1
EOF
  echo "bash $(bash -c 'echo $BASH_VERSION')"
  POSIXLY_CORRECT= ; unset POSIXLY_CORRECT
  bash +o posix load.sh "$GIT_PREFIX_DIR/share/git/completion"
}

# --- everyday commands ------------------------------------------------------

t_init_commit() {
  mkrepo r
  cd r
  [ "$(git rev-list --count HEAD)" = 3 ]
  git status --short
  git log --oneline
  git diff HEAD~1 HEAD --stat
  git show --stat HEAD > /dev/null
  git fsck --strict
}

t_switch_restore() {
  mkrepo r
  cd r
  git switch -c topic
  echo "scribble" >> a.txt
  git restore a.txt
  [ -z "$(git status --porcelain)" ]
  echo "staged" >> b.txt
  git add b.txt
  git restore --staged b.txt
  git status --porcelain | has '^ M b.txt'
  git restore --source=HEAD~2 a.txt
  [ "$(cat a.txt)" = "alpha foo1" ]
  git switch main
  git switch --detach HEAD~1
}

t_stash() {
  # A shell script in 2.10; if that script were still found, it would fail
  # against this git.
  mkrepo r
  cd r
  echo "work in progress" >> a.txt
  echo "untracked" > new.txt
  git stash push -u -m "wip"
  [ -z "$(git status --porcelain)" ]
  git stash list | has 'wip'
  git stash pop
  git status --porcelain | has 'a.txt'
  present new.txt
}

t_merge() {
  mkrepo r
  cd r
  git switch -q -c side HEAD~1
  echo "side" > side.txt
  git add side.txt
  git commit -q -m "side"
  git switch -q main
  git merge --no-edit side
  present side.txt
  [ "$(git rev-list --count --merges HEAD)" = 1 ]
}

t_merge_conflict() {
  mkrepo r
  cd r
  git switch -q -c side HEAD~2
  echo "conflicting" >> a.txt
  git commit -q -a -m "side change"
  if git merge main; then
    echo "the merge should have stopped on a conflict"
    return 1
  fi
  git status --porcelain | has '^UU a.txt'
  git merge --abort
  [ -z "$(git status --porcelain)" ]
}

t_merge_strategies() {
  # resolve and octopus are still shell scripts (git-merge-resolve,
  # git-merge-octopus), run through sh.
  mkrepo r
  cd r
  for b in one two; do
    git switch -q -c "$b" main
    echo "$b" > "$b.txt"
    git add "$b.txt"
    git commit -q -m "$b"
  done
  git switch -q main
  git merge --no-edit -s resolve one
  git switch -q -c oct HEAD~1
  git merge --no-edit one two
  present one.txt
  present two.txt
}

t_rebase() {
  mkrepo r
  cd r
  git switch -q -c topic HEAD~2
  echo "topic" > t.txt
  git add t.txt
  git commit -q -m "topic"
  git rebase main
  [ "$(git rev-list --count HEAD)" = 4 ]
}

t_rebase_interactive() {
  mkrepo r
  cd r
  # The todo list is edited by a command, run through the shell.
  GIT_SEQUENCE_EDITOR="sed -i -e '2s/^pick/squash/'" GIT_EDITOR=true \
    git rebase -i HEAD~2
  [ "$(git rev-list --count HEAD)" = 2 ]
}

t_cherry_pick_revert() {
  mkrepo r
  cd r
  git switch -q -c other HEAD~1
  git cherry-pick main
  present d.txt
  git revert --no-edit HEAD
  absent d.txt
}

t_tag_describe() {
  mkrepo r
  cd r
  git tag -a v1.0 -m "release" HEAD~1
  git tag light
  [ "$(git describe)" != "" ]
  git describe | has '^v1.0-1-g'
  git tag -l | has 'light'
}

t_bisect() {
  # A shell script in 2.10, built in now.
  mkrepo r
  cd r
  git bisect start HEAD HEAD~2
  git bisect run sh -c '! test -e d.txt'
  git bisect log | has 'first bad commit'
  git bisect reset
}

t_worktree() {
  mkrepo r
  cd r
  git worktree add -q ../wt -b wt-branch
  git worktree list | has 'wt-branch'
  ( cd ../wt && git status --short && git rev-parse --show-toplevel )
  git worktree remove ../wt
  absent ../wt
}

t_add_patch() {
  # Was perl (git-add--interactive) in 2.10, built in now.
  mkrepo r
  cd r
  echo "patched" >> a.txt
  printf 'y\n' > answers
  git add -p a.txt < answers
  git diff --cached --name-only | has 'a.txt'
}

t_difftool() {
  # Was perl in 2.10, built in now; runs the tool through the shell.
  mkrepo r
  cd r
  git difftool --no-prompt --extcmd=echo HEAD~1 HEAD > out.txt
  cat out.txt
  has 'd.txt' < out.txt
  git difftool --tool-help > /dev/null
  git mergetool --tool-help > /dev/null
}

t_blame_log() {
  mkrepo r
  cd r
  git blame a.txt
  git log --graph --stat --format=fuller > /dev/null
  git log -S"delta" --oneline | has 'third'
  git shortlog -s HEAD | has 'Legacy Tester'
  git reflog | has 'commit'
  git rev-parse --show-toplevel
}

t_clean_reset_mv_rm() {
  mkrepo r
  cd r
  echo junk > junk.txt
  git clean -f
  absent junk.txt
  git mv b.txt renamed.txt
  git rm -q d.txt
  git commit -q -m "moved"
  git reset -q --hard HEAD~1
  present b.txt
  present d.txt
}

t_notes_apply_am() {
  mkrepo r
  cd r
  git notes add -m "a note" HEAD
  git log -1 --format=%N | has 'a note'
  git format-patch -1 -o ../patches > /dev/null
  git switch -q -c target HEAD~1
  git am ../patches/*.patch
  present d.txt
  git diff main target --exit-code
  git reset -q --hard HEAD~1
  git diff HEAD main > ../d.patch
  git apply --check ../d.patch
  git apply ../d.patch
  present d.txt
}

# --- grep and regular expressions -------------------------------------------

t_grep() {
  mkrepo r
  cd r
  git grep -n foo | has 'a.txt:1:'
  git grep --threads=4 -c alpha | has 'a.txt:2'
  git grep -E 'foo[0-9]+' | has 'sub/c.txt'
  git grep -F 'foo22' -- sub | has 'gamma'
}

t_grep_function() {
  mkrepo r
  cd r
  printf 'int f(void)\n{\n\tint x;\n\n\n\n\n\treturn x;\n}\n' > f.c
  git add f.c
  git grep -p 'return x' -- f.c | has 'int f(void)'
}

t_grep_perl() {
  # PCRE2.
  mkrepo r
  cd r
  git grep -P 'foo\d{2}\b' | has 'sub/c.txt'
  git grep -P '(?<=alpha )two' | has 'a.txt'
  git log --perl-regexp --grep='^s\w+d$' --oneline | has 'second'
}

# --- packs, threads and maintenance -----------------------------------------

# A repository with enough objects to give several threads something to do.
mkbigrepo() {
  git init -q "$1"
  (
    cd "$1"
    i=1
    while [ "$i" -le 150 ]; do
      echo "file $i line one" > "f$i.txt"
      echo "file $i line two $((i * 7))" >> "f$i.txt"
      i=$((i + 1))
    done
    git add .
    git commit -q -m "many files"
    i=1
    while [ "$i" -le 150 ]; do
      echo "changed $i" >> "f$i.txt"
      i=$((i + 3))
    done
    git commit -q -a -m "changes"
  )
}

t_gc_threads() {
  # pack-objects and index-pack with threads: the condition variable
  # emulation this fork brings back for Windows XP.
  mkbigrepo r
  cd r
  git -c pack.threads=4 repack -a -d -f
  git -c pack.threads=4 gc --prune=now
  git count-objects -v
  [ "$(git count-objects -v | sed -n 's/^count: //p')" = 0 ]
  for p in .git/objects/pack/*.pack; do
    git verify-pack "$p"
    git -c pack.threads=4 index-pack --threads=4 -o ../again.idx "$p"
  done
  git fsck --full --strict
}

t_parallel_checkout() {
  # Checkout through several git checkout--worker processes, each one
  # started with redirected pipes.
  mkbigrepo r
  git -c checkout.workers=4 -c checkout.thresholdForParallelism=10 \
    clone -q r copy
  [ "$(ls copy | grep -c .)" = 150 ]
  ( cd copy && git status --porcelain && [ -z "$(git status --porcelain)" ] )
}

t_maintenance() {
  mkbigrepo r
  cd r
  git repack -a -d -q
  git commit-graph write --reachable
  git multi-pack-index write
  git maintenance run --task=gc --task=commit-graph
  git pack-refs --all
  git prune
  git fsck
}

t_bundle_archive() {
  mkrepo r
  cd r
  git bundle create ../r.bundle --all
  git bundle verify ../r.bundle
  git clone -q ../r.bundle ../from-bundle
  [ "$(git -C ../from-bundle rev-list --count HEAD)" = 3 ]
  git archive --format=tar -o ../r.tar HEAD
  tar tf ../r.tar | has 'sub/c.txt'
  git archive --format=zip -o ../r.zip HEAD
  [ -s ../r.zip ]
  git archive --format=tar.gz -o ../r.tar.gz HEAD
  [ -s ../r.tar.gz ]
}

t_fast_export_import() {
  mkrepo r
  git init -q copy
  git -C r fast-export --all > stream
  git -C copy fast-import --quiet < stream
  [ "$(git -C r rev-parse main)" = "$(git -C copy rev-parse main)" ]
}

t_request_pull() {
  # A shell script.
  mkrepo r
  git clone -q --bare r hub.git
  git -C r request-pull HEAD~1 "$PWD/hub.git" main > pull.txt
  cat pull.txt
  has 'are available in the Git repository at' < pull.txt
}

t_filter_branch() {
  # A shell script, with git-sh-setup.
  mkrepo r
  cd r
  FILTER_BRANCH_SQUELCH_WARNING=1 git filter-branch -f \
    --msg-filter 'sed -e "s/^/filtered: /"' HEAD
  git log -1 --format=%s | has '^filtered: third'
}

# --- local transport --------------------------------------------------------

t_clone_local() {
  # Starts git-upload-pack through the shell. With a 2.10 git-upload-pack
  # left in libexec\git-core, this is the test that fails.
  mkrepo r
  git clone -q r copy
  [ "$(git -C copy rev-list --count HEAD)" = 3 ]
  git clone -q --no-local r copy2
  git clone -q "file://$PWD/r" copy3
  git clone -q --bare r bare.git
  [ "$(git -C bare.git rev-list --count HEAD)" = 3 ]
}

t_fetch_push_pull() {
  mkrepo r
  git clone -q --bare r hub.git
  git clone -q hub.git one
  git clone -q hub.git two
  (
    cd one
    echo "pushed" > p.txt
    git add p.txt
    git commit -q -m "pushed"
    git push -q origin main
  )
  (
    cd two
    git fetch -q
    git log --oneline origin/main | has 'pushed'
    git pull -q --ff-only
    present p.txt
  )
  git ls-remote hub.git | has 'refs/heads/main'
}

t_shallow_clone() {
  mkrepo r
  git clone -q --depth 1 "file://$PWD/r" shallow
  [ "$(git -C shallow rev-list --count HEAD)" = 1 ]
  git -C shallow fetch -q --unshallow
  [ "$(git -C shallow rev-list --count HEAD)" = 3 ]
}

t_partial_clone() {
  mkrepo r
  git -C r config uploadpack.allowFilter true
  git clone -q --filter=blob:none "file://$PWD/r" partial
  ( cd partial && git log --oneline | has 'third' && cat a.txt )
}

t_remote_archive() {
  # git-upload-archive, one of the programs in bin.
  mkrepo r
  git archive --remote="file://$PWD/r" --format=tar -o remote.tar main
  tar tf remote.tar | has 'a.txt'
}

t_submodule() {
  # git-submodule is a shell script.
  mkrepo lib
  mkrepo r
  cd r
  git submodule --quiet add ../lib lib
  git commit -q -m "add submodule"
  git submodule status | has 'lib'
  cd ..
  git clone -q --recurse-submodules r super
  present super/lib/a.txt
  git -C super submodule foreach --quiet 'git rev-parse HEAD'
}

t_daemon() {
  [ "$WITH_DAEMON" -eq 1 ] || skip "needs --daemon"
  # Sockets, and the inet_pton/inet_ntop replacements used before Vista.
  mkrepo r
  touch r/.git/git-daemon-export-ok
  port=$((20000 + $$ % 10000))
  git daemon --listen=127.0.0.1 --port="$port" --base-path="$PWD" \
    --reuseaddr > daemon.log 2>&1 &
  pid=$!
  sleep 3
  rc=0
  tmo 60 git clone -q "git://127.0.0.1:$port/r" copy || rc=$?
  kill "$pid" > /dev/null 2>&1 || true
  cat daemon.log
  [ "$rc" -eq 0 ]
  [ "$(git -C copy rev-list --count HEAD)" = 3 ]
}

# --- encodings and file names -----------------------------------------------

t_iconv_commit_message() {
  mkrepo r
  cd r
  # "caf<e acute>" in ISO-8859-1.
  printf 'caf\351\n' > ../msg
  git -c i18n.commitEncoding=ISO-8859-1 commit -q --allow-empty -F ../msg
  git cat-file commit HEAD | has '^encoding ISO-8859-1'
  # Asked for in UTF-8, the e acute has to come out as c3 a9.
  git log -1 --encoding=UTF-8 --format=%s | od -An -tx1 | tr -d ' \n' > ../hex
  cat ../hex
  has '^636166c3a90a$' < ../hex
}

t_iconv_worktree_encoding() {
  git init -q r
  cd r
  echo '*.u16 text working-tree-encoding=UTF-16LE-BOM eol=lf' > .gitattributes
  # "hi\n" as UTF-16LE with a byte order mark.
  printf '\377\376h\000i\000\n\000' > t.u16
  git add .gitattributes t.u16
  git commit -q -m "utf-16"
  # Stored as UTF-8 ...
  [ "$(git cat-file blob HEAD:t.u16)" = "hi" ]
  # ... and written back out as UTF-16.
  rm t.u16
  git checkout -q -- t.u16
  od -An -tx1 t.u16 | tr -d ' \n' > ../hex
  cat ../hex
  has '^fffe680069000a00$' < ../hex
}

t_unicode_names() {
  git init -q r
  cd r
  # U+00E9, U+4E2D and a space, as UTF-8.
  name=$(printf 'caf\303\251 \344\270\255.txt')
  echo "content" > "$name"
  git add .
  git commit -q -m "unicode name"
  git -c core.quotePath=false ls-files | od -An -tx1 | tr -d ' \n' > ../hex
  cat ../hex
  has '636166c3a920e4b8ad2e747874' < ../hex
  git clone -q . ../copy
  [ "$(cat "../copy/$name")" = "content" ]
}

t_autocrlf() {
  git init -q r
  cd r
  printf 'one\ntwo\n' > t.txt
  git add t.txt
  git commit -q -m "lf"
  rm t.txt
  git -c core.autocrlf=true checkout -q -- t.txt
  od -An -c t.txt | has '\\r'
  # Still clean: the conversion is undone when comparing.
  [ -z "$(git -c core.autocrlf=true status --porcelain)" ]
}

t_symlink_entry() {
  # Windows XP has no symbolic links. A link in a repository has to be
  # checked out as a plain file holding the target, and not stop Git.
  git init -q r
  cd r
  echo "target" > target.txt
  git add target.txt
  blob=$(printf 'target.txt' | git hash-object -w --stdin)
  git update-index --add --cacheinfo "120000,$blob,link"
  git commit -q -m "a link"
  git clone -q . ../copy
  echo "core.symlinks in the clone: $(git -C ../copy config core.symlinks || echo unset)"
  if [ -L ../copy/link ]; then
    echo "checked out as a symbolic link"
  else
    [ "$(cat ../copy/link)" = "target.txt" ]
  fi
  [ -z "$(git -C ../copy status --porcelain)" ]
}

t_filemode() {
  git init -q r
  cd r
  echo '#!/bin/sh' > run.sh
  git add run.sh
  git update-index --chmod=+x run.sh
  git commit -q -m "exec"
  git ls-files -s run.sh | has '^100755'
}

# --- starting other programs ------------------------------------------------

t_hooks() {
  # A hook is a shell script Git starts with its own handles passed on.
  mkrepo r
  cd r
  mkdir -p .git/hooks
  printf '#!/bin/sh\necho ran > hook-ran\n' > .git/hooks/pre-commit
  printf '#!/bin/sh\necho "hooked: $(cat "$1")" > "$1"\n' > .git/hooks/commit-msg
  chmod +x .git/hooks/pre-commit .git/hooks/commit-msg
  git commit -q --allow-empty -m "with hooks"
  present hook-ran
  git log -1 --format=%s | has '^hooked: with hooks'
}

t_alias_editor() {
  mkrepo r
  cd r
  git -c alias.hello='!echo hello from sh' hello | has 'hello from sh'
  git -c alias.last='log -1 --format=%s' last | has 'third'
  GIT_EDITOR='sh -c "echo edited > \"\$1\"" --' git commit -q --amend
  git log -1 --format=%s | has '^edited'
  echo "editor: $(git var GIT_EDITOR)"
}

t_credential_store() {
  # Built in now. The file is in the scratch directory; no other helper
  # is configured.
  mkrepo r
  cd r
  printf 'protocol=https\nhost=example.invalid\nusername=u\npassword=secret\n\n' \
    | git -c credential.helper='store --file=cred.txt' credential approve
  present cred.txt
  printf 'protocol=https\nhost=example.invalid\n\n' \
    | git -c credential.helper='store --file=cred.txt' credential fill \
    | has '^password=secret'
}

# wincred <action>: talks to the helper the way Git does.
wincred() {
  printf 'protocol=https\nhost=git-legacy-test.invalid\n%s\n' "$2" \
    | git credential-wincred "$1"
}

wincred_erase() {
  wincred erase "" > /dev/null 2>&1 || true
}

t_credential_wincred() {
  need_windows
  present "$EXEC_PATH/git-credential-wincred.exe"
  # The entry is taken out again whatever happens.
  trap wincred_erase EXIT
  wincred erase ""
  wincred store "$(printf 'username=legacy-tester\npassword=not-a-real-secret')"
  wincred get "" > got.txt
  cat got.txt
  tr -d '\r' < got.txt | has '^username=legacy-tester$'
  tr -d '\r' < got.txt | has '^password=not-a-real-secret$'
  wincred erase ""
  wincred get "" > after.txt
  if grep -c -e 'password=' after.txt > /dev/null; then
    echo "the entry is still there after erase"
    return 1
  fi
}

t_fsmonitor_absent() {
  # The file system monitor is not built. Asking for it must do no harm.
  mkrepo r
  cd r
  git -c core.fsmonitor=true status --short
  echo "x" >> a.txt
  git -c core.fsmonitor=true status --porcelain | has 'a.txt'
}

t_help() {
  git help -a > /dev/null
  git help -g > /dev/null
  git config --list --show-origin > /dev/null
}

t_server_programs() {
  # These need a server to do anything; here they only have to start.
  says_usage git http-push
  says_usage git imap-send -h
  says_usage git daemon -h
  says_usage git http-fetch
  REQUEST_METHOD=GET PATH_INFO=/nothing GIT_PROJECT_ROOT="$PWD" \
    git http-backend > backend.out 2>&1 || true
  cat backend.out
  # Which error is not checked: MSYS rewrites PATH_INFO into a Windows
  # path on the way to the program. That it answers as a CGI is enough.
  has '^Status: [45]' < backend.out
}

t_scalar() {
  need_cmd scalar
  scalar version
  says_usage scalar
}

# --- perl -------------------------------------------------------------------

t_perl_send_email() {
  need_cmd perl
  [ -f "$EXEC_PATH/git-send-email" ] || skip "no git-send-email in this install"
  perl -v | sed -n 2p
  mkrepo r
  cd r
  git format-patch -1 -o ../out > /dev/null
  tmo 60 git send-email --dry-run --confirm=never --suppress-cc=all \
    --from="a@example.invalid" --to="b@example.invalid" ../out/*.patch \
    > ../send.out 2>&1 || { cat ../send.out; return 1; }
  cat ../send.out
  has 'Dry-OK' < ../send.out
}

t_perl_svn() {
  need_cmd perl
  perl -MSVN::Core -e 1 2> /dev/null || skip "perl has no Subversion bindings"
  git svn --version
  git svn --version | has 'git-svn version'
}

t_perl_cvs() {
  need_cmd perl
  [ -f "$EXEC_PATH/git-cvsimport" ] || skip "no git-cvsimport in this install"
  says_usage git cvsimport -h
  says_usage git archimport -h
}

# --- Tcl/Tk -----------------------------------------------------------------

t_tcl_scripts() {
  # Not a run: only that gitk and git-gui are complete Tcl, read by the
  # tclsh they will run on.
  need_cmd tclsh
  gitk=$(command -v gitk) || skip "no gitk on PATH"
  [ -f "$EXEC_PATH/git-gui.tcl" ] || skip "no git-gui in this install"
  cat > check.tcl <<'EOF'
puts "Tcl [info patchlevel]"
foreach f $argv {
    set h [open $f]
    fconfigure $h -encoding utf-8
    set body [read $h]
    close $h
    if {![info complete $body]} {
        puts "incomplete: $f"
        exit 1
    }
    puts "complete: $f"
}
EOF
  # tclsh is a Windows program: give it paths it understands.
  if command -v cygpath > /dev/null 2>&1; then
    tclsh check.tcl "$(cygpath -m "$gitk")" "$(cygpath -m "$EXEC_PATH/git-gui.tcl")"
  else
    tclsh check.tcl "$gitk" "$EXEC_PATH/git-gui.tcl"
  fi
}

# tk_probe <script> <tcl expression to report>: runs the Tcl/Tk program in
# wish, in the repository r, and after a few seconds writes what the
# expression gives into probe.out and exits. wish is a windowed program:
# what it prints goes nowhere, so it reports into a file.
tk_probe() {
  cat > probe.tcl <<'EOF'
set probe_out [lindex $argv 0]
set probe_script [lindex $argv 1]
set probe_expr [lindex $argv 2]
proc probe_report {msg} {
    set f [open $::probe_out a]
    puts $f $msg
    close $f
}
proc bgerror {msg} { probe_report "background error: $msg" }
after 8000 {
    probe_report "tcl [info patchlevel]"
    if {[catch {probe_report [subst $::probe_expr]} err]} {
        probe_report "probe failed: $err"
    }
    exit 0
}
cd [lindex $argv 3]
set argv {}
set argc 0
set argv0 $probe_script
if {[catch {source $probe_script} err]} {
    probe_report "error: $err"
    exit 1
}
EOF
  : > probe.out
  tmo 90 wish "$(winpath "$PWD/probe.tcl")" "$(winpath "$PWD/probe.out")" \
    "$(winpath "$1")" "$2" "$(winpath "$PWD/r")" || echo "wish ended with $?"
  cat probe.out
}

t_git_gui() {
  [ "$WITH_GUI" -eq 1 ] || skip "needs --gui"
  need_cmd wish
  [ -f "$EXEC_PATH/git-gui" ] || skip "no git-gui in this install"
  mkrepo r
  echo "changed" >> r/a.txt
  tk_probe "$EXEC_PATH/git-gui" \
    'git-gui $::appvers git $::_git_version branch $::current_branch changed [array size ::file_states]'
  has '^git-gui .* git 2\.[0-9.]* branch main changed 1$' < probe.out
}

t_gitk() {
  [ "$WITH_GUI" -eq 1 ] || skip "needs --gui"
  need_cmd wish
  gitk=$(command -v gitk) || skip "no gitk on PATH"
  mkrepo r
  tk_probe "$gitk" 'gitk commits [llength $::displayorder] title [wm title .]'
  has '^gitk commits 3 ' < probe.out
}

# --- network ----------------------------------------------------------------

REMOTE_HTTPS="https://github.com/octocat/Hello-World.git"

t_https_ls_remote() {
  need_network
  # libcurl, OpenSSL and the CA bundle.
  tmo 90 git ls-remote "$REMOTE_HTTPS" HEAD > out.txt 2>&1 \
    || { cat out.txt; return 1; }
  cat out.txt
  has 'HEAD' < out.txt
}

t_https_clone() {
  need_network
  tmo 180 git clone -q "$REMOTE_HTTPS" hello
  present hello/README
  git -C hello fsck
  tmo 90 git -C hello fetch -q --all
}

t_https_shallow() {
  need_network
  tmo 180 git clone -q --depth 1 "$REMOTE_HTTPS" hello
  [ "$(git -C hello rev-list --count HEAD)" = 1 ]
}

t_https_bad_certificate() {
  need_network
  # Certificates must actually be checked: a server with an expired one
  # has to be refused.
  rc=0
  tmo 90 git ls-remote https://expired.badssl.com/ > out.txt 2>&1 || rc=$?
  cat out.txt
  if [ "$rc" -eq 0 ]; then
    echo "an expired certificate was accepted"
    return 1
  fi
  grep -i -c -e 'certificate' out.txt > /dev/null \
    || skip "could not reach the test server"
}

t_https_sni_tls() {
  need_network
  # What was negotiated, for the log.
  GIT_CURL_VERBOSE=1 tmo 90 git ls-remote "$REMOTE_HTTPS" HEAD > out.txt 2>&1 \
    || { cat out.txt; return 1; }
  grep -i -e 'SSL connection using' -e 'CAfile' -e 'ALPN' out.txt || true
  grep -i -c -e 'SSL connection using TLSv\{0,1\}1\.[23]' out.txt > /dev/null
}

t_ssh_openssh() {
  need_network
  need_cmd ssh
  ssh -V 2>&1
  # Without a key this ends in "Permission denied", which is a pass: it
  # means key exchange and the host key were accepted by both sides.
  tmo 60 ssh -T -o BatchMode=yes -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile="$PWD/known_hosts" git@github.com > out.txt 2>&1 \
    || true
  cat out.txt
  grep -c -e 'Permission denied' -e 'successfully authenticated' out.txt \
    > /dev/null
}

t_ssh_plink() {
  need_network
  need_cmd plink
  plink -V 2>&1 | sed -n 1p
  # In batch mode plink stops at a host key it has not seen, or at the
  # lack of a key to log in with. Either one is a pass: the connection
  # and the key exchange worked. Nothing is stored.
  tmo 60 plink -batch -ssh -T git@github.com > out.txt 2>&1 < /dev/null || true
  cat out.txt
  grep -i -c -e 'host key' -e 'authenticat' -e 'Access denied' \
    -e 'No supported authentication' out.txt > /dev/null
}

# --- signing ----------------------------------------------------------------

# The name the throwaway signing key is made under.
TEST_KEY_UID="Legacy Tester (git_legacy_test.sh, safe to delete) <tester@example.invalid>"

# gpg_agent_report: what the agent has to say for itself, for the log.
gpg_agent_report() {
  bindir=$(dirname "$GPG_BIN")
  echo "--- gpgconf --list-dirs:"
  "$bindir/gpgconf" --list-dirs || echo "(ended with $?)"
  echo "--- gpg-agent --version:"
  "$bindir/gpg-agent" --version | sed -n 1p || echo "(ended with $?)"
  echo "--- gpg-connect-agent --verbose /bye:"
  tmo 30 "$bindir/gpg-connect-agent" --verbose /bye || echo "(ended with $?)"
  echo "--- gpg-agent in the foreground, for 15 seconds:"
  tmo 15 "$bindir/gpg-agent" --daemon --no-detach --verbose --debug ipc \
    || echo "(ended with $?)"
}

# gpg_remove_test_key: takes the throwaway key out of the keyring again.
# Only keys with the test's own name are touched.
gpg_remove_test_key() {
  "$GPG_BIN" --batch --with-colons --list-secret-keys "=$TEST_KEY_UID" \
      2> /dev/null | tr -d '\r' | awk -F: '$1 == "fpr" { print $10 }' \
      | sort -u > "$SCRATCH/test-key-fprs" || true
  while read -r fpr; do
    [ -n "$fpr" ] || continue
    echo "removing the test key $fpr"
    "$GPG_BIN" --batch --yes --delete-secret-and-public-key "$fpr" || true
    home=$("$(dirname "$GPG_BIN")/gpgconf" --list-dirs homedir | tr -d '\r')
    if command -v cygpath > /dev/null 2>&1; then
      home=$(cygpath -u "$home")
    fi
    rm -f "$home/openpgp-revocs.d/$fpr.rev"
  done < "$SCRATCH/test-key-fprs"
}

t_gpg_sign() {
  [ -n "$GPG_BIN" ] || skip "no GnuPG 2 found; see --gpg"
  # Said in full when it does not start: a pipeline would hide the status.
  rc=0
  "$GPG_BIN" --version > version.txt 2>&1 || rc=$?
  sed -n 1,2p version.txt
  if [ "$rc" -ne 0 ]; then
    echo "$GPG_BIN --version ended with $rc"
    return 1
  fi
  if [ "$REAL_KEYRING" -eq 1 ]; then
    # The user's own keyring: the key is removed again whatever happens.
    unset GNUPGHOME
    echo "keyring: $("$(dirname "$GPG_BIN")/gpgconf" --list-dirs homedir)"
    trap gpg_remove_test_key EXIT
  else
    # A keyring of its own, in the scratch directory.
    GNUPGHOME="$SCRATCH/gnupghome"
    export GNUPGHOME
    mkdir -p "$GNUPGHOME"
    chmod 700 "$GNUPGHOME"
    # Two sockets the test has no use for; fewer names to be too long.
    printf 'extra-socket none\nbrowser-socket none\n' > "$GNUPGHOME/gpg-agent.conf"
  fi
  # A throwaway key with no passphrase, so nothing asks for one. gpg starts
  # its agent by itself; when the key cannot be made, the agent is the
  # likely reason.
  if ! tmo 180 "$GPG_BIN" --batch --pinentry-mode loopback --passphrase "" \
      --quick-generate-key "$TEST_KEY_UID" ed25519 sign never; then
    echo "--- key generation failed; looking at the agent"
    gpg_agent_report > ../agent-report.txt 2>&1 || true
    cat ../agent-report.txt
    # With a keyring that is not the default one, the agent keeps its
    # sockets in a directory named after it under the user's local
    # application data. On Windows XP that path ("Documents and Settings",
    # "Local Settings\Application Data") is too long for it, and it gives
    # up. That is a limit of GnuPG there, not a fault in the install.
    if [ "$REAL_KEYRING" -eq 0 ] \
        && grep -c -e 'socket name .* is too long' ../agent-report.txt > /dev/null; then
      skip "GnuPG's agent cannot serve a scratch keyring here (socket path too long); see --real-keyring"
    fi
    return 1
  fi
  "$GPG_BIN" --list-secret-keys --keyid-format long "=$TEST_KEY_UID"
  mkrepo r
  cd r
  # Git is a Windows program: give it a path it can start.
  git config gpg.program "$(winpath "$GPG_BIN")"
  git config user.signingKey "=$TEST_KEY_UID"
  tmo 120 git commit -q -S --allow-empty -m "signed commit"
  git cat-file commit HEAD | has 'BEGIN PGP SIGNATURE'
  git verify-commit HEAD
  git log -1 --format=%G? | has '^[GU]$'
  tmo 120 git tag -s -m "signed tag" v-signed
  git verify-tag v-signed
  # An altered commit must not verify.
  git cat-file commit HEAD | sed -e 's/signed commit/forged commit/' > ../forged
  forged=$(git hash-object -t commit -w ../forged)
  if git verify-commit "$forged"; then
    echo "a forged commit verified"
    return 1
  fi
}

# --- the tools shipped with the package -------------------------------------

t_nano() {
  need_cmd nano
  tmo 20 nano --version > out.txt 2>&1 || { cat out.txt; return 1; }
  cat out.txt
  grep -i -c -e 'nano' out.txt > /dev/null
}

t_putty_tools() {
  need_windows
  need_cmd plink
  plink -V 2>&1 | sed -n 1,2p
  present "$GIT_PREFIX_DIR/bin/pageant.exe"
  present "$GIT_PREFIX_DIR/bin/puttygen.exe"
}

t_curl_program() {
  need_windows
  curl="$GIT_PREFIX_DIR/bin/curl.exe"
  present "$curl"
  "$curl" --version
  "$curl" --version | has '^curl 8\.'
  "$curl" --version | has 'OpenSSL/3\.'
  # The CA bundle it looks for, next to it.
  present "$GIT_PREFIX_DIR/bin/curl-ca-bundle.crt"
}

t_curl_https() {
  need_windows
  need_network
  curl="$GIT_PREFIX_DIR/bin/curl.exe"
  [ -f "$curl" ] || skip "no curl.exe in this install"
  # No --cacert: it has to find the bundle by itself.
  tmo 90 "$curl" -sS -o page.html -w '%{http_code} %{ssl_verify_result}\n' \
    https://github.com/ > out.txt 2>&1 || { cat out.txt; return 1; }
  cat out.txt
  # curl is a Windows program: its lines end in CR LF.
  tr -d '\r' < out.txt | has '^[23][0-9][0-9] 0$'
  # And it must refuse what git refuses.
  if tmo 90 "$curl" -sS -o /dev/null https://expired.badssl.com/ > bad.txt 2>&1; then
    echo "an expired certificate was accepted"
    return 1
  fi
  cat bad.txt
}

t_openssl_program() {
  need_windows
  openssl="$GIT_PREFIX_DIR/bin/openssl.exe"
  present "$openssl"
  "$openssl" version -a
  "$openssl" version | has '^OpenSSL 3\.'
  # The directory it would read a configuration from: one only an
  # administrator can write to, not a path left over from the build.
  "$openssl" version -d | has 'Common Files'
  printf 'abc' | "$openssl" dgst -sha256 > dgst.txt
  cat dgst.txt
  has 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad' < dgst.txt
  "$openssl" genpkey -algorithm ed25519 -out key.pem
  "$openssl" pkey -in key.pem -pubout | has 'BEGIN PUBLIC KEY'
}

t_openssl_s_client() {
  need_windows
  need_network
  openssl="$GIT_PREFIX_DIR/bin/openssl.exe"
  [ -f "$openssl" ] || skip "no openssl.exe in this install"
  tmo 60 "$openssl" s_client -brief -connect github.com:443 \
    -servername github.com \
    -CAfile "$(winpath "$GIT_PREFIX_DIR/etc/ssl/certs/ca-bundle.crt")" \
    > out.txt 2>&1 < /dev/null || true
  cat out.txt
  has 'Verification: OK' < out.txt
  has 'Protocol version: TLSv1\.[23]' < out.txt
}

# --- run --------------------------------------------------------------------

echo "Git for legacy Windows -- smoke test $TEST_VERSION"
echo
echo "  git:        $(command -v git)"
echo "  version:    $(git --version 2>&1)"
echo "  exec path:  $EXEC_PATH"
echo "  system:     $(uname -s -r -m)"
if [ "$ON_WINDOWS" -eq 1 ]; then
  echo "  Windows:    $(cmd //c ver 2> /dev/null | tr -d '\r' | grep -e '[0-9]')"
fi
echo "  shell:      ${BASH_VERSION:-not bash}"
echo "  scratch:    $SCRATCH"
{
  echo "test:      git_legacy_test.sh $TEST_VERSION"
  echo "git:       $(command -v git)"
  echo "version:   $(git --version 2>&1)"
  echo "system:    $(uname -a)"
  echo "date:      $(date)"
  echo
} >> "$LOG"

section "The install"
run "git reports version 2.46" t_version
run "build options" t_build_options
run "exec path and its shell scripts" t_exec_path
run "the new programs are in place" t_new_programs
run "no 2.10 programs left to shadow them" t_no_stale_files
run "CA certificate bundle" t_ca_bundle
run "icon for the Start menu shortcuts" t_shortcut_icon
run "HTML documentation of this version" t_html_docs
run "bash completion knows restore and switch" t_completion

section "Everyday commands"
run "init, add, commit, log, diff, fsck" t_init_commit
run "switch and restore" t_switch_restore
run "stash" t_stash
run "merge" t_merge
run "merge that conflicts, and abort" t_merge_conflict
run "merge -s resolve and octopus (shell scripts)" t_merge_strategies
run "rebase" t_rebase
run "rebase -i" t_rebase_interactive
run "cherry-pick and revert" t_cherry_pick_revert
run "tag and describe" t_tag_describe
run "bisect run" t_bisect
run "worktree" t_worktree
run "add -p" t_add_patch
run "difftool and mergetool" t_difftool
run "blame, log, shortlog, reflog" t_blame_log
run "clean, mv, rm, reset" t_clean_reset_mv_rm
run "notes, format-patch, am, apply" t_notes_apply_am

section "grep"
run "grep, with threads" t_grep
run "grep -p (function context)" t_grep_function
run "grep -P and log --perl-regexp (PCRE2)" t_grep_perl

section "Packs, threads and maintenance"
run "repack, gc, index-pack with threads" t_gc_threads
run "parallel checkout" t_parallel_checkout
run "commit-graph, multi-pack-index, maintenance" t_maintenance
run "bundle and archive (tar, zip, tar.gz)" t_bundle_archive
run "fast-export into fast-import" t_fast_export_import
run "filter-branch (shell script)" t_filter_branch
run "request-pull (shell script)" t_request_pull

section "Local transport"
run "clone: local path, --no-local, file://, --bare" t_clone_local
run "fetch, push, pull" t_fetch_push_pull
run "shallow clone and --unshallow" t_shallow_clone
run "partial clone" t_partial_clone
run "archive --remote (git-upload-archive)" t_remote_archive
run "submodule add, clone --recurse-submodules" t_submodule
run "clone from a local git daemon" t_daemon

section "Encodings and file names"
run "commit message in ISO-8859-1 (iconv)" t_iconv_commit_message
run "working-tree-encoding UTF-16 (iconv)" t_iconv_worktree_encoding
run "non-ASCII file names" t_unicode_names
run "core.autocrlf" t_autocrlf
run "a symbolic link in the repository" t_symlink_entry
run "executable bit" t_filemode

section "Starting other programs"
run "hooks" t_hooks
run "shell aliases and the editor" t_alias_editor
run "credential-store" t_credential_store
run "credential-wincred: store, get, erase" t_credential_wincred
run "core.fsmonitor asked for, not built" t_fsmonitor_absent
run "help and config listing" t_help
run "http-push, imap-send, daemon, http-backend start" t_server_programs
run "scalar" t_scalar

section "Perl commands"
run "send-email --dry-run" t_perl_send_email
run "svn --version" t_perl_svn
run "cvsimport and archimport start" t_perl_cvs

section "Tcl/Tk"
run "gitk and git-gui are complete Tcl" t_tcl_scripts
run "git-gui starts and reads a repository" t_git_gui
run "gitk starts and loads the history" t_gitk

section "Network"
run "HTTPS: ls-remote" t_https_ls_remote
run "HTTPS: clone and fetch" t_https_clone
run "HTTPS: shallow clone" t_https_shallow
run "HTTPS: an expired certificate is refused" t_https_bad_certificate
run "HTTPS: TLS 1.2 or 1.3 negotiated" t_https_sni_tls
run "ssh to github.com with OpenSSH" t_ssh_openssh
run "ssh to github.com with plink" t_ssh_plink

section "Signing"
run "sign and verify a commit and a tag (GnuPG 2)" t_gpg_sign

section "Tools shipped with the package"
run "nano starts" t_nano
run "PuTTY tools" t_putty_tools
run "curl.exe is the new one" t_curl_program
run "curl.exe: HTTPS, with its own CA bundle" t_curl_https
run "openssl.exe is the new one" t_openssl_program
run "openssl.exe: s_client to github.com" t_openssl_s_client

echo
echo "  $N_OK ok, $N_FAIL failed, $N_SKIP skipped"
if [ "$N_FAIL" -gt 0 ]; then
  echo
  echo "Failed:$FAILED"
  echo
  echo "Full output of every test: $(winpath "$LOG")"
  exit 1
fi
if [ "$KEEP" -eq 1 ]; then
  echo "Scratch directory kept: $SCRATCH"
fi
echo "Full output of every test: $(winpath "$LOG")"
exit 0
