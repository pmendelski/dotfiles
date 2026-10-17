# Global instructions

## Git commit signing

- Never disable or bypass commit/tag signing when it is enabled: no `-c commit.gpgsign=false`,
  `--no-gpg-sign`, `git config commit.gpgsign false`, unsetting `user.signingkey`, or similar.
- If signing fails, stop and report the exact error, then propose a fix (see below). Do not
  work around it, and do not leave the work unsigned "for now".
- Setup: SSH signing (`gpg.format = ssh`), keys loaded into ssh-agent from macOS Keychain on
  shell start. Typical failure: key not in agent -> `ssh-add -l`, fix with
  `/usr/bin/ssh-add --apple-load-keychain`, or `ssh-setup-git-signing <key> [gitconfig]` for a new key.
  Details: `~/.dotfiles/git/readme.md` (Commit signing).
