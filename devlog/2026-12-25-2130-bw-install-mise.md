---
date: 2026-12-25
session: bw-install-mise
project: baseline-access
related:
  - [[2026-10-21-1623-git-ready-skip-bw]]
status: done
---

## Goal
Make the Bitwarden CLI install work on a stock machine, and end with a clear next step.

## Context
- Setting up a new Omarchy laptop stopped at "need one of: brew, npm, snap". The machine
  had none of them, but it did have mise.
- The person running it thought the whole setup was finished, because the closing message
  did not name the next command.

## What we did
- `install_bw` tries `brew`, `mise`, `npm`, `snap`, in that order.
- After installing, it finds `bw` even when the current shell has not activated mise, and
  stops with a clear message if `bw` still is not on PATH.
- With no installer, it lists the options. This still happens before any password prompt.
- `BASELINE_NEXT_COMMAND`, set by the caller, is shown at the end. It is never executed.

## Decisions
- mise before npm and snap: it needs no root and no Node.js.
- No distro packages. Arch has `bitwarden-cli`, but it conflicted with the installed Node.js.
- The next command comes from the caller, because this repo is public.

## What worked
- 94 bats tests pass.

## Open / next
- `baseline-fleet-add` has its own copy of the installer list; it gets the same change.
