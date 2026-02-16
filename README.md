# sisyphus.yazi

A [yazi](https://yazi-rs.github.io/) plugin.

## Requirements

- [yazi](https://github.com/sxyazi/yazi) >= 0.4

## Installation

```bash
ya pkg add burstMembrane/sisyphus
```

Or manually clone to your yazi plugins directory:

```bash
git clone https://github.com/burstMembrane/sisyphus.yazi.git ~/.config/yazi/plugins/sisyphus.yazi
```

## Configuration

Add to `~/.config/yazi/init.lua`:

```lua
require("sisyphus"):setup({
    -- options here
})
```

## Usage

Add keybindings in `~/.config/yazi/keymap.toml`:

```toml
[[mgr.prepend_keymap]]
on   = "b"
run  = "plugin sisyphus -- toggle"
desc = "Sisyphus: toggle split view"

[[mgr.prepend_keymap]]
on   = "<C-n>"
run  = "plugin sisyphus -- switch"
desc = "Sisyphus: switch pane"
```

Note: yazi >= 0.4 uses `mgr` not `manager` for the keymap section.

## License

MIT
