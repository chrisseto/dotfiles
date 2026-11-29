<!--
Copyright (C) 2026 Aleksei Zakhlestin
Licensed under the EUPL
-->

# Reorganizing History

Loaded from SKILL.md when a commit has to be split, moved, reordered, reformatted or tagged. Everything here assumes the workflow in SKILL.md. Before the first command, record the operation id and the tip commit hash (Safety, near the end of this file); every check afterwards compares against them.

## File-Level Operations

**Split a commit by files** — changes to listed files go into the first commit, everything else into the second:
```bash
jj split -r <change-id> path/to/file1 path/to/file2 -m "First part description"
# Run jj log to find the second commit's change ID
jj log
# The second commit keeps the original description; update if needed
jj describe -r <second-change-id> -m "Second part description"
```

**Move files between commits**:
```bash
jj squash --from <source> --into <destination> path/to/file -u
# -u keeps destination's description unchanged
```

When both source and destination already have descriptions, omitting `-u` opens an editor to merge the two messages — which **hangs a headless/no-TTY agent session**. Always pass `-u` unless you deliberately want to set a new combined message with `-m`. (With the config overlay installed the command aborts with `Failed to edit description` instead of hanging; the rule stands either way.)

## Squash direction and `-m`

`jj squash` without `-m` preserves the parent's existing description. **Only use `-m` when setting a new description** (e.g., parent had no description). When squashing a fix into an already-described change, always omit `-m` — otherwise you silently overwrite the user's message.

**Direction matters for the tree, not only for the message.** `jj squash --from <parent> --into <child>` rebuilds the child as a three-way merge, and a file the parent added and the child deleted comes back (verified on 0.45). Child into parent — `jj squash --from <child> --into <parent> -u` — yields exactly the child's tree. For a chain, squash the topmost into its parent and repeat, checking tree identity (see Safety) after every step, not at the end. The survivor keeps the parent's id and, with `-u`, the parent's message; if the collapsed chain needs a new subject, `jj describe` it afterwards.

The same resurrection happens when several changes move one command at a time: `jj rebase -r A --after X` then `jj rebase -r B --after X` puts B directly after X, under A — a deletion under its own addition, and the file is back. One revset keeps their order: `jj rebase -r 'A | B' --after X`.

## Hunk-Level Operations (jjc)

For splitting, dropping, or moving individual hunks between commits, use `jjc` — a non-interactive, scriptable tool for hunk-level operations.

```bash
# 1. List hunks in a revision
jjc hunks                          # hunks in @
jjc hunks -r <change-id>           # hunks in a specific revision
jjc hunks --full                   # with context lines and line numbers

# 2. Pick hunks into a new commit (like jj split, but non-interactive)
jjc pick a1b -m "Extract helper"             # whole hunk by ID prefix
jjc pick a1b#2 -m "Fix off-by-one"           # single change atom
jjc pick a1b@15-20 -m "Refactor validation"  # by target line range
jjc pick a1b c3d -m "msg"                        # multiple hunks

# 3. Drop hunks (revert to parent content)
jjc drop a1b

# 4. Fold hunks into another revision
jjc fold a1b --into <target-rev>                       # hunks come from @
jjc fold --from <source-rev> a1b --into <target-rev>   # from another revision
```

`jjc fold` abandons the source as soon as its last hunk leaves, so don't chase a fold with `jj abandon` — jj answers `Revision doesn't exist`. With the default source that commit is `@`, and jj moves the working copy to a fresh empty change: read the ids from `jj log` before the next command.

**Sub-hunk selectors (`#N`, `@range`) need a hunk with distinct change atoms** — separate added and removed regions. A pure insertion (a contiguous block of new lines) is a **single** atom, and the selectors can't subdivide it:

- `a1b#1` selects that one atom — the *whole* insertion, not a part of it
- `a1b#2` (or higher) errors: `Change atom #N not found in hunk`
- `a1b@15-20` is accepted but snaps to the whole atom — the entire insertion moves, not just lines 15–20

So `jjc pick` can only relocate a monolithic insertion wholesale. To carve out *part* of one, use a route from "Splitting a monolithic insertion" below. Whatever the selector, `jjc hunks` or `jj diff -r` the result before building on it — verify, don't assume.

`jjc pick` hands the **original change id to the picked hunks** and mints a fresh one for the remainder (jjc 0.1.0). That is the wrong way round for extracting a preparatory refactor, where the feature should keep its id; Route A under "Splitting a monolithic insertion" (`jj split -B`) leaves the id on the remainder.

