# switchyard.nvim — design

**Date:** 2026-08-03
**Status:** approved, ready for implementation planning

## Problem

AI agent sessions and git worktrees live apart from each other. `claudecode.nvim`
opens a terminal in the current directory; a worktree plugin switches worktrees
through a picker. Nothing connects the two, even though a connection physically
exists: worktrees live under `<repo>/.claude/worktrees/<branch>`, and each one gets its
own session folder `~/.claude/projects/<slug>/`, where the slug is the worktree path with
`/` replaced by `-`.

The consequence: getting back to work means remembering which worktree it was, changing
into it by hand, opening a terminal, and hunting for the right session in a context-free
`--resume` list. After the change of directory, dependent plugins (neo-tree, LSP,
lazygit) are still pointed at the previous root.

## What switchyard does

One picker that shows the repository's worktrees together with the AI sessions inside
them, lets you switch into any of them with a full workspace replacement, and deletes a
worktree safely.

**Out of scope for v1:** launching and orchestrating agents, monitoring "who is working
right now", merge/PR flows, LLM-generated session summaries.

## Data model

A row in the picker is a **worktree**; sessions are an attribute of it. The main
repository is a row too. A second level (`<C-s>`) expands the session list of one
worktree.

The reason: a worktree is the thing the user physically switches between, and its state
(branch, dirtiness, divergence from the base) determines what to do next. A session
without a worktree is meaningless — a resume always happens inside some directory.

## Modules

```
lua/switchyard/
  init.lua        setup(), config, :Switchyard, keymaps
  git.lua         worktree discovery + git status
  providers/
    init.lua      registry, provider interface
    claude.lua    ~/.claude/projects: discovery, parsing, resume
  recap.lua       heuristic recap from provider data
  switch.lua      workspace replacement
  actions.lua     create / delete with a confirmation report
  picker.lua      snacks.picker: worktree level + session level
```

Responsibility boundaries:

- `git.lua` and `providers/claude.lua` are pure functions over processes and files and
  know nothing about the UI. Tested with fixtures.
- `picker.lua` knows nothing about the jsonl format — it consumes `SwitchyardSession`.
- `switch.lua` knows nothing about AI at all — it takes a path and replaces the workspace.
- `recap.lua` turns a `SwitchyardSession` into an array of preview lines.

## Provider interface

v1 has a single implementation (`claude`), but behind an interface — so that adding
`opencode`/`codex` means adding one file.

```lua
---@class SwitchyardProvider
---@field name string
---@field sessions_for fun(cwd: string, cb: fun(sessions: SwitchyardSession[]))  -- asynchronous
---@field resume_cmd fun(session: SwitchyardSession): string[]

---@class SwitchyardSession
---@field id string           -- 16761fd2-b62e-4b0e-ac98-b8e52a67e1a6
---@field provider string     -- "claude"
---@field path string         -- path to the jsonl file
---@field mtime integer
---@field title string?       -- aiTitle: LLM-generated title from the agent itself
---@field first_prompt string?
---@field last_prompt string?
---@field message_count integer
---@field duration_sec integer?
---@field files string[]      -- files touched through tool_use Edit/Write
---@field version string?     -- agent version from the system record
```

### The claude provider

Mapping `cwd` → session folder: take the absolute path and replace every `/` **and every
`.`** with `-`. Example:

```
/home/werdin/projects/api/.claude/worktrees/feat-289
→ -home-werdin-projects-api--claude-worktrees-feat-289
```

The double dash before `claude` comes precisely from the `.` — a "slashes only" rule
produces the wrong path. Verified empirically against 14 folders.

**Do not rely on the `cwd` recorded inside the jsonl.** A session can start in the main
repository and then move into a freshly created worktree — the file ends up in the folder
of the *last* cwd, while the first `system` records still carry the old path. Measured:
session `feat-295` has 4 records with `/…/api` and 30 with `/…/worktrees/feat-295`. So the
source of truth is the **folder name**, which we compute from the worktree path; the `cwd`
inside the file is ignored.

The jsonl format (verified against Claude Code 2.1.214):

- `type:"ai-title"` — the `aiTitle` field, an LLM-generated session title that Claude Code
  writes itself. It is rewritten as the conversation goes on, so take the **last** record.
  This is the headline of the recap and it comes for free.
- `type:"system"` — carries `cwd`, `gitBranch`, `timestamp`, `version`
- `type:"user"` — the first non-empty, non-synthetic prompt gives `first_prompt`
- `type:"last-prompt"` — the `lastPrompt` field; the last record gives `last_prompt`
- `type:"assistant"` — counted for `message_count`; searched for `tool_use` entries with
  `Edit`/`Write` to build `files`
- `type:"summary"` is **no longer written** in 2.1.x

The `※ recap:` line that Claude Code shows in its UI is **not stored** in the jsonl — it is
a render of the final turn summary, not a persistent record. It cannot be relied on.

`aiTitle` covers roughly 78% of sessions (measured over the last 40): short sessions never
get one. For the rest, the title becomes a truncated `first_prompt`.

Parsing is lazy: files reach 1 MB. Lines are pre-filtered by type with `string.find`
before `vim.json.decode`; only the session currently in the preview is parsed; the result
is cached by the `mtime + size` pair. Reading and parsing are asynchronous, and the
preview is filled in once the data is ready.

