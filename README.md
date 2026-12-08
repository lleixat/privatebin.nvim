# privatebin.nvim

Share the current buffer or the visual selection on [PrivateBin](https://privatebin.info) from Neovim, through the [`privatebin` CLI](https://github.com/gearnode/privatebin).

Full documentation: `:help privatebin`.

By default every paste uses the CLI global configuration (`~/.config/privatebin/config.json`): instance, expiration, burn after reading… The plugin only passes a flag when you override an option.

## Requirements

- Neovim >= 0.10
- `privatebin` CLI in `PATH`, configured (`privatebin init`)

## Installation

With lazy.nvim:

```lua
{
    "lleixat/privatebin.nvim",
    -- Cheap to load (plugin/ only defines the command); lazy-loading hides it from :checkhealth
    lazy = false,
    keys = {
        { "<leader>pb", "<Plug>(PrivateBinShare)", mode = { "n", "x" }, desc = "PrivateBin: share" },
        { "<leader>pB", "<Plug>(PrivateBinShareInteractive)", mode = { "n", "x" }, desc = "PrivateBin: share (pick options)" },
    },
    opts = {},
}
```

## Usage

```vim
:PrivateBin                       " whole buffer, CLI configuration
:'<,'>PrivateBin                  " visual selection (exact charwise/blockwise selection)
:PrivateBin 1week noburn          " overrides
:PrivateBin expire=10min burn password
:PrivateBin secret                " a preset from setup()
:PrivateBin secret expire=1hour   " a preset, then overrides
:PrivateBin expire=default        " back to the CLI value for this option
:PrivateBin!                      " pick expiration, burn, password and formatter in menus
```

Mappings (no default keys; map them as above):

| Mapping | Normal mode | Visual mode |
|---|---|---|
| `<Plug>(PrivateBinShare)` | `:PrivateBin` on the buffer | `:PrivateBin` on the selection |
| `<Plug>(PrivateBinShareInteractive)` | `:PrivateBin!` on the buffer | `:PrivateBin!` on the selection |

Arguments (with completion):

| Argument | Effect |
|---|---|
| `expire=<v>` or `<v>` | `5min`, `10min`, `1hour`, `1day`, `1week`, `1month`, `1year`, `never` |
| `burn` / `noburn` / `burn=<bool>` | Burn after reading |
| `password` / `nopassword` | Prompt for a password (hidden input) |
| `discussion` / `nodiscussion` | Open discussion |
| `formatter=<v>` or `<v>` | `auto`, `plaintext`, `markdown`, `syntaxhighlighting` |
| `bin=<name>` | Instance name from the CLI configuration |
| `<preset>` | Options from `presets` |

Any option set to `default` falls back to the CLI configuration.

PrivateBin refuses a paste that is both burn after reading and open to discussion; the plugin reports it before sending. Since your CLI configuration may already enable burn after reading, use `noburn discussion` to open a discussion.

Once the paste is created, its URL is copied to the `+` register, shown in a notification and opened in the browser. A burn-after-reading paste is not opened, since reading it would destroy it.

When the environment allows it, the notification shows a short `<bin name>:<paste id>` label (e.g. `Work:48544c7103a6b5a1`) that is a clickable hyperlink to the paste: Neovim >= 0.10, [nvim-notify](https://github.com/rcarriga/nvim-notify) as `vim.notify` (it accepts a custom renderer per notification), and a terminal that supports OSC 8 hyperlinks (Windows Terminal, kitty, WezTerm, iTerm2…; under tmux, add `set -as terminal-features ",*:hyperlinks"`). Otherwise the notification shows the full URL. The register always gets the full URL, and so does the nvim-notify history (`:Notifications` prints messages, which cannot carry a link on a label; terminals that detect URLs, like Windows Terminal, still make it clickable). The label is drawn by the renderer configured in nvim-notify. Change the label with `hyperlink_label`, the icon shown before it with `hyperlink_icon` (a Nerd Font glyph; `""` for none), disable with `hyperlink = false`.

The link uses the `PrivateBinLink` highlight group (linked to `@markup.link.url`, the colorscheme's underlined URL style) and the icon `PrivateBinLinkIcon` (linked to `@markup.link.label`). Override them as usual, e.g. `vim.api.nvim_set_hl(0, "PrivateBinLink", { fg = "#61afef", underline = true })`.

Neovim captures the mouse (`mouse=nvi` by default), so the terminal may not see a plain Ctrl+click: in Windows Terminal, use Ctrl+Shift+click.

### Filetype and formatter

PrivateBin has no language field. With `formatter = "auto"` (default), the formatter is picked from the buffer filetype: `markdown` for Markdown, `plaintext` for text or no filetype, and `syntaxhighlighting` for everything else (PrivateBin detects the language). Set `paste.formatter = false` to use the CLI value instead.

## Configuration

Defaults:

```lua
require("privatebin").setup({
    cmd = "privatebin",
    config_file = nil, -- nil: CLI default
    paste = { -- nil = CLI configuration
        bin = nil,
        expire = nil,
        burn = nil,
        discussion = nil,
        password = nil, -- true: always prompt
        formatter = "auto", -- false: CLI value
    },
    formatters = { [""] = "plaintext", text = "plaintext", markdown = "markdown" },
    presets = {
        -- secret = { expire = "10min", burn = true, password = true },
        -- share = { expire = "1week", burn = false },
    },
    copy = true,
    register = "+",
    notify = true,
    open = true,
    open_when_burn = false,
    open_cmd = nil, -- nil: vim.ui.open; or e.g. { "wslview" }
    hyperlink = true,
    hyperlink_label = function(bin, id, url) return bin .. ":" .. id end,
    hyperlink_icon = "󰌹 ",
})
```

Lua API: `require("privatebin").share({ range = { 1, 10 }, paste = { expire = "1hour" }, interactive = false })`.

`:checkhealth privatebin` shows the CLI version and its global configuration.

## Note on passwords

The password is passed to the CLI with `--password`, so it is briefly visible in the process list. It is never stored.

## Development

```bash
make test     # plenary.nvim busted tests (PLENARY_DIR to override its path)
make e2e      # end-to-end suite against a throwaway PrivateBin container (Docker, port 18080)
make lint     # stylua --check
make luacheck # luacheck, through its Docker image (same as CI)
make typecheck # lua-language-server --check on lua/ and plugin/
make format
```

### Releases

Commit messages follow [Conventional Commits](https://www.conventionalcommits.org) (`feat:`, `fix:`, `docs:`, `ci:`…). On each push to `main`, [release-please](https://github.com/googleapis/release-please) opens or updates a release PR; merging it tags the version, updates `CHANGELOG.md` and creates the GitHub release. `feat` and `fix` commits appear in the changelog; before 1.0, a breaking change (`feat!:`) bumps the minor version.

## License

MIT, see [LICENSE](LICENSE).