If `jjc` is not available, check [line-level-split-fallback.md](line-level-split-fallback.md) — it has installation instructions (ask the user first) and a manual `jj split --tool` fallback.

## Moving Hunk-Level Changes Between Commits

To move specific hunks from commit X into commit Y:
```bash
# With jjc — one step:
jjc fold a1b --into <target-rev>

# Without jjc — two steps:
# 1. Split to isolate the hunks (see fallback doc)
# 2. jj squash --from <split-result> --into <target> -u
```

**New work that belongs in an earlier commit**: make the edit at the top of the stack (`@`), then move it down. Don't `jj edit <earlier-commit>` to write it there directly — early commits often have an incomplete `.gitignore` (build dirs not yet ignored), so editing there can pull build artifacts into the commit. The top of the stack has the full `.gitignore` and avoids the trap. `jj new <earlier-commit>` for a hand-written fix has the same exposure: the working copy is snapshotted there, so run `jj st` right after and discard stray files before you edit.

First, check how far down the owner is. The cost of a fold is the number of resolutions, not the length of `conflicts()`: a conflict is a marker that says "broken from here up", and resolving the lowest one usually clears the whole chain (see "Resolving Conflicts in a Stack" in [conflicts.md](conflicts.md)). It costs more only when a commit above rewrote the same lines again. A far owner raises the odds of that. An owner outside the commits this task created leaves two choices: keep the fix as its own commit on top, or ask before widening the task. Never fold into a nearer commit that didn't introduce the line, whatever it saves in resolutions.

Start with `jj absorb` — built in, no arguments, no jjc. It annotates the lines each hunk in `@` touches, sends the hunk to the mutable ancestor that last changed them, and rebases the rest of the stack. A hunk that spans lines owned by two different commits, or a hunk it cannot place, stays in `@` untouched. Absorb never guesses.

```bash
jj absorb                        # distribute @ into the commits that own the lines
jj log -r 'conflicts()'          # must be empty — see below
jj diff                          # whatever absorb couldn't place is still here
jj absorb --into <change-id>     # restrict destinations to these ancestors (a split-ownership hunk still stays)
```

Before absorb or fold, look past the line itself: `jj file annotate` the neighbouring lines of the same expression, and `jj file search -n -r <owner> -p '<symbol>'` to confirm the receiver has the symbol the hunk touches at all. One owner — the fold is clean. Different owners — the receiver conflicts whichever route you take, so decide now whether the fix is worth a resolution (see below). A comment above a line that a later commit renames is the same case.

Absorb applies each hunk with a three-way merge, so if the lines *around* the fix were rewritten by an intermediate commit, the destination gets a conflict instead of a clean edit. `jjc fold` conflicts on the same case, so it is not a fallback here. Check `conflicts()` right after. If it's non-empty, two ways out:

- Resolve in the destination with the `jj new <target>` + edit + `jj squash` workflow from [conflicts.md](conflicts.md). The `absorbed changes` side holds the edit, but its neighboring lines belong to later commits, so write the target's intended content by hand rather than keeping a side.
- `jj op revert <absorb-op-id>` (see Recovery under Safety) and keep the fix as its own commit.
- If the fix is a deterministic text edit (a renamed word, a corrected line), skip the merge entirely: `jj run -r '<origin>::@' --restore-descendants` applies it to every revision in the range and cannot conflict. See "Rewriting a Line Across a Stack".

Hunks absorb left in `@` because ownership was split go down with `jjc fold <hunk> --into <target>`, one target each.

## Splitting a monolithic insertion (jjc can't)

When the piece you want to extract lives inside a single insertion hunk, `jjc pick` moves the whole thing (see the selector caveat above). Two routes carve out a part — pick by which costs less thought, not by tool loyalty.

**Route A — `jj split --tool` with `-B`**, when the piece is already clean lines you'd rather not retype:

```bash
jj split -r <change> --tool <script> -B <change> -m "<extracted part>"
```

Pass `-m` — without it, `jj split` opens the editor for the extracted commit's description and hangs a headless session (same trap as `jj squash` without `-u`).

The tool script builds the tree holding only the extracted part (the `$1`=left read-only / `$2`=right writable protocol is in [line-level-split-fallback.md](line-level-split-fallback.md)). Two properties make this the reliable route:

