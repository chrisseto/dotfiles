<!--
Copyright (C) 2026 Aleksei Zakhlestin
Licensed under the EUPL
-->

# Missing Tools

Read this when a tool the skill relies on is absent or too old:

- `command not found` for `jj`, `perl`, `jq` or `jjc`
- jj complains that the `git` it runs is too old
- jj rejects a subcommand or flag the skill uses (`jj run --keep-changes`): jj is older than 0.48

Installing software changes the user's machine. Show the exact commands for their platform and wait for a yes; one question can cover the whole list. Anything that needs `sudo`, or a git upgrade on Windows (see below), goes to the user to run.

## What the skill needs

| Tool | What for | Needed |
|------|----------|--------|
| jj 0.48 or newer | everything | yes |
| git 2.42 or newer | jj runs `git` for clone, fetch and push | yes |
| perl | rewriting a line across a stack (`jj run -- perl -pi`) | yes, usually present |
| jjc | hunk-level pick, drop and fold | no: installed via the Nix config; see [line-level-split-fallback.md](line-level-split-fallback.md) if missing |

## Find out what is there

```bash
uname -s          # Darwin, Linux, or MINGW64_NT-… under Git Bash on Windows
jj --version
git --version
which -a git      # several gits: jj runs the first one on PATH
perl -v | head -2
command -v jq jaq gojq
```

A new git installed behind an old one on `PATH` is the usual reason a git upgrade "didn't work". Fixing the order is the user's call; so is pointing jj at a specific binary with `jj config set --user git.executable-path <path>`, since that writes to their own config.

## Windows

Under Claude Code the shell is Git Bash, from Git for Windows. If `uname` fails, the session runs PowerShell instead: the perl route won't work, and Git for Windows is the first thing to install.

Git Bash can call `winget`. Pass the agreement flags, or its first run waits for an answer nobody gives:

```bash
winget install --id jj-vcs.jj -e --accept-source-agreements --accept-package-agreements
winget install --id jqlang.jq -e --accept-source-agreements --accept-package-agreements
```

**Upgrading git is the user's job.** Git Bash runs from the Git for Windows installation, so the installer would be replacing files under your own shell. Give them the command for PowerShell, to run with Claude Code closed:

```powershell
winget upgrade --id Git.Git -e
```

If winget doesn't list the old git (it came with another program or a portable archive), `winget install --id Git.Git -e` instead, then check `where.exe git`.

A running session keeps the `PATH` it started with. After an install, tell the user to restart Claude Code; until then winget's command-line packages are usually reachable through `"$LOCALAPPDATA/Microsoft/WinGet/Links"`.

perl ships with Git for Windows (`/usr/bin/perl` in Git Bash). Nothing to install.

### Config overlay

jj on Windows reads user config from `%APPDATA%\jj`, not `~/.config/jj`, so the check in SKILL.md's "Config overlay" looks in the wrong place. Use this directory for both the check and the install:

```bash
d="$APPDATA/jj/conf.d"
ls "$d"/00-thisalex-jj-skill.toml
```

Plain `ln -s` in Git Bash copies the file, which then stops following skill updates. Ask for a native link; it needs Developer Mode or an elevated shell, and fails loudly without one:

```bash
mkdir -p "$d"
MSYS=winsymlinks:nativestrict ln -s <skill directory>/config/00-thisalex-jj-skill.toml "$d"/
```

If it fails, tell the user a copy works until the next skill update, and let them choose.

### jjc

jjc builds from source against jj-lib, and Rust on Windows needs the MSVC linker from Visual Studio Build Tools, several gigabytes. The build is untested on Windows. Offer it only if the user wants hunk-level operations; otherwise use the fallback in [line-level-split-fallback.md](line-level-split-fallback.md).

## macOS

```bash
brew install jj
```

jq ships with macOS 15 and later (`/usr/bin/jq`); on older versions, `brew install jq`. perl ships with every version.

git from Xcode Command Line Tools lags upstream. If it is older than 2.42, `brew install git`, then `which -a git` must list `/opt/homebrew/bin/git` (`/usr/local/bin/git` on Intel) before `/usr/bin/git`.

No Homebrew: don't install it unasked. Point the user to https://brew.sh or the [jj install docs](https://docs.jj-vcs.dev/latest/install-and-setup/).

## Linux

Read `/etc/os-release` for the distribution and version. Package installs need `sudo`, so hand the commands to the user.

- **git.** Ubuntu 22.04 ships 2.34: a current one comes from `ppa:git-core/ppa`. Debian 12 ships 2.39. Debian 13 and Ubuntu 24.04 are new enough.
- **jj.** A distribution package works if it is 0.48 or newer. Otherwise a prebuilt binary from https://github.com/jj-vcs/jj/releases, which needs no `sudo` when it goes into `~/.local/bin`.
- **jq, perl.** In every distribution's repositories; perl is almost always installed.
