# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Critical Constraints

### Security — Public Repository
This repo is public on GitHub. **Never commit personal or sensitive information**: no real names, email addresses, API keys, tokens, hostnames, IP addresses, or anything that identifies specific machines or accounts. Machine-specific config belongs in the local override files (see [Local Overrides](#local-overrides--extension-points)), not in this repo.

### Cross-Environment Compatibility
These dotfiles run on **macOS, Ubuntu, and lightweight Linux distros** (VPS, Raspberry Pi). Shell scripts must not assume a specific OS or the presence of non-POSIX tools. Use `systype` detection (`_sysinit/`, `bash/.bash/plugins/systype.sh`) when branching on OS.

### Shell Compatibility
The primary shell is **zsh**, but everything must also load cleanly in **bash**. Zsh-only features (autosuggestions, syntax highlighting, advanced completions) are acceptable, but the bash layer must remain functional on its own. Never put zsh syntax in files sourced by bash.

## Repository Purpose

Personal dotfiles managed via symlinks. All config files live here and are symlinked into `$HOME` by `install.sh`.

## Common Commands

```sh
# Install/update dotfiles (symlinks everything to $HOME, safe to re-run)
./install.sh

# Update dependencies without re-symlinking
./install.sh -u

# Dry run (preview what would happen)
./install.sh -r

# Lint shell scripts and Lua files, scan for secrets
./check.sh

# Initialize OS packages and system config (macos | ubuntu | ubuntu-server | rpi)
./sysinit.sh macos
```

## Architecture

### Installation Model

`install.sh` is the single entry point. For each top-level directory (`bash/`, `zsh/`, `nvim/`, `tmux/`, `git/`, `common/`), it:
1. Runs that directory's `install.sh` (tool-specific setup, cloning deps)
2. Symlinks all `.*` files to `$HOME`
3. Backs up any pre-existing conflicts to `~/.dotfiles.bak`

Each component is self-contained with its own `install.sh` and sometimes `update.sh`.

### Shell Config Layering

**Bash is the foundation; Zsh extends it.** `zsh/.zsh/index.zsh` sources bash config first, then loads zsh-specific additions.

- **Bash entry point:** `bash/.bashrc` → loads `~/.bash/index.sh` → sources `lib/`, then `plugins/`, then `prompts/`
- **Zsh entry point:** `zsh/.zshrc` → loads `~/.zsh/index.zsh`
- **Plugin system:** `bash/.bash/plugins/` has ~33 optional scripts (fzf, git, kubectl, gcloud, etc.). Control via `bash_plugins` variable.
- **Zsh deps:** External plugins (zsh-autosuggestions, zsh-syntax-highlighting, etc.) are git-cloned into `~/.zsh/deps/` by `zsh/install.sh`

### Local Overrides / Extension Points

Do not modify the main dotfiles for machine-specific config. Use:
- `~/.bash_exports`, `~/.bash_aliases`, `~/.bash_functions` — per-machine bash overrides
- `~/.zsh_exports`, `~/.zsh_aliases`, `~/.zsh_functions` — per-machine zsh overrides
- `~/.dotfiles-ext/bash/` and `~/.dotfiles-ext/zsh/` — additional plugin directories
- `~/.zshrc_local` / `~/.initrc_local` — arbitrary local init code

### Key Components

| Directory | Purpose |
|-----------|---------|
| `bash/` | Bash config: `lib/` (core), `plugins/` (optional tools), `prompts/` (PS1) |
| `zsh/` | Zsh config extending bash; `deps/` for third-party plugins |
| `nvim/` | Neovim config using LazyVim framework |
| `tmux/` | Tmux config; prefix is `C-a`; plugins in `deps/` |
| `git/` | `.gitconfig_base` + `.gitconfig_aliases` (extensive alias set) |
| `common/` | Configs for bat, ranger, ghostty, lazygit, fd, ripgrep |
| `ai/` | AI agent CLIs: `claude/` (Claude Code settings, hooks, status line), `agy/` (Antigravity hooks, status line), shared `notify.sh` (desktop/Telegram; the tmux toast/tab tint is `tmux/.tmux/scripts/tmux-notify`, styled by `tmux-ui.sh`) and `statusline-lib.sh` |
| `_sysinit/` | OS-specific package installation scripts |

### Code Quality

`check.sh [shell|aliases|lua|secrets|staged]...` runs every check (default: all but `staged`), then prints a summary:
- **shell**: ShellCheck on `.sh` files and extensionless scripts with a sh/bash shebang (e.g. `bash/.bash/scripts/git-tree`)
- **aliases**: ShellCheck (as `sh`) on every `!` shell alias in `git/.gitconfig_aliases`
- **lua**: Luacheck on all `.lua` files with globals `vim`, `LazyVim`, `Snacks` allowed
- **secrets**: Betterleaks on the git history and uncommitted changes. It finds keys and tokens, not
  personal data like names or hostnames. False positives go to `.betterleaksignore`
- **staged**: the same on staged changes only. Run by the pre-commit hook that `git/install.sh` installs

Third-party and generated dirs (`deps/`, `plugins/`, `tmp/`, `.luarocks/`) are skipped. A missing linter
skips its check locally but fails it in CI (`$CI` is set).

`.shellcheckrc` disables only SC1090/SC1091 (dynamic `source` paths). Do not add repo-wide disables:
fix the finding, or use an inline `# shellcheck disable=SCxxxx # reason` on the one line that needs it.

### Keybindings

Before adding or moving a tmux or nvim keybinding, read "Who owns a key" in `tmux/readme.md`. Update the
`F12` reference (`tmux/.tmux/scripts/tmux-keybindings.sh`) and the tool's readme with it.

### Coding Conventions

From `.editorconfig`:
- Default: 2-space indentation, LF line endings, UTF-8
- Go, Lua, Makefiles, `.gitmodules`: tabs

## graphify

This project has a knowledge graph at graphify-out/ with god nodes, community structure, and cross-file relationships.

Rules:
- When graphify-out/graph.json exists, use the graph before your first grep, search or source-file read for a codebase question, and put this rule in every subagent prompt that explores code. For a precise structural lookup, run a terse `file:line` command — `graphify def NAME`, `graphify callers NAME` / `graphify callees NAME` (add `--depth 3` for callers of callers), `graphify chain FROM TO`, `graphify importers FILE`, `graphify tests NAME`, or `graphify outline FILE`; `callers` already cross-checks with rg, so do not grep again to confirm. Use `graphify query "<question>"` for a broad question about how a feature spans files. Read raw files only for the lines these commands point to. Use `graphify path "<A>" "<B>"` for relationships and `graphify explain "<concept>"` for focused concepts. When the answer is under a Markdown heading, `graphify section "<heading>"` prints that section's text, so the .md need not be opened. These return a scoped subgraph, usually much smaller than GRAPH_REPORT.md or raw grep output.
- If graphify-out/wiki/index.md exists, use it for broad navigation instead of raw source browsing.
- Read graphify-out/GRAPH_REPORT.md only for broad architecture review or when query/path/explain do not surface enough context.
- After modifying code, run `graphify update .` to keep the graph current (AST-only, no API cost).
- A committed graphify-out/graph.json is rewritten whole on every build, so a large diff to it in a pull request is expected. Do not flag it as churn or suggest skipping the graph rebuild or its hooks.