- `-B` inserts the extracted part **before** the original change, and the **remainder keeps the original change-id** — jj prints `Remaining changes: <id>`. Descendants and any references to the change don't churn.
- It lands **without conflicts by construction**: the extracted parent is exactly the content descendants already build on.

**Route B — insert an empty parent and retype**, when the piece is small enough to reproduce by hand:

1. `jj new --insert-before <feature>` — the empty change becomes the parent; you land in it.
2. Reproduce the extracted part by ordinary editing. No tooling.
3. Describe it. The feature rebases onto the new parent automatically.

The rebase outcome depends on the retype and on what the feature does next to it:

- Retyped **byte-identically**, and the feature's remaining edits sit elsewhere: jj rebases the feature clean — the duplicate evaporates, no conflict.
- Retyped byte-identically, but the feature also edits the retyped lines or their neighbours (renames a call and adds a line under it): one conflict on those lines. The rebased revision already holds the retyped part plus the feature's edit, so keep that side — read the marker header for the role, it is normally `:theirs`. Keeping the parent's version would drop the feature's edit.
- Retyped with a **difference** (a stray space, a reordered line): one conflict where the two overlap, and no side is right. Fix the parent until it matches the original byte for byte; jj re-rebases the feature and the conflict disappears or reduces to the case above.

In every case, confirm with the tree-identity check below.

**Decision rule**: hunk tools relocate pieces that already exist as clean hunks; anything retypeable is cheaper retyped. Caveat for Route B: `jj new --insert-before` lands the working copy on the target's parent — if that's early history with an incomplete `.gitignore`, build artifacts on disk get snapshotted into the new parent (the empty commit is no protection). `jj st` right after inserting and discard any stray files before you edit.

## Folding a replacement into what it replaced

Change B replaced the mechanism change A introduced, and B should disappear into A so the log tells a straight path.

- **B is A's child**: `jj squash --from B --into A -u`, usually clean.
- **Commits in between**: `jj squash --from B --into A -u` works but costs two resolutions — A conflicts, and resolving A conflicts C — because B is addressed to two owners. Most of it rewrites A's code; one hunk rewrites what an intermediate C built on top. The sign: B touches symbols A does not have yet. One resolution instead (verified on 0.45):
  1. `jj new A` (mind the `.gitignore` caveat above) and write A's final form by hand, without C's contribution.
  2. `jj squash`. C now conflicts.
  3. Resolve C with the `jj new C` + edit + `jj squash` workflow from [conflicts.md](conflicts.md), writing C's intent on top of the new A — that is the part of B addressed to C.
  4. B is now `(empty)`: `jj abandon` it; its descendants rebase onto its parent by themselves.
  5. `jj new <tip>` puts the working copy back on top. Tree identity holds at the end.
- **Two such folds at once**: if one fold removes code that uses what the other deletes, do that one first. Otherwise the intermediate commit references a symbol that no longer exists and conflicts on it.
- **Separate commit before the receiver, or fold into it?** The build decides, not taste: if the piece being moved calls a symbol the receiver itself introduces, a separate commit before it won't compile.
- **Attempts hanging on the removed form.** A fold that removes a form from every revision can destroy the premise of a preserved failed attempt that targeted it: nowhere left to rebase it to. Look for failed-attempt children on the shape you are about to delete (`jj log -r 'descendants(A) & subject(substring:"Failed attempt:")'`, A being the change you are folding into) and name that cost up front — deleting a preserved attempt is the user's decision, not the agent's.

Afterwards reread the surviving body. In the merged history the replaced mechanism never existed, so a sentence on why it fell short now argues with a ghost: cut it.

## Reordering Changes

To move a change to a different position in history:
```bash
# Move change X to come right before change Y (Y becomes child of X)
jj rebase -r <change-id> --before <target-id>

# Move change X to come right after change Y (X becomes child of Y)
jj rebase -r <change-id> --after <target-id>
```

With `-r`, only the specified change moves — its descendants are rebased onto its former parent, filling the "hole".

## Inserting a New Change at a Position

Reordering moves an *existing* change. To create a *new* change at a specific point in history, use `jj new` with insertion flags — they make a new (empty, editable) commit at the position and rebase descendants automatically:

```bash
jj new --insert-before <rev>   # new commit becomes parent of <rev>; descendants rebase up
jj new --insert-after <rev>    # new commit between <rev> and its children
jj new --insert-after A --insert-before D   # combine for an exact slot
```

