# Issue tracker: Forgejo

Issues and specs for this repo live as Forgejo issues (e.g. on Codeberg or a self-hosted instance). Use the [`fj`](https://codeberg.org/forgejo-contrib/forgejo-cli/) CLI for all operations. These commands were written against `fj` v0.7.0; if one fails, check `fj <command> --help`.

## Conventions

- **Create an issue**: `fj issue create "<title>" --body "..."`, or `--body-file <path>` for multi-line bodies (write the body to a temp file first). Omitting both opens an editor, so always pass one. `fj issue create` cannot set labels: apply them afterwards (see **Apply / remove labels**). If the repo disables blank issues, pass `--template <name>` (`fj issue templates` lists them).
- **Read an issue**: `fj issue view <number>` for the title and body, then `fj issue view <number> comments` for the comments.
- **List issues**: `fj issue search [query] --state open --labels <label> --assignee <user>`. Output is human-readable only (no JSON); pass `--all` to skip paging.
- **Parent / child**: Forgejo has no sub-issues. Put `Part of #<parent>` at the top of the child body, and add the child to a task list (`- [ ] #<child>`) in the parent body (`fj issue edit <parent> body`).
- **Blocking**: Forgejo's **native issue dependencies**, the canonical, UI-visible representation. Add an edge with `fj issue depend add <child> <blocker>...` (the child depends on the blockers); list it with `fj issue depend list <child>`. If dependencies are disabled on the repo, fall back to a `Blocked by: #<n>, #<n>` line at the top of the child body. A ticket is unblocked when every blocker is closed.
- **Comment on an issue**: `fj issue comment <number> "..."`, or `--body-file <path>`.
- **Apply / remove labels**: `fj issue edit <number> labels --add "<label>"` / `--rm "<label>"`. `fj` cannot create labels; if a label is missing, ask the user to create it in the repo's web UI (Issues → Labels).
- **Assign**: `fj issue assign <number> <username>`; get your own username with `fj whoami`.
- **Close**: `fj issue close <number> --with-msg "..."` posts the explanation and closes in one step.

Infer the repo from `git remote -v`; `fj` does this automatically when run inside a clone (use `-R <remote>` to pick a remote other than the default). Check you're logged in with `fj whoami`; if not, tell the user to run `fj auth login`.

File issues only into the user's own repo. In a fork, the default remote may point at the upstream parent, so before the first `fj issue create` of a session, check the target with `fj repo view` and confirm it with the user if it is not their repo.

## Pull requests

- **Read a PR**: `fj pr view <number>` for the title and body, `fj pr view <number> comments` for comments, and `fj pr view <number> diff` for the diff.
- **Create a PR**: `fj pr create "<title>" --base <branch> --body-file <path>`. Prefix the title with `WIP: ` to open it as a draft.

Like GitHub, Forgejo shares one number space across issues and PRs, so a bare `#42` may be either: resolve with `fj pr view 42` and fall back to `fj issue view 42`.

## When a skill says "publish to the issue tracker"

Create a Forgejo issue.

## When a skill says "fetch the relevant ticket"

Read it as in **Read an issue** above.

## Wayfinding operations

Used by `/wayfinder`. The **map** is a single issue with **child** issues as tickets.

- **Map**: a single issue labelled `wayfinder:map`, holding the Notes / Decisions-so-far / Fog body, plus a task list of its child tickets (`- [ ] #<child>`) in map order.
- **Child ticket**: an issue with `Part of #<map>` at the top of its body, listed in the map's task list. Labels: `wayfinder:<type>` (`research`/`prototype`/`grilling`/`task`). Once claimed, the ticket is assigned to the driving dev.
- **Blocking**: see **Blocking** under Conventions.
- **Frontier query**: walk the map's task list in order. For each child, skip it if it is closed or has an assignee (`fj issue view <n> assignees`), or if any issue in `fj issue depend list <n>` (or its `Blocked by` line) is still open. The first remaining child wins.
- **Claim**: `fj issue assign <n> "$(fj whoami)"`, the session's first write. Check `fj whoami` prints just the username first; if it prints more, pass the username by hand.
- **Resolve**: `fj issue comment <n> "<answer>"`, then `fj issue close <n>`, tick the child in the map's task list, then append a context pointer (gist + link) to the map's Decisions-so-far.
