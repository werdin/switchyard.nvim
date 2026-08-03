# switchyard.nvim

Git worktrees and AI coding sessions in one picker for Neovim.

> Status: in development. Not yet usable.

## What it does

Lists the worktrees of the current repository alongside the AI sessions that ran in
them, previews what each session was about, and switches your whole workspace to the
one you pick.

- **Worktree-centric picker** — branch, dirty state, ahead/behind, session count
- **Session recap in the preview** — title, where you left off, files touched
- **Full workspace switch** — buffers, session layout, LSP roots and the file tree all
  follow, so no stale buffers from another worktree
- **Safe delete** — reports uncommitted changes and unmerged commits before removing

## Requirements

- Neovim >= 0.10
- [snacks.nvim](https://github.com/folke/snacks.nvim) (picker)
- [persistence.nvim](https://github.com/folke/persistence.nvim) (workspace switching)
- git >= 2.30

## Status

See `docs/design.md` for the full design.
