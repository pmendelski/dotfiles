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
