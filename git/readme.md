# Git Aliases

## Commit signing

Commits are signed with SSH keys (`gpg.format = ssh` in `.gitconfig_base`), not GPG.
SSH keys live in ssh-agent, so signing works without a passphrase prompt - also in
non-interactive shells (Claude Code, IDEs, cron), where GPG's pinentry fails.

Setup per key (once per machine, per GitHub account):

```sh
ssh-setup-git-signing id_ed25519                          # default account, ~/.gitconfig
ssh-setup-git-signing id_work ~/.gitconfig_work           # extra account via includeIf
```

It sets `user.signingkey`, adds the key to `~/.ssh/allowed_signers`, stores the passphrase
in macOS Keychain (loaded on every shell start) and copies the public key.
Then add the key on <https://github.com/settings/ssh/new> with **Key type: Signing Key**.
An Authentication Key entry is separate and does not verify commits, even for the same key.

Check: `git log --show-signature -1` should print `Good "git" signature`.

## Aliases

Aliases live in [`.gitconfig_aliases`](.gitconfig_aliases). Conventions:

- **One prefix per group**, so `git amend-<TAB>`, `git branch-delete-<TAB>` list the whole group.
- **Only non-trivial aliases**: multiple git commands or hard to remember flags.
  Single commands are typed in full - zsh autosuggestions bring them back from history.
- **Longer logic lives in scripts**: `~/.bash/scripts/git-<name>` runs as `git <name>`.
  Aliases like `tree-create = tree create` only add tab completion.

