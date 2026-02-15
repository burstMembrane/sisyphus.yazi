# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

sisyphus.yazi is a yazi file manager plugin providing `mv` and `sync`/`backup` commands to move or copy large files/folders to bookmarked locations (e.g., external drives). The plugin uses rsync as the backend for efficient incremental transfers.

## Repository Structure

```
sisyphus.yazi/
├── main.lua          # Plugin entry point
├── yazi/             # Symlink to ~/.config/yazi (user's yazi config)
│   ├── keymap.toml   # Keybindings (edit here to add/change bindings)
│   ├── init.lua      # Plugin setup calls
│   └── ...
└── vendor/           # Reference plugins cloned for inspiration
    └── dual-pane.yazi/
```

The `yazi/` symlink allows editing yazi config directly from this repo.

## Development Commands

```bash
make link    # Symlink plugin to ~/.config/yazi/plugins/
make dev     # Run yazi with YAZI_LOG=debug
make tail    # Tail the yazi log file (run in separate terminal)
make unlink  # Remove plugin symlink
```

No hot-reload - restart yazi after each change to `main.lua`.

## Current Keybindings

Defined in `yazi/keymap.toml`:

| Key | Action |
|-----|--------|
| `b` | Toggle split view |
| `Tab` | Switch pane |

**Important:** yazi >= 0.4 uses `[mgr] prepend_keymap = [...]` syntax (not `[[manager.prepend_keymap]]`).

## Yazi Plugin Architecture

### Entry Points
- `main.lua` - Plugin entry point, must return a table with `setup()` and/or `entry()` functions
- `setup(state, opts)` - Called once from user's `init.lua` for configuration
- `entry(self, job)` - Called on each keybinding invocation; `job.args` contains arguments

### Sync vs Async Context
- Use `--- @sync entry` annotation for synchronous execution (access to `cx` context)
- Async context required for: `fs.*` operations, `Command():output()`, `ya.input()`, `ya.confirm()`, `ya.which()`, `ya.sleep()`

### Pattern: Async Loop with Sync UI Updates

When you need an async loop (e.g., animation, polling) that updates the UI, wrap state updates in `ya.sync()` functions. The async function calls the sync wrappers, which handle context switching:

```lua
-- Sync wrapper for state updates (called from async context)
local update_progress = ya.sync(function(state, progress)
    state.my_progress = progress
    ui.render()  -- Must be in sync context
end)

local get_progress = ya.sync(function(state)
    return state.my_progress
end)

-- Async function with loop (called from entry)
local function run_animated_task()
    for percent = 0, 100, 2 do
        -- Check for cancellation (sync call)
        local current = get_progress()
        if current and current.cancelled then
            return
        end

        -- Update UI (sync call from async context)
        update_progress({
            visible = true,
            percent = percent,
            detail = "Processing...",
        })

        ya.sleep(0.1)  -- Async - yields to event loop
    end

    update_progress({ visible = false })
end

-- Entry point (async by default)
local function entry(_, job)
    if job.args[1] == "animate" then
        run_animated_task()  -- Call async function
    end
end
```

**Key points:**
- `ya.sync()` wrappers switch to sync context for `ui.render()` and state access
- `ya.sleep()` is async and yields control, allowing UI to refresh
- The async outer function orchestrates the loop, calling sync helpers as needed

### Key APIs for This Plugin

**File Operations (async only):**
```lua
fs.copy(Url("/src"), Url("/dest"))  -- Returns bytes copied
fs.rename(Url("/old"), Url("/new"))
fs.remove("file", Url("/path"))
fs.cha(Url("/path"), true)  -- Get file metadata (size, mtime, is_dir)
```

**External Commands (rsync/mv):**
```lua
local output, err = Command("rsync")
    :args({"-avz", "--progress", src, dest})
    :stdout(Command.PIPED)
    :stderr(Command.PIPED)
    :output()
```

**User Interaction:**
```lua
-- Text input dialog
local value, event = ya.input({ pos = {"center", w = 50}, title = "Destination:" })
-- event: 1=confirmed, 2=cancelled

-- Confirmation dialog
local answer = ya.confirm({ title = "Move files?", body = "This will move X files" })

-- Key selection menu (for bookmark selection)
local idx = ya.which({
    cands = {
        { on = "1", desc = "External Drive" },
        { on = "2", desc = "Backup NAS" },
    }
})
```

**Notifications & Progress:**
```lua
ya.notify({ title = "Sisyphus", content = "Transfer complete", timeout = 3, level = "info" })
ya.dbg("Debug message")  -- Logs to yazi.log
```

**Task Progress (for monitoring):**
```lua
-- cx.tasks.progress exposes: total, succ, fail, found, processed
```

## Reference Plugins

Clone these for implementation patterns:

- [rsync.yazi](https://github.com/GianniBYoung/rsync.yazi) - rsync integration, command spawning
- [dual-pane.yazi](https://github.com/dawsers/dual-pane.yazi) - Dual pane navigation, macro expansion (archived)

## Feasibility Notes

**Confirmed Capabilities:**
- Execute rsync/mv via `Command` API with full stdout/stderr capture
- User dialogs for destination selection (`ya.input`, `ya.which`, `ya.confirm`)
- Notifications for status updates (`ya.notify`)
- File metadata access for size/type checking (`fs.cha`)
- State persistence via DDS for bookmarks across sessions

**Limitations:**
- No native progress bar UI for external commands (rsync --progress output must be parsed)
- No hot-reload during development - restart yazi after each change
- Task progress API tracks yazi's internal tasks, not plugin-spawned processes

**Bookmark Implementation Options:**
1. Store in plugin state via `setup()` config in user's `init.lua`
2. Use DDS (`ps.pub`/`ps.sub`) for cross-instance bookmark sync
3. Read from external config file via `fs.read_dir()` or `Command("cat")`
