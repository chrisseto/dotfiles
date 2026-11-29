---
name: jj-vcs
description: >
  Enforce the Jujutsu (jj) workflow: jj commands instead of git, one change per
  logical step, preserving failed attempts, history surgery (split, squash,
  absorb, rebase, hunk-level moves with jjc) and conflict handling.
  Triggers on: version control, commits, history, jj commands,
  .jj directory present, git operations, git commands, making changes to code,
  describe, split, squash, rebase, rename change, reword, conflicts.
license: EUPL-1.2 (see LICENSE)
metadata:
  source: https://codeberg.org/thisalex/jj-skill/src/commit/562cd204af1f862843321b7ae1736a4812d7d1b1/SKILL.md
  upstream-version: "1.13"
---

# jj — Jujutsu Version Control

## Intention

**You must track your work in version control.** The user needs a log of changes to review your progress, understand your decisions, and evaluate different approaches. Each logical step should be a separate commit. This is not optional — it's how you demonstrate your work.

## Overview

jj (Jujutsu) is a Git-compatible version control system. Works on top of Git repositories with simpler mental model.

**In this project, use jj instead of git.** If you think about using git commands — use jj equivalents instead.

**Key principles:**
- Working copy is always a commit — no staging area
- Each step starts with `jj new`, describe when done with `jj describe`
- Never destroy work — branch instead of undo
- Never use git commands in jj repo
- Suppress pagers and ANSI colors: prefix jj commands with `--no-pager --color=never` to keep output clean for agent consumption

A tool not found, jj or git too old, or a session on Windows: read [INSTALL.md](INSTALL.md).

### Config overlay

The skill ships [config/00-thisalex-jj-skill.toml](config/00-thisalex-jj-skill.toml), a config layer jj loads only when one of the environment variables a coding agent sets in its shells is present (`CLAUDECODE`, `CODEX_THREAD_ID`, `PI_CODING_AGENT`, `CURSOR_AGENT` and others; the file lists them) — never in the user's own terminal. It turns off the pager and color, prints change ids as their shortest unique prefix, selects git-style diffs and snapshot conflict markers, and sets the editor to `false` so a command that wants an editor fails at once instead of hanging the session.

It isn't installed with the skill. Check once per session:

```bash
d="${XDG_CONFIG_HOME:-$HOME/.config}/jj/conf.d"   # where jj reads user config on macOS and Linux
ls "$d"/00-thisalex-jj-skill.toml
```

If it is missing, tell the user in a few sentences what the file does and that it stays invisible outside agent sessions, then offer the install: a symlink into the skill directory, so updating the skill updates the layer. It goes into the user's config directory, so wait for a yes; if they decline, don't ask again this session.

```bash
mkdir -p "$d"
ln -s <skill directory>/config/00-thisalex-jj-skill.toml "$d"/   # the directory this SKILL.md lives in
```

Keep the flags above and the `-u`/`-m` rules in [history-surgery.md](history-surgery.md) either way; the overlay only makes them redundant.

Never change agent-facing settings with `jj config set --user`: that file is what the user sees in their own sessions. For a one-off, pass `--config KEY=VALUE` on the command itself.

## Initialization

If project has `.git` but no `.jj`:
```bash
jj git init --colocate
```

## Core Workflow

### 0. Check the current change
```bash
jj st
```
If `@` is already `(empty) (no description set)` then start editing directly (step 2). Otherwise create a new change with `jj new` (step 1).

### 1. Start new work
```bash
jj new                      # create empty commit on top of current
jj new -m "brief intent"    # with initial description (optional)
```

### 2. Make changes
Edit files normally. Changes automatically tracked in current commit.

### 3. Describe when done
```bash
jj describe -m "Add input validation for email field"
```

### 4. Repeat
```bash
jj new                      # start next piece of work
```

## Checking Status and History

```bash
jj st                       # current status
jj log                      # view history
jj diff                     # see current changes
```

### Reading `jj log` output
```
@  qvlmxkoz user 2025-12-06 15:30
│  (empty) (no description set)
○  pzlwrkmv user 2025-12-06 15:25
│  Add input validation
○  rstqwxyz user 2025-12-06 15:20
│  Extract helper function
◆  zzzzzzzz root()
```

- `@` — current position (working copy)
- `qvlmxkoz` — change ID (stable, use for references)
- `(empty)` — commit has no file changes
- `(no description set)` — needs `jj describe`