| Alias | Description |
|-------|-------------|
| **Amend** | |
| `amend` | Amend staged changes to the last commit |
| `amend-all` | Stage everything and amend it to the last commit |
| `amend-message MSG` | Change message of the last commit |
| **Commit** | |
| `commit-all [-m MSG]` | Stage everything (including untracked files) and commit |
| `commit-push [-m MSG]` | `commit-all` and push |
| `commit-fixup [REV]` | Stage everything and commit as a [fixup](https://robots.thoughtbot.com/autosquashing-git-commits) of REV (default: HEAD) |
| `commit-squash [REV]` | Same as a squash commit (lets you edit the message during rebase) |
| **Stash** | |
| `stash-all` | Stash everything, including untracked files |
| **Push** | |
| `push-force` | `--force-with-lease`: force push only if nobody pushed in the meantime. Refuses on the default branch |
| `push-force-main` | Same, without the main guard |
| `push-fix` / `push-fix-main` | `amend-all` + force push. Perfect for code review fixes |
| `push-forbid` | Block pushes to origin, fetch keeps working. Undo: `git config --unset remote.origin.pushurl` |
| **Undo** - working tree files are never touched | |
| `undo-add [FILE]` | Unstage files (all by default) |
| `undo-commit` | Undo the last commit, its changes stay staged |
| `undo-commit-and-add` | Undo the last commit, its changes stay unstaged |
| `undo-local-commits` | Undo all commits not pushed to upstream, their changes stay staged |
| **Drop** - changes working tree files, see [In case of emergency](#in-case-of-emergency) | |
| `drop-uncommitted` | Drop all uncommitted changes and untracked files |
| `drop-untracked` | Drop untracked files and directories (ignored files stay) |
| **Branch** - "main" below means the default branch, see `branch-default` | |
| `branch-default` | Default branch: `origin/HEAD`, else `main`, else `master` |
| `branch-delete-local [B]` | Delete branch (default: current, switches to main first). Refuses main |
| `branch-delete-remote [B] [REMOTE]` | Delete branch on remote (default: origin) |
| `branch-delete-both [B] [REMOTE]` | Both of the above |
| `branch-delete-merged` | Delete local branches merged into `origin/main` (no need to pull main first) |
| `branch-list-gone` / `branch-delete-gone` | Local branches whose upstream was deleted (usually merged PRs) |
| `branch-list-local-only` | Local branches that were never pushed, most recent first |
| `branch-cleanup` | The whole [cleanup procedure](#cleaning-up-forgotten-branches) |
| **Tag** | |
| `tag-last` | Last tag reachable from HEAD |
| `tag-delete-local [TAG]` | Delete tag (default: last tag) |
| `tag-delete-remote TAG [REMOTE]` | Delete tag on remote (default: origin). TAG is required |
| `tag-delete-both TAG [REMOTE]` | Both of the above. TAG is required |
| **File** - hide local changes of tracked files, e.g. a config you edit locally | |
| `file-hide FILE` / `file-unhide FILE` | Uses `--skip-worktree` (`--assume-unchanged` is only a performance hint and can be lost) |
| `file-hidden` | List hidden files |
| **Log** | |
| `log-short` / `log-graph` | Log in custom formats (see `[pretty]` in `.gitconfig_base`) |
| `log-blame FILE` | File history with diffs. [Better than git blame](http://blog.andrewray.me/a-better-git-blame/) |
| `log-author [AUTHOR] [ARGS]` | Commits of AUTHOR (default: you). For lazygit: commits panel, `<c-s>` → *Filter by author* |
| **Repo** | |
| `repo-init` | `git init` + initial commit of all files. Refuses inside an existing repo |
| `repo-root` | Print repository root directory |
| **Pull request** (GitHub) | |
| `pr-checkout N [REMOTE]` | Fetch PR N into branch `pr-N` and switch to it. Run again to update, also after a force push |

### Scripts

Located in [`bash/.bash/scripts`](../bash/.bash/scripts) (on `PATH`). Run `git <script> help` for details.

| Script | Aliases | Description |
|--------|---------|-------------|
| `git tree` | `tree-create`, `tree-list`, `tree-sync`, `tree-merge`, `tree-remove`, `tree-discard`, `tree-apply` | Feature worktrees, see below |
| `git nav` | `nav-prev-commit`, `nav-next-commit`, `nav-prev-tag`, `nav-next-tag` | Walk history one commit or tag at a time. `next-*` take a branch to walk towards, default: main |

### Feature worktrees

Each feature gets its own branch and directory in `<repo>/.worktrees/<name>`,
so several features (or agents) can work in parallel without stashing.
`.worktrees/` is added to `.git/info/exclude` when not ignored already.

```sh
git tree-create feature-x       # branch + worktree from the current branch
cd .worktrees/feature-x         # ...work and commit there...
cd -
git tree-list                   # base branch, +ahead -behind and state of each worktree
git tree-sync feature-x         # rebase onto the base branch (no name: the worktree you are in)
git tree-apply feature-x        # squash-merge into the base branch, remove worktree and branch
```

- `tree-merge` squash-merges into the current branch. It refuses when either checkout has
  uncommitted changes and asks when the current branch is not the one the feature started from.
  The commit message lists the squashed commits.
- `tree-sync` rebases, so the branch stays a clean series of commits. It refuses on uncommitted
  changes and stops on conflicts, to be resolved in the worktree (`git rebase --continue`).
- `tree-remove` keeps the branch and refuses to remove a worktree with uncommitted changes.
- `tree-discard` removes worktree and branch, asking before uncommitted changes or unmerged commits are lost.

In tmux, `C-a w` opens a worktree picker with one tmux session or AI window per worktree,
see [tmux](../tmux/readme.md#worktree-sessions).

#### Parallel agents

Agents sharing one checkout see each other's half-done changes: one agent's failing tests
are often another agent's work in progress. Give each agent its own worktree (`C-a w`, `alt-c`):

1. Keep the main checkout clean, for integration only. `tree-merge` refuses to merge into a checkout
   with uncommitted changes, so one agent editing there blocks every apply.
2. One task per worktree. Small tasks in different areas conflict less.
3. Before applying, sync (`alt-s`, or the agent runs `git tree sync` and the tests itself).
   The agent knows its change best, so it resolves conflicts better than a squash-merge would.
4. Apply early (`alt-a`). The longer a worktree lives, the further it drifts from its base.

### Cleaning up forgotten branches

Run `git branch-cleanup`, or step by step:

```sh
git fetch --prune               # refresh remote state, marks deleted upstreams as [gone]
git branch-delete-merged        # 1. merged into origin/main: safe, reachable from main
git branch-list-gone            # 2. upstream deleted, usually merged PRs...
git branch-delete-gone          #    ...squash/rebase merges look unmerged to git, so this uses -D
git branch-list-local-only      # 3. never pushed: may hold work that exists nowhere else, review by hand
```

Deleted branches can be recovered for ~90 days: find the commit with `git reflog`, then `git branch NAME HASH`.

## Instead of aliases

Single commands worth remembering:

| Task | Command |
|------|---------|
| Short status | `git status -s` |
| Switch / create branch | `git switch B` / `git switch -c B` |
| Push a new branch | `git push -u origin HEAD` |
| Sync with upstream (`pull.rebase = true`) | `git pull` |
| Rebase on fresh main | `git pull origin main` |
| Squash branch commits | `git rebase -i main` |
| Commit only tracked files | `git commit -am MSG` (`commit-all` also adds new files) |
| Reset author of last commit | `git commit --amend --reset-author --no-edit` |
| Current branch | `git branch --show-current` |
| Find commit by message / content | `git log --grep=TEXT -i` / `git log -S TEXT` |
| Branches / tags containing a commit | `git branch -a --contains HASH` / `git tag --contains HASH` |
| Contributors | `git shortlog -sne` |
| Push / delete a tag | `git push origin TAG` / `git tag-delete-both TAG` |

## In case of emergency

When something goes wrong.
To undo most git commands use the [reflog](https://www.atlassian.com/git/tutorials/rewriting-history/git-reflog):

- Find a state in the reflog that is not compromised
- Reset back to it using `git reset --soft HEAD@{<THE_STATE_NUMBER>}`