## Workspace replacement

Switching into a worktree is a full workspace replacement, not just a `:cd`. The reason:
worktree paths differ from the main repository by a single path segment, so a mixed buffer
list leads to editing the wrong file.

```
1. prompt about unsaved buffers        -- cancelling aborts the switch
2. User SwitchyardLeavePre             -- hook for third-party plugins
3. require("persistence").save()       -- only if there is something to save
4. vim.cmd.cd(target) inside pcall     -- failure → return false
5. close every buffer and terminal
6. require("persistence").load()
7. LSP: stop the clients (they come back with the new root_dir on BufReadPost)
8. neo-tree: set_root / refresh
9. User SwitchyardEnter                -- lualine, tabby, lazygit pick it up
```

`persistence.current()` derives the session filename from `vim.fn.getcwd()` on every call.
That is why saving before the `cd` and loading after it gives one session per worktree on
its own — persistence does not need patching.

Step 1 is blocking: unsaved buffers are the only way to lose work during a switch. We show
a dialog; cancelling aborts the switch and leaves the workspace untouched.

The order of steps 4 and 5 is not cosmetic. A directory can exist but be inaccessible —
`chmod 000` passes the `isdirectory` check, because `stat` does not require permissions on
the directory itself — and then `cd` raises. Measured with a live run: if buffers are
wiped before the switch, two real buffers are destroyed, `cd` fails, and the function does
not return `false` but throws outward. The editor is left half-switched with no way back.
Moving `cd` ahead of the wipe makes the destructive step unreachable until the switch is
confirmed.

Step 3 is conditional for an adjacent reason: `persistence.save()` with no buffer open
writes an empty session **over** a good one. Measured — a previous session of two files
was lost. persistence.nvim itself has a `need` guard for its own `VimLeavePre`, but a
direct `save()` call bypasses it, so the check has to be ours.

Expected switch latency is 300–500 ms, almost all of it in restoring the session.

## Data for the row and the preview

`git.lua` collects state asynchronously through `vim.system`:

- `git worktree list --porcelain` — worktree list, branches, detached state
- `git status --porcelain=v2 --branch` per worktree — dirtiness and ahead/behind in one call
- `git diff --shortstat` against the base — change statistics

Git state is collected afresh on every picker open — there is deliberately no cache here.
There are few worktrees (single digits), the calls are parallel and asynchronous, and a
TTL cache would show stale dirtiness right after a commit. Only parsed sessions are cached
(by `mtime` and file size), because those are megabyte-sized jsonl files.

List row: `● feat/289-widget-refund  2 sessions · ±2 ↓1`

Preview: worktree name, branch and divergence from the base, change statistics, then the
list of sessions with a recap for each.

The recap of a single session:

```
▸ nvim plugin for managing AI sessions           ← aiTitle (fallback: first_prompt)
  claude 2.1.214 · 32 messages · 1h 20m · 2 hours ago
  left off at: "check the tests once more"       ← last_prompt
  files: Order.php RefundTest.php WidgetController.php +1
```

The headline carries the meaning, `last_prompt` answers "where did I stop", and the file
list ties it back to the code. All of it is already in the jsonl — no LLM calls.

## Picker actions

| Key | Action |
|---|---|
| `<CR>` | switch into the worktree (workspace replacement) |
| `<C-s>` | expand the session list of this worktree |
| `<C-n>` | create a worktree from a branch (prompts for the name) |
| `<C-d>` | delete a worktree — report of what is lost + confirmation |
| `<C-y>` | copy the path |

In the session list `<CR>` switches into the worktree **and** opens a terminal running
`claude --resume <id>`.

### Deletion

A single action at the worktree level. Before it runs it shows a report: uncommitted
changes, unmerged commits, whether the branch is merged into the base, how many sessions
were found. Sessions in `~/.claude/projects` are **not deleted** — the conversation
history stays.

`git worktree remove` is called without `--force`, so git itself blocks a dirty worktree;
the report only makes the consequences visible up front. Deleting the branch is a separate
confirmation in the same dialog.

## UI

A hard dependency on `snacks.nvim`. It offers the best preview API and the least code. No
abstraction layer over telescope/fzf-lua is built.

## Development

Developed against a local checkout (`dev = true` in a lazy.nvim spec); after publishing,
an ordinary lazy spec pointing at the GitHub repository.

The worktree location is configurable (`worktree_dir`, default `.claude/worktrees`), so
existing worktrees and session folders keep working when switchyard replaces a previous
worktree plugin.

`claudecode.nvim` and its keymaps are unaffected — switchyard does not replace them.

## Tests

`plenary.nvim` in busted style, over pure modules with fixtures:

- parsing `git worktree list --porcelain` output
- parsing `git status --porcelain=v2 --branch` (dirtiness, ahead/behind)
- the `cwd` → project folder slug, including worktree paths
- parsing jsonl over truncated fixtures (empty session, session without `ai-title`,
  session without `last-prompt`, session with multimodal content, several `ai-title`
  records in a row)
- building the recap from a `SwitchyardSession`

`switch.lua` and `picker.lua` are verified by hand — they are integration with Neovim and
third-party plugins, and unit tests would give false confidence.
