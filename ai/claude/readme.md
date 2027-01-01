# Claude Code - dotfiles

Worth versioning files:
- ~/.claude/settings.json — model, theme, UI preferences, hooks, permissions
- ~/.claude/keybindings.json — custom keyboard shortcuts
- ~/.claude/CLAUDE.md — your personal global instructions to Claude
- ~/.claude/commands/ — custom slash commands you've defined

## Per-machine settings

`settings.json` is shared by every machine, servers included. Keep machine-specific
toggles out of it and set them in the machine's global config instead
(`~/.claude.json`, or `~/.claudeN/.claude.json` for other accounts), which Claude Code
reads when `settings.json` leaves the key unset:

```sh
# Start Remote Control in every session (desktop only, not on servers)
jq '.remoteControlAtStartup = true' ~/.claude.json > ~/.claude.json.tmp && mv ~/.claude.json.tmp ~/.claude.json
```

## Continue after a usage limit

Claude Code continues by itself after a usage limit resets, but
[not in Remote Control sessions](https://code.claude.com/docs/en/interactive-mode#start-a-wait-yourself).
`hooks/limit-resume.py` covers those: after the reset it types a "continue" prompt into the
session's tmux pane. It leaves the session alone if it already moved on, if Claude Code is
waiting by itself, or if the prompt holds a draft. Limits and timings are constants at the top
of the script.

Off by default, because sessions then run and use quota unattended. Enable it per machine:

```sh
echo 'export CLAUDE_LIMIT_RESUME=1' >> ~/.bash_exports  # new shells
tmux set-environment -g CLAUDE_LIMIT_RESUME 1           # sessions that already run in tmux
```

- Turn off now, including waits in progress: `tmux set-environment -g CLAUDE_LIMIT_RESUME 0`
- One session only: `CLAUDE_LIMIT_RESUME=0 claude`
- Log: `~/.claude/cache/limit-resume/log`
- Tests: `python3 ai/claude/tests/limit_resume_test.py`

## Usage by session

`claudex --usage` shows which sessions used the last recorded 5-hour limit; `claudex -u 2 --usage`
does it for `~/.claude2`. The split is an estimate, explained at the top of `usage-report.py`,
which also holds the model prices. Claude Code records the limit, so run `/usage` in it to refresh.

- Tests: `python3 ai/claude/tests/usage_report_test.py`