**Change ids go stale.** jj prints the prefix that is unique *at that moment* — under the config overlay that can be one or two letters (`qv` instead of `qvlmxkoz`). Once a new change shares the prefix, jj refuses with ``Change ID prefix `qv` is ambiguous`` rather than guessing. After any command that creates a change (`new`, `split`, or a `squash`/`absorb` that leaves a fresh empty `@`), run `jj log` again before referencing an id. The worst case is one retry after the error.

## Finding Where to Continue

1. Run `jj log` to see history
2. Find last meaningful commit (has description, not a `Failed attempt:`)
3. Start from there: `jj new <change-id>`

`jj log -r 'forks()'` lists every commit with more than one child — the points where failed attempts branched off. Useful when the graph is wide and you need the point where the surviving line diverged from the abandoned one.

To look inside history without checking anything out: `jj file show -r <rev> <path>` prints a file as of that revision, `jj file search -n -r <rev> -p '<regex>'` greps its tree (`-n` adds line numbers, output is `path:line:text`). Both work on immutable commits.

## Granularity

- Each change should be **atomic** — one logical unit
- **Separate refactoring from functional changes**
- Not too small, not too large

Good:
```
1. "Extract helper function for validation"  ← refactoring
2. "Add email format validation"              ← validation
```

## Preserving Work History

**The core rule: never overwrite your own failed attempt with a new approach.**

When you try something and it doesn't work, the previous attempt has diagnostic value — the user may find insights, partial solutions, or useful context in what you tried. Overwriting it destroys that evidence.

### Who initiated the change?

| Initiator | Scenario | What to do |
|-----------|----------|------------|
| **User** asked to modify a change | Feedback, correction, "change X to Y" | `jj edit` — user sees what's happening and directed it |
| **Agent** fixes a trivial mistake | Forgot an import, typo, obvious omission | `jj edit` — no diagnostic value in the broken version |
| **Agent** changes strategy | Approach A failed, switching to B | **Branch.** Describe A as `Failed attempt: …`, `jj new` from before A |

**The litmus test**: before rewriting a change you made, ask — *would comparing the old version with the new one be useful to the user?* If possibly yes — branch. Extra history is cheap; lost work is not.

**Don't rationalize.** "I'm just improving my previous approach" when you're actually replacing the strategy is the exact failure mode this rule prevents. The words "try a different approach", "start over", "rethink" in your own reasoning are the signal. When in doubt, branch.

### When an approach fails

1. Describe what went wrong. Start the subject with `Failed attempt:` so the attempt is easy to spot in `jj log`:
```bash
jj describe -m "Failed attempt: Add Redis caching

Connection failed in tests — config not available
in CI environment. The next attempt has to fake the config."
```

2. Go back and start fresh branch:
```bash
jj new <change-id-before-attempt>
```

Result — all attempts preserved:
```
A → B → C (described "Failed attempt: …", preserved)
      ↘ D → E (new attempt from B)
```

## Reorganizing History

Sometimes history needs to be reorganized after the fact:
- A commit mixes unrelated changes (refactoring + feature)
- A commit is too large and should be broken into atomic units
- Some changes belong in a different commit — a fix for code introduced three commits ago, a helper that the feature commit relies on
- Commits are in the wrong order, or a preparatory step is missing underneath current work
- A change replaced what an earlier one introduced and should fold into it
- A formatter, a linter, or any deterministic edit has to run over several commits, not just `@`
- A release or milestone has to be marked
- The user says "clean up", "squash", "split", "fixup", "rebase", "cherry-pick", "move", "amend", "reorder"

Read [history-surgery.md](history-surgery.md) as soon as the task looks like one of these, before planning a single command. It holds the procedures, the safety checks (tree identity, every-commit-builds) and the traps.

If your plan already contains an interactive rebase, a stash, checking out an old commit to edit it in place, `--amend`, `--force`, or copying content between commits by hand, stop: that is git thinking, and none of it is needed. jj rebases descendants automatically, so a three-commit reorganization is a few minutes; reach for it when the history would read better, not only when asked.

## Conflicts

In jj, conflicts are **not blocking**. Operations like rebase, squash, and split always succeed — if conflicts arise, they are recorded inside the commit. You can defer resolution and keep working.

For detecting, reading markers, and resolving conflicts (including stacks), see [conflicts.md](conflicts.md). The same file covers **divergent changes** — two commits sharing one change id after a concurrent rewrite — and `jj converge`.

