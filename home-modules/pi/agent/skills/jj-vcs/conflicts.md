<!--
Copyright (C) 2026 Aleksei Zakhlestin
Licensed under the EUPL
-->

# Conflict Resolution in jj

## Detecting Conflicts

```bash
jj log -r 'conflicts()'       # find all conflicted changes
jj resolve --list              # list conflicted files in @
jj resolve --list -r <id>      # list conflicted files in a specific change
```

`jj log` marks conflicted changes with `(conflict)`. `jj status` shows a warning with the list of conflicted files.

## Conflict Markers

jj's default marker style (`"diff"`) shows diffs to apply — this is hard to parse. For easier resolution, use `"snapshot"` style which shows full content of each side:

```
<<<<<<< conflict 1 of 1
+++++++ txrwvsmt 617ad3de "Add grapefruit" (rebase destination)
apple
grapefruit
orange
------- mpoyovsw 039c1912 "Initial fruit list" (parents of rebased revision)
apple
grape
orange
+++++++ xuwpkkrm 34e4ab22 "Uppercase the list" (rebased revision)
APPLE
GRAPE
ORANGE
>>>>>>> conflict 1 of 1 ends
```

- `+++++++` — full content of a side
- `-------` — full content of the common base
- Each header names the commit (change id, commit id, description) and its **role** in the operation that produced the conflict — `rebase destination` / `rebased revision` for a rebase, `absorb destination` / `absorbed changes` for an absorb. Read the role from the header; don't infer it from position.
- Choose the correct content or combine sides, then remove all markers

The skill's config overlay (SKILL.md, "Config overlay") sets snapshot style for agent sessions; the same section says why `jj config set --user` is off limits. Without the overlay, pass the style to the command that checks the conflicted commit out: `jj --config ui.conflict-marker-style=snapshot new <rev>`. That only affects files the checkout writes; a file already on disk keeps its markers, which the next paragraph handles.

jj applies the style when it writes a file to disk; the repo stores the conflict itself, and jj parses markers of any style back when it snapshots. So if you meet `%%%%%%%` / `+`/`-` blocks (the default `"diff"` style, left by a checkout without the overlay), print the file in snapshot style without touching the disk:
```bash
jj --config ui.conflict-marker-style=snapshot file show <path>
```
Read the sides from there, then write the resolved content over the file as usual.

## Resolving Conflicts

**Edit the file directly** — remove all conflict markers, write the correct content. jj auto-detects the resolution when it snapshots the working copy (no special command needed).

**Workflow** (either `jj edit` directly, or `jj new` + edit + `jj squash`):
```bash
# 1. Create a resolution change on top of the conflicted one
jj new <conflicted-change-id>

# 2. Read the conflicted file, edit it to remove markers and write correct content

# 3. Verify
jj diff

# 4. Squash the resolution into the conflicted change
#    Do NOT describe the resolution change — leave it empty so jj
#    preserves the original change's description automatically
jj squash
```

**Quick resolution** — keep one side entirely, applied directly to the conflicted change:
```bash
jj resolve -r <conflicted-change-id> --tool :ours <path>      # keep side #1 — the FIRST +++++++ block
jj resolve -r <conflicted-change-id> --tool :theirs <path>    # keep side #2 — the LAST +++++++ block
```

In a rebase conflict, side #1 (`:ours`) is the **rebase destination** — the commit you rebased onto — and side #2 (`:theirs`) is the **rebased revision**. That is the opposite of what "ours" suggests, so don't go by the word: open the file, find the `+++++++` header with the role you want to keep, and pick `:ours` if it is the first block, `:theirs` if it is the last.

## Resolving Conflicts in a Stack

When a rebase or insertion creates conflicts in multiple descendants, **resolve from the bottom up**. Resolving a parent often auto-resolves its descendants.

```bash
# 1. Find the earliest conflicted change
jj log -r 'conflicts()'

# 2. Resolve the earliest one (see workflow above)
jj new <earliest-conflicted>
# ... edit files ...
jj squash

# 3. Check if descendants are now resolved — squashing may auto-resolve them,
#    but can also create new conflicts in descendants. Either way, check:
jj log -r 'conflicts()'

# 4. If conflicts remain, repeat from step 2 for the next one up the stack
```

jj auto-rebases all descendants after each resolution. A single resolution at the root of the conflict often clears the entire stack.

## Divergent Changes

A change is **divergent** when two visible commits carry the same change id. It happens when the same change is rewritten from two different starting points — a second terminal or an IDE plugin working on the repo, a `--at-op` command, a `jj op restore` after further work. `jj log` marks both commits `(divergent)` and refers to them as `<change-id>/0`, `<change-id>/1`. Every descendant that got rebased onto both copies becomes divergent too, so one root divergence shows up as a whole divergent stack.

Nothing blocks on divergence, but plain `<change-id>` stops resolving (`Change ID is divergent`), so fix it before the next step that needs the id.

```bash
jj log -r 'divergent()'                               # what is divergent
jj converge --no-interactive -r 'change_id(<id>)'     # merge the copies of ONE change
```

- Always pass `-r 'change_id(<id>)'`. Bare `-r <id>` fails on a divergent id, and the default revset (`mutable() & divergent()`) refuses to run when more than one change is divergent.
- **Bottom up**, like conflicts: converge the root divergence first. Its descendants are then rebased onto the single result, which lines up their parents, and each descendant converges on the next call.
- `converge` merges the copies' content, descriptions and parents on its own only when the heuristics are unambiguous. Different descriptions stop it (`Could not determine which description to use`). Pick the one you want and equalize first: `jj describe -r '<id>/1' -m "<same text as /0>"`, then converge.
- The merged content can carry file conflicts even if neither copy had one. Check `jj log -r 'conflicts()'` afterwards and resolve as above.
- Review with `jj op show -p <converge-op-id>`: divergence usually means a second session is writing to the repository, so the latest operation may be that session's. A wrong converge is one operation: `jj op revert <converge-op-id>` (see Recovery in [history-surgery.md](history-surgery.md)).

Prefer converge over abandoning one copy: abandoning discards whatever the other terminal did, which may be the user's edit.