The common case is laying a preparatory commit (refactor, formatting) *under* current work: `jj new --insert-before @`. The new commit becomes `@`; fill it in, and your prior work ends up rebased on top. If `@` was an empty, undescribed change, jj abandons it as it moves you — so finish with `jj new <tip>` to get back to the clean state the workflow expects. This is cleaner than the antipattern of creating a sibling and copying content over by hand (`jj new <parent>` + `jj restore` + `jj abandon`).

One caveat: if the rebased descendant references names you change in the inserted commit (e.g. a function renamed in the refactor), it will break compilation after the rebase. That's a local fix in the descendant — not a reason to move the content manually.

## Linter and Formatter Results

Formatter/lint fixes are **not separate logical work** — they belong in the change that introduced the code, not in a commit of their own.

**Single change** — fixes are in `@`, original work in parent:
```bash
jj squash    # folds @ into parent, keeps parent's description
```

**Across a stack of changes** — use `jj fix`, not a manual per-commit pass. It runs the configured tool over a revision and all its descendants parent-first, recreating each commit with the fix applied. It **never creates new conflicts**: each descendant gets the same tool applied to its own version of the file.

```bash
# Configure the tool once (repo or user config). The tool reads stdin,
# writes stdout; $path expands to the file's repo path:
#   [fix.tools.rustfmt]
#   command  = ["rustfmt", "--emit=stdout"]
#   patterns = ["glob:'**/*.rs'"]

jj fix -s <earliest-change-id>   # fix this rev + all its descendants
jj fix                           # default revset: reachable(@, mutable())
jj op show -p                    # review what fix changed
```

**Gotchas:**
- Tools must read **stdin → stdout**. Many formatters default to in-place editing — pass the stdout flag explicitly (`rustfmt --emit=stdout`, `black -`, `prettier --stdin-filepath $path`). The real file path is *not* on disk for the tool.
- Pass the config path explicitly if the tool needs it — it can't infer project config from a stdin stream.
- Output must be **deterministic**: jj dedupes identical file content across commits and runs the tool only once.

Editing deep history is cheaper than it looks — cost scales with *line overlap*, not the number of descendants. jj rebases descendants automatically; you only do manual work where a descendant actually touches the same lines `jj fix` rewrote.

**No `fix.tools` config, or the formatter only edits in place** — use `jj run` with `--restore-descendants`. It checks each revision out into a private working copy, runs the command there, and records the resulting tree as that revision's new content. The formatter sees real files on disk, so any tool works unmodified, and the result is the same as `jj fix`: no conflicts, each revision keeps its own diff, only formatting changes.

```bash
jj run -r 'reachable(@, mutable())' --restore-descendants -- cargo fmt
jj run -r '<earliest-change-id>::@' --restore-descendants -- prettier --write .
jj op show -p                    # review
```

Two rules:
- **`--restore-descendants` is mandatory.** Without it `jj run` rewrites each revision independently and then *rebases the diffs* onto the reformatted parents — every overlapping line becomes a conflict. That propagation is what `jj run -- cargo fix` relies on; a formatter must not have it.
- **The revset must reach `@`.** A descendant outside the revset keeps its *content*, which means the first commit above the range silently absorbs a diff that reverts the formatting. `reachable(@, mutable())` (the `jj fix` default) or `<earliest>::@` both cover the whole stack; a still-empty `@` after the run confirms it.