## Anti-patterns

### Never use git commands
```bash
# WRONG — don't use in jj repo:
git add, git commit, git status
git checkout, git branch
git log

# RIGHT — use jj equivalents:
jj st, jj log, jj new, jj describe
```

### Never destroy work
```bash
# WRONG — never:
jj undo        # reverts the latest operation, often a snapshot or another session's in this workspace, and rewinds files on disk

# WRONG — outside the exceptions below:
jj op revert   # takes back an operation
jj abandon     # discards a change

# WRONG — agent rewrites its own failed approach:
jj edit <change-with-approach-A>
# ... replaces with approach B — A is now lost

# RIGHT — branch and preserve:
jj describe -m "Failed attempt: ..."    # mark the failed attempt
jj new <change-id-before>   # branch from earlier point
```

See **Preserving Work History** for the full rule — `jj edit` is fine when the user requested the change or the agent fixes a trivial mistake.

**Exceptions**:
- `jj op revert <op-id>` is permitted to recover from a failed `jj split`, `jj squash --from/--into`, `jj absorb`, `jj converge` or the `jj squash` that lands a `jj new <owner>` fold — a single history-surgery operation that went wrong. See Safety in [history-surgery.md](history-surgery.md).
- `jj abandon` is the correct tool for removing an orphan empty commit — a change that is both `(empty)` and `(no description set)` with no descendants — and for a described change that history surgery has emptied (see "Folding a replacement" in [history-surgery.md](history-surgery.md)); its descendants rebase onto its parent.

### Never leave commits undescribed
```bash
# WRONG:
jj new
# ... work ...
jj new          # forgot to describe!

# RIGHT:
jj new
# ... work ...
jj describe -m "Validate email format on signup form"
jj new          # now start next
```

## Quick Reference

The split, hunk, absorb, squash-between-commits, rewrite-across-the-stack, reorder, insert, tag and revert rows are covered in [history-surgery.md](history-surgery.md); the conflict and divergence rows in [conflicts.md](conflicts.md). Read the file before running the command.

| Task | Command |
|------|---------|
| Initialize | `jj git init --colocate` |
| Status | `jj st` |
| History | `jj log` |
| Diff | `jj diff` |
| Start new work | `jj new` |
| Describe commit | `jj describe -m "message"` |
| Continue from point | `jj new <change-id>` |
| Where attempts branched | `jj log -r 'forks()'` |
| Grep a revision's tree | `jj file search -n -r X -p '<regex>'` |
| Show a file at a revision | `jj file show -r X <path>` |
| Modify existing change | `jj edit <change-id>` (see Preserving Work History) |
| Split by files | `jj split -r X <paths> -m "msg"` |
| Pick hunks | `jjc pick <hunk> -m "msg"` |
| Drop hunks | `jjc drop <hunk>` |
| Fold hunks | `jjc fold <hunk> --into <rev>` (`--from <source>` when not from `@`) |
| Rewrite a line across the stack | `jj run --root -r '<origin>::@' --restore-descendants -- perl -pi -e 's/old/new/g' <path>` |
| Absorb fixes into owning commits | `jj absorb` (then check `conflicts()`) |
| Squash into parent | `jj squash` (keeps parent's description) |
| Move between commits | `jj squash --from X --into Y <paths> -u` |
| Reorder change | `jj rebase -r X --before Y` / `--after Y` |
| Insert new change at position | `jj new --insert-before Y` / `--insert-after Y` |
| Find conflicts | `jj log -r 'conflicts()'` |
| List conflicted files | `jj resolve --list` |
| Keep one side | `jj resolve --tool :ours <path>` (`:ours` = first `+++++++` block) |
| Find divergent changes | `jj log -r 'divergent()'` |
| Converge one divergent change | `jj converge --no-interactive -r 'change_id(X)'` |
| Tag a commit | `jj tag set <name> -r <change-id>` (makes it immutable) |
| Move / delete a tag | `jj tag set <name> -r Y --allow-move` / `jj tag delete <name>` |
| Operation history | `jj op log -n 5` |
| Revert one operation | `jj op revert <op-id>` (surgery recovery only, see history-surgery.md) |

## Sources

- [jj Documentation](https://docs.jj-vcs.dev/latest/)
- [Git command table](https://docs.jj-vcs.dev/latest/git-command-table/)

## License

EUPL 1.2 — see [LICENSE](LICENSE).
