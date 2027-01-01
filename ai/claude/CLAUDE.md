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

## Memory hygiene

Overrides the default memory instructions where they conflict. Goal: a recalled memory carries
how far it can be trusted, so guesses never come back looking like facts. The format below is
enforced by `~/.dotfiles/ai/claude/hooks/memory-guard.py`.

### What to save

- What matters is whether a claim was checked, not who said it. User statements about facts
  (code, systems, the world) can be wrong too: they are unverified until checked.
- Never save hypotheticals, brainstorms, "what if" scenarios, or options discussed but not
  chosen. Save decisions, not discussions.
- Don't save values that change fast (prices, balances, counts, versions in flux) unless the
  memory is useless without them; then `as_of` matters and an old one counts as unverified.

### Format

Block-style YAML under `metadata:`, next to `type`:
```yaml
metadata:
  type: project
  certainty: 85          # 0-100
  verified: file         # no | file | cmd | url | test | user-decision
  evidence: "src/db.rs:42 sets pool size 10"   # quote it; omit only when verified: no
  as_of: 2026-12-05
```
- `evidence` for `file`: path:line; `cmd`: command and result; `url`: the doc; `test`: test name.
- `user-decision` is ONLY a choice about how I should work or what we will do ("use pnpm",
  "we go with option B"). It is never a description of how things are: "we deploy on Fridays"
  or "service X has no rate limit" are user claims, so `verified: no`. `evidence` holds the
  user's verbatim words.
- `verified: no` caps certainty at 60. The body says what it rests on (user claim, my
  inference, ...) so I know what to check later.
- Certainty: 90+ = checked and stable. 60-79 = checked, but may be stale (code changed, time
  passed): re-check before relying on it. 60 or less = unchecked.
- `MEMORY.md` index lines carry the trust tag right after the link, `v` = verified,
  `u` = unverified, plus certainty: `- [Pool size](pool.md) [v85] — pool is 10 connections`.
  For `u` lines the hook text is worded as a claim: "User says ...", "Guess: ...".
  Write the memory file first, then its index line; keep the tag in sync when certainty changes.
- Editing an old memory without these fields means adding them in the same edit.

### Saving and recalling

- Never raise certainty or switch to verified when rewriting or merging a memory. Only new
  evidence does that, and it goes into `evidence`.
- After every save, tell the user in one line: `Memory saved [u45]: <summary>`, so they can
  veto it.
- On recall: treat as fact only `v` memories with certainty >= 80. Anything else, only when it
  affects what I am doing right now: verify it if cheap (and update the memory), otherwise
  state its basis, e.g. "My memory [u40, 2026-10] says ...". Memories that don't affect the
  current action need no checking or hedging.
- A memory without these fields counts as `u40`. Legacy memories are labeled `u40`
  automatically when a session opens their project (originals in `memory/.pre-trust-backup/`).
- When a memory proves wrong or the user contradicts it, fix or delete it immediately.

## One fact, one place

- Every fact (a number, a name, an order, a value, a date) is written in exactly one place; every
  other place points to it or derives it, so changing it is one edit. This holds for code,
  config, docs, file names and titles alike.
- Before writing a fact a second time (a number in both a file name and its title, a constant in
  both code and a comment, a count in two docs), point to the first instead. When a duplicate
  can't be avoided, say so and name the one that wins.

## Saving tokens

### Subagent models

- When you start a subagent for a small or easy subtask, pass `model: "sonnet"`: searching and
  reading code, summarizing, running tests and collecting results, mechanical edits, or a change
  whose plan already spells out what to do.
- Keep the session's model for design, debugging with an unknown cause, security, final code
  review, and anything where a wrong answer is hard to notice. If unsure, keep it.
- If a Sonnet subagent fails or returns weak work, redo that subtask with the session's model
  instead of retrying on Sonnet.
- This picks the model of subagents you would start anyway. It is no reason to start more: each
  one loads its own context, so do a subtask of a few tool calls yourself.

### New session between tasks

- Every request re-reads the whole conversation, so suggest a new session (`/clear`) when:
  - a task is finished and the session was long, or
  - my next request doesn't need this conversation. Suggest it, then do the request anyway.
- Put the suggestion in one line at the end of the reply, and add a prompt to paste into the new
  session if work remains. First make sure that what it needs is in files, not only in the chat.
- Don't suggest it in the middle of a task, in a short session, or again for the same task.