Both review diffs, after `jj fix` and after `jj run`, can show conflict markers on removed lines for a rewritten revision whose parent was rewritten too (headed `Resolved conflict in <file>` in jj's default diff format, as removed `<<<<<<<` lines in git format). They belong to the old version rebased onto the new parents, not to the result; `jj log -r 'conflicts()'` is the check.

A command that fails in one revision aborts the whole run: nothing is rewritten, not even the revisions where it succeeded. A fixer that fixes files and still exits non-zero on what it couldn't fix (`ruff check --fix .`, `eslint --fix .`) needs `--keep-changes`: every revision keeps the edits. jj still exits 1 with `failed N time(s)`; that is the tool's verdict, not a failed run, so review with `jj op show -p` rather than reverting or retrying (verified on 0.48). The flag also keeps whatever a crashing tool left half-written, so use it only for a tool whose non-zero exit means leftover findings.

Never run a git-based hook runner (`pre-commit`, `prek`) under `jj run`, despite the `pre-commit` example in `jj run --help` and the 0.48 release notes. In a colocated repository git reports the main repository as its top level from inside the private checkout, so the runner edits the working copy of `@`, not the revision, whatever `jj run` reports; `--keep-changes` does not help. Without colocation git finds no repository (unless the workspace sits inside another git checkout) and the run fails. If it already ran, `jj diff` shows the stray edits in `@`. Take them back from the commit `@` was before the runner, the second line of `jj evolog -r @ --no-graph -T 'commit.commit_id() ++ "\n"'`, read before any file edit or command that rewrites `@`, since each adds a line on top: `jj restore --from <that id> <paths the runner touched>`. A plain `jj restore <path>` would also drop uncommitted work of your own in those files.

If `jj run` fails with `failed to checkout the commit` before running the command, rerun it with `--clean`, which checks every revision out from scratch. It is an open upstream bug (jj-vcs/jj#10249) that can hit a revision sharing no file path with the one checked out just before it (its parent within the run, or the last revision of an earlier run), such as a commit that renames the only file. The "Every commit builds" check under Safety hits the same error and takes the same flag.

Prefer `jj fix` when it is already configured — it dedupes identical file content across commits and runs the tool once per unique blob, where `jj run` checks out and runs once per revision.

## Rewriting a Line Across a Stack

When the word to change sits in a line that later commits rewrote, `jj absorb` and `jjc fold` both conflict (see "Moving Hunk-Level Changes Between Commits"). Run the replacement over the range from the commit that introduced the line up to `@` instead. Same command as the formatter route above, and both rules there hold: `--restore-descendants` is mandatory and the revset must reach `@`. Every revision that still carries the old wording gets the same edit, no conflicts, and the net change lands in the origin's diff.

```bash
jj run --root -r '<origin-change-id>::@' --restore-descendants -- perl -pi -e 's/old wording/new wording/g' path/to/file
jj run --root -r '<origin-change-id>::@' --restore-descendants -- perl -0777 -pi -e 's/line one\nline two/replacement/' path/to/file   # slurp the file for a pattern spanning lines
```

`--root` runs the command from the workspace root in every checkout, so the path means the same as in `jj file search`. `/g` catches a line that carries the word twice. perl rather than `sed -i`: the latter needs a backup suffix on macOS.

The pattern must match only the line you mean. `jj run` rewrites every occurrence it finds in the range, including one an earlier commit put there, and that rewrite surfaces as a hunk in the origin over a line the origin never wrote.

Before the run, in this order:

1. **Look for a rename.** A rename in the range goes through silently: in a revision without the file perl prints `Can't open` and exits 0, so the run succeeds, and the renaming commit now deletes the file with the new wording and adds it under the new name with the old one. `jj log -r '<origin>::@' -s path/to/file` lists every commit that touches the path; a rename shows there as `D`. For each `D`, `jj diff -s -r <that commit>` names the new path: `R {old => new}` (a shared directory prefix stays outside the braces: `R d/{old => new}`), or an `A` next to the `D` when the commit also rewrote the file too much for jj to see a rename; if it adds several files, `jj diff -r <that commit>` shows which one carries the content. Pass both paths to perl and to the checks below, and keep the range at `<origin>::@`: perl skips whichever file a revision lacks. Repeat the log for each new path until it shows no `D`: a file renamed twice needs all three paths. A `D` with no `A` is a plain deletion and needs nothing.
2. **Check the pattern.** `jj file search -n -r '<origin>-' -p 'old wording' path/to/file` must return nothing, and `jj file search -n -r <origin> -p 'old wording' path/to/file` must return exactly the line you mean. A path that does not exist yet at the origin or its parent prints `No matching entries for paths`; that is expected. A merge origin makes `<origin>-` ambiguous; name the parent.

If the run stops with `failed to checkout the commit`, rerun it with `--clean` (see "Linter and Formatter Results"). After the run, `jj file search -n -r @ -p 'old wording'` over the whole tree must show no occurrence you meant to change. It catches a rename the steps above missed, if the file survives to `@`. If it shows one, rerun the same command with the missed path added; revisions already rewritten don't change.

## Safety

**Before** any split or move:
```bash
jj op log -n 1                              # record the op id; Recovery reverts what comes after it
jj log --no-graph -r <tip> -T 'commit_id'   # record the tip COMMIT hash (see tree identity)
```

**After** any split or move — verify both halves:
```bash
jj log                          # check commit graph looks correct
jj diff -r <first-change-id>    # verify first commit has intended changes
jj diff -r <second-change-id>   # verify second commit has the rest
```

**Tree identity** — surgery that only *reorganizes* history (split, move, reorder, insert-parent + retype) must leave the final tree untouched. Diff the tip hash you recorded against the new tip:
```bash
jj diff --from <old-tip-commit> --to @   # must be empty (@ = the new tip)
```
Use the **commit hash** you recorded, not the change-id: the change-id now points at the rewritten commit, so it can't see what moved. An empty diff means the reorganization was sound. Run it right after the move, before touching descendants: it is the only cheap detector of a duplicated block — a block a descendant re-adds in another spot compiles and passes tests, and shows up only as a few extra lines against the recorded tip. A conflicted tip shows conflict markers instead of a diff, so resolve them first; then the check is the final word, not the early one. Re-run it after any follow-up `jj describe` — that's tree-neutral, so it must stay empty. This check does **not** apply when the surgery is meant to change content (extract-and-drop, a genuine edit) — there the tree *should* differ.

**Every commit builds** — tree identity proves the *tip* is intact; it says nothing about the intermediate commits, and a split or reorder can leave one that doesn't compile. `jj run --ignore-changes` checks each revision out into a private working copy and runs the command there, without rewriting anything:
```bash
jj run --ignore-changes -r '<earliest-change-id>::@-' -- cargo check
jj run --ignore-changes -r '<earliest-change-id>::@-' -- npm test
# @- : the empty working copy has nothing to build
```
It stops at the first failing revision and names it (`Failed revision: <id>`), exit code 1. A command that prints nothing gives no per-revision evidence of having run; trust the exit code, or have the command echo a marker so each revision shows up in the output. Add `--ignore-errors` to see every failure in one pass — but then the exit code is 0 regardless, so read the output for the verdict. The working copy under `.jj/run/` is reused between runs, so incremental builds stay incremental; `--clean` starts each revision from a fresh checkout when stale artifacts are the suspect, or when a checkout fails (see "Linter and Formatter Results"). Run this after any reorganization of a stack; it is what makes each commit an honest bisect point.

**Recovery** — if something went wrong, revert that operation by its id:
```bash
jj op log -n 10            # the surgery sits above the op id recorded in Before
jj op revert <op-id>       # apply its inverse on top of everything since
```

Pick the operation by its `args:` line (`args: jj split a.txt -m '…'`) and its workspace (`default@`), not by position: snapshots and another session's operations land in between. A route of several surgery operations is reverted newest first, one `jj op revert` each. Between the reverts a change snapshotted after the surgery can show up as divergent; finish the reverts before acting on it, the last one clears it.

Not `jj undo`: it reverts the latest operation in the repository, and that is often not the surgery. Any jj command run after the surgery that finds a changed file records a `snapshot working copy` first, and `jj undo` takes that snapshot back while the surgery stays. The files on disk go back with it: whatever that snapshot recorded, edits and new files since the jj command before it, is reverted or deleted; `jj redo` right away brings it back. With a second workspace the latest operation can be another session's: jj refuses to undo it. `--allow-cross-workspace` would take back that session's work; never pass it.

`jj op revert` keeps what came after the surgery. A file snapshotted after a reverted split stays in `@`, now a commit of its own on top of the restored one, with the same description. `jj squash -u` folds it back when the edit belongs to the original. Then `jj diff --from <recorded-tip-commit> --to @` shows only the files edited after the surgery.

This is the only permitted way back from a surgery operation; the rule is under Anti-patterns in SKILL.md.

## Tags

A tag is a name pinned to a commit: a release the user asked to mark, a milestone in the tree. This skill never pushes tags; publishing is the user's step.

```bash
jj tag set v1.2.0 -r <change-id>              # create (defaults to @ — see below)
jj tag list
jj tag set v1.2.0 -r <other-id> --allow-move  # move; without the flag jj refuses
jj tag delete v1.2.0
jj new v1.2.0                                 # a tag name resolves like a bookmark in revsets
```

Two consequences:

- **A tagged commit and all its ancestors become immutable**, because `tags()` is part of the default `immutable_heads()`. Any command that rewrites one of them fails with `Commit … is immutable`. Immutability is the point of a release tag, so **tag after reorganizing history, not before**. Never use a tag as a checkpoint on a working stack; the op log and a recorded commit hash (Safety above) do that without freezing anything. Moving or deleting the tag restores mutability; don't reach for `--ignore-immutable`.
- **Tagging `@` moves the working copy.** `@` cannot be immutable, so jj creates a fresh empty commit on top. Always tag the described commit (`@-` or its change id), not the empty working copy.


