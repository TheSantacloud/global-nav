# global-nav

directional window navigation for macos. seamlessly navigate between vim splits, tmux panes, and macos windows using the same keybindings.

inspired by [vim-tmux-navigator](https://github.com/christoomey/vim-tmux-navigator), extended to work across macos windows.

## build

```bash
zig build                    # native backend (coregraphics)
zig build -Dbackend=yabai    # yabai backend
```

## usage

```bash
global-nav east   # focus window to the east
global-nav west   # focus window to the west
global-nav north  # focus window to the north
global-nav south  # focus window to the south
```

wraps around when at screen edge.

## backends

tested on macbook pro m1 - macos 15.6.1

| backend | description                   | avg latency |
| ------- | ----------------------------- |-------------|
| native  | direct coregraphics api calls | ~63ms       |
| yabai   | uses yabai window manager     | ~51ms       |

- **native**: zero dependencies, works out of the box
- **yabai**: ~20% faster since yabai already tracks windows. use this if you run [yabai](https://github.com/koekeishiya/yabai)

## installation

```bash
zig build
mkdir -p ~/.local/bin
cp zig-out/bin/global-nav ~/.local/bin/
```

add `~/.local/bin` to your `PATH` if not already:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

### neovim

with [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
    "TheSantacloud/global-nav",
    opts = {
        terminal_app = "Ghostty",  -- or "iTerm2", "Terminal", etc.
        binary_path = "global-nav",
    },
}
```

### tmux

with [tpm](https://github.com/tmux-plugins/tpm), add to `~/.tmux.conf`:

```bash
set -g @plugin 'TheSantacloud/global-nav'
```

binds `ctrl-h/j/k/l` for navigation. detects vim and forwards keys appropriately.

### global keybindings

the whole point is navigating globally - not just within vim or tmux, but across all macos windows. you need a hotkey daemon to bind keys outside of terminal apps.

[skhd](https://github.com/koekeishiya/skhd) example `~/.skhdrc`:

```bash
ctrl - h [
    "Ghostty" ~
    * : ~/.local/bin/global-nav west
]
ctrl - j [
    "Ghostty" ~
    * : ~/.local/bin/global-nav south
]
ctrl - k [
    "Ghostty" ~
    * : ~/.local/bin/global-nav north
]
ctrl - l [
    "Ghostty" ~
    * : ~/.local/bin/global-nav east
]
```

passes through to terminal for tmux/vim handling, uses global-nav for everything else. adjust to your setup.
