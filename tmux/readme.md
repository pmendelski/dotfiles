# Tmux

## Tmux basics

- Every tmux process is called a session.
- Session have multiple windows.
- Windows have multiple panes.
- Every pane is like a separate terminal.

## Keybindings

### Who owns a key

The first key tells which program listens:

| First key               | Owner | Used for |
|-------------------------|-------|----------|
| `F1`–`F4`               | program in the pane | its own panels, e.g. [nvim](../nvim/readme.md#panels); nothing in a shell |
| `F5`–`F12`              | tmux | popups, the same in every pane |
| `C-a` …                 | tmux | managing and finding sessions, windows and panes |
| `A-<Arrow>`, `A-o`, `A-i` | tmux | moving between panes |
| `Space` …               | nvim | editor commands |
| `C-`, other `A-`        | program in the pane | editing and moving inside it |

Rules for a new keybinding:

1. One function has one key per program. A new key replaces the old one.
2. A key never changes its owner depending on what runs in the pane. tmux cannot see
   nvim over ssh. Exception: scrolling (`PageUp`, `S-Up`), where the action is the same.
3. An F-key toggles a panel. One of tmux has to be useful in every pane.

### Popups

The same key closes the popup, another one switches it to the other tool.

| Keybinding    | Action |
|---------------|--------|
| `F5`          | **shared terminal**, the same one in all windows (custom) |
| `F6`          | **terminal of this window**, starts in the pane's directory (custom) |
| `F7`          | **lazygit** in the pane's directory; closing the popup ends it (custom) |
| `F8`          | **process monitor**: the first installed of btop, btm, htop, top. The same one in all windows, runs from the first `F8` until you quit it, so its graphs keep the history (custom) |
| `F12`         | **keybinding reference** (custom) |

### Base keybindings

| Keybinding    | Action |
|---------------|--------|
| `C-a`         | **prefix** for most other tmux keybindings (original from `C-b`) |
| `C-[`         | **copy Mode** enters copy mode |
| `:`           | **command mode** |
| `C-a z/Z`     | **zen mode** toggle (Z hides status) |
| `C-a X`       | **kill-server** (custom) |

### Sessions

| Keybinding    | Action |
|---------------|--------|
| `C-a s`       | **list** sessions |
| `C-a S`       | **new** session (custom) |
| `C-a D`       | **kill** session (custom) |
| `C-a d`       | **detach** from session |
| `C-a $`       | **rename** session |
| `C-a )`       | **next** session |
| `C-a (`       | **previous** session |

```
tmux                # Create new session
tmux new -s <name>  # ... with name
tmux attach         # Attach to last session
tmux a -t <name>    # ...with name
tmux ls             # list sessions
tmux kill-session -t myname
```

### Windows

| Keybinding    | Action |
|---------------|--------|
| `C-a w`       | **worktree** sessions (custom, see below) |
| `C-a c`       | **create** new window |
| `C-a &`       | **kill** window |
| `C-a ,`       | **rename** window |
| `C-a .`       | **reorder** window |
| `C-a <num>`   | **go to <num>** window |
| `C-a n`       | **next** window |
| `C-a p`       | **previous** window |
| `C-a l`       | **toggle** last active window |

### Panes

| Keybinding    | Action |
|---------------|--------|
| `C-a "`       | **split** vertically |
| `C-a %`       | **split** horizontally |
| `C-a x`       | **kill** pane |
| `A-<Arrow>`   | **go to** pane (custom, `C-a <Arrow>`); in a single pane left/right go to the program, e.g. word jumps |
| `C-a q`       | **go to** pane by index |
| `C-a o`       | **go to** next pane |
| `C-a-<Arrow>` | **resize** current pane |
| `C-S-<Arrow>` | **move** current pane (custom, `C-a }/}{`) |
| `C-a ;`       | **toggle** last active pane |
| `C-a z`       | **maximize/minimize** pane in same window |
| `C-a !`       | **move to a separate window** |
| `C-a _`       | **sync all panes** (custom) |

### Worktree sessions

`C-a w` lists the git worktrees of the current pane's repo. A worktree opens as either:

- a **session** (`repo` for the main worktree, `repo@<branch>` for the others) with `nvim`, `ai` (claude)
  and `build` windows. Switching the session switches all of them at once. For manual work.
- a light **AI window** (`⎇<branch>`) in the current session, running claude. For agents.

Override the session windows in `~/.tmux-worktree-windows`, one `<window-name> [command]` per line.
The `ai` line also sets the command of AI windows.

| Key     | Action |
|---------|--------|
| `enter` | **open**: the worktree's session, else its AI window, else a new session |
| `alt-n` | **new** worktree from the selected one (`git tree create`), opened as a session |
| `alt-c` | **new** worktree from the selected one, opened as an AI window |
| `alt-s` | **sync** (`git tree sync`): rebase onto its base branch |
| `alt-a` | **apply** (`git tree apply`, run from the base branch's worktree), then close its session and windows |
| `alt-d` | **discard** (`git tree discard`), then close its session and windows |
| `alt-x` | **close** its session and windows, the worktree stays |

Markers: `▶` you are here, `●` open session, `◆` AI window(s) only, `○` not open.
`+ahead -behind` counts commits against the base branch, yellow when behind: sync before apply.

Sessions and windows created here get `WORKTREE_NAME` and `WORKTREE_PORT_OFFSET`
(0 for the main worktree, 1-999 derived from the branch), so parallel builds can avoid clashes,
e.g. `PORT=$((3000 + WORKTREE_PORT_OFFSET))`.
The AI panes picker (`C-a a`) shows `session:window`, so a waiting agent tells which worktree it belongs to.

### Pane pickers

Popups listing windows/panes, newest activity first, with a live preview.
Typed words must match exactly (`'word` for a fuzzy match). `ctrl-s` toggles the sort
between recency and alphabetical (the prompt shows which), `S-←↑↓→` scrolls the preview,
`C-/` moves it, `enter` jumps to the pane.
Markers: `▶` the pane/window the finder was opened from, `•` others in the same session.

| Keybinding    | Action |
|---------------|--------|
| `C-a f`       | **windows** of the current session, by name |
| `C-a F`       | **windows** of all sessions, by `session:index name` (`_` sessions hidden) |
| `C-a a`       | **AI** panes (claude, agy); waiting ones first |
| `C-a v`       | **nvim** panes, with the working directory and opened files |
| `C-a h`       | **ssh** panes, with the remote host |

### Misc

| Keybinding    | Action |
|---------------|--------|
| `C-a t`       | **big clock** |
| `C-a ?`       | **show keybindings** |


## Copy mode

Copy mode opens new vim like features.

| Keybinding    | Action |
|---------------|--------|
| `C-a [`       | **copy mode start** |
| `C-a ]`       | **paste the most recent copied buffer** |
| `C-a =`       | **select buffer** to paste |
| `C-a +`       | **delete recent buffer** |

### Copy and paste

Copy and paste using [vi bindings](https://awhan.wordpress.com/2010/06/20/copy-paste-in-tmux/)

1. `C-a [` enter copy mode, move to selection start
2. `Space` start visual selection (like in vim) move to selection
  - `Shift-v Space` to select whole lines
  - `v Space` to start rectangular selection
3. `y` copy selection to tmux buffer or to system clipboard
4. `C-a ]` paste last buffer or `C-a =` to select specific buffer

Copy and paste using mouse

1. Left click and drag to select desired text (do not release the button)
2. Press `y`to copy selection to tmux buffer or to system clipboard
3. Paste where needed

## Plugins

### Tmux yank

[Tmux Yank](https://github.com/tmux-plugins/tmux-yank) - Enables copying to system clipboard.

| Keybinding    | Action |
|---------------|--------|
| `C-a y`       | **copy text from command line** |
| `C-a Y`       | **copy current working directory** |

Copy mode keybindings

| Keybinding    | Action |
|---------------|--------|
| `y`           | **copy to clipboard** |
| `Y`           | **pasting selection to the command line** |

### Tmux open

[Tmux Open](https://github.com/tmux-plugins/tmux-open) - Opens highlighted selection directly from Tmux copy mode.

Copy mode keybindings

| Keybinding    | Action |
|---------------|--------|
| `o`           | open highlighted selection with the system default program |
| `C-o`         | open a highlighted selection with the `$EDITOR` |

### Tmux copycat

[Tmux copycat](https://github.com/tmux-plugins/tmux-copycat) - Easy search and select.

Copy mode keybindings

| Keybinding    | Action |
|---------------|--------|
| `C-a /`       | regex search |
| `C-a C-f`     | simple file search |
| `C-a C-g`     | search file in `git status` result |
| `C-a A-h`     | search SHA-1 hashes in `git log` result |
| `C-a C-u`     | search URLs |
| `C-a C-d`     | search numbers |
| `C-a A-i`     | search IPs |

**Copycat mode** bindings

| Keybinding    | Action |
|---------------|--------|
| `n`           | jumps to the next match |
| `N`           | jumps to the previous match |

### Tmux logging

[Tmux Logging](https://github.com/tmux-plugins/tmux-logging) - Adds ability to log tmux pane to a file.

All log files are saved in `~/.tmux/tmp/logging` directory.

| Keybinding    | Action |
|---------------|--------|
| `C-a Shift-p` | toggle logging current pane |
| `C-a Alt-p`   | textual screenshot of a current pane |
| `C-a Alt-Shit-p` | saves whole history |
| `C-a Alt-c` | clear pane history |

### Tmux prefix-highlight

[Tmux Prefix Highlight](https://github.com/tmux-plugins/tmux-prefix-highlight) - Add status placeholder for prefix/copy mode.

### Tmux fzf url

[Tmux fzf url](https://github.com/wfxr/tmux-fzf-url) - A tmux plugin for opening urls from browser quickly without mouse.

| Keybinding    | Action |
|---------------|--------|
| `C-a u` | fzf visible urls |

# Credits
- http://www.hamvocke.com/blog/a-guide-to-customizing-your-tmux-conf/
- http://lukaszwrobel.pl/blog/tmux-tutorial-split-terminal-windows-easily
- https://leanside.com/2014/01/copy-paste-in-tmux/
