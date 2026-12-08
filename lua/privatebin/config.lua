---@class PrivateBinPasteOpts
---@field bin? string Instance name from the CLI config (`--bin`)
---@field expire? string 5min | 10min | 1hour | 1day | 1week | 1month | 1year | never
---@field burn? boolean Burn after reading
---@field discussion? boolean Open discussion
---@field password? boolean|string `true` prompts for it, a string is used as is
---@field formatter? string|false "auto" | "plaintext" | "markdown" | "syntaxhighlighting"

---@class PrivateBinConfig
---@field cmd string
---@field config_file? string
---@field paste PrivateBinPasteOpts
---@field formatters table<string, string>
---@field presets table<string, PrivateBinPasteOpts>
---@field copy boolean
---@field register string
---@field notify boolean
---@field open boolean
---@field open_when_burn boolean
---@field open_cmd? string|string[]
---@field hyperlink boolean
---@field hyperlink_label fun(bin: string, id: string, url: string): string
---@field hyperlink_icon string

local M = {}

M.expire_values = { "5min", "10min", "1hour", "1day", "1week", "1month", "1year", "never" }
M.formatter_values = { "auto", "plaintext", "markdown", "syntaxhighlighting" }
M.paste_keys = { "bin", "expire", "burn", "discussion", "password", "formatter" }

---@type PrivateBinConfig
M.defaults = {
    -- privatebin CLI executable
    cmd = "privatebin",
    -- nil: the CLI default (~/.config/privatebin/config.json)
    config_file = nil,
    -- Paste options. nil means "leave it to the CLI configuration".
    paste = {
        bin = nil,
        expire = nil,
        burn = nil,
        discussion = nil,
        password = nil,
        -- "auto" picks a formatter from the buffer filetype (see `formatters`), false: CLI value
        formatter = "auto",
    },
    -- filetype -> formatter, used when formatter = "auto".
    -- Unlisted filetypes get "syntaxhighlighting" (language auto-detected by PrivateBin).
    formatters = {
        [""] = "plaintext",
        text = "plaintext",
        markdown = "markdown",
    },
    -- Named option sets, e.g. `secret = { expire = "10min", burn = true, password = true }`
    presets = {},
    -- What to do with the paste URL
    copy = true,
    register = "+",
    notify = true,
    open = true,
    -- Opening a burn-after-reading paste would destroy it, so it is skipped by default
    open_when_burn = false,
    -- nil: vim.ui.open; otherwise a command (string or list) the URL is appended to
    open_cmd = nil,
    -- Clickable link in the notification instead of the raw URL: needs Neovim >= 0.10,
    -- nvim-notify as vim.notify and a terminal supporting OSC 8 hyperlinks
    hyperlink = true,
    -- Text shown for the link; `bin` is the instance name (or host when unnamed)
    hyperlink_label = function(bin, id)
        return bin .. ":" .. id
    end,
    -- Shown before the link (Nerd Font nf-md-link_variant); "" for none
    hyperlink_icon = "󰌹 ",
}

---@type PrivateBinConfig
M.options = vim.deepcopy(M.defaults)

---@param opts? PrivateBinConfig
function M.setup(opts)
    M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})
end

--- Global settings of the privatebin CLI (its JSON config file), or {} if unreadable.
---@return table
function M.cli_config()
    local path = M.options.config_file or "~/.config/privatebin/config.json"
    path = vim.fs.normalize(path)
    local fd = io.open(path, "r")
    if not fd then
        return {}
    end
    local content = fd:read("*a")
    fd:close()
    local ok, decoded = pcall(vim.json.decode, content)
    return ok and type(decoded) == "table" and decoded or {}
end

--- Instance to use when none is given. Without `--bin` the CLI looks for an
--- instance named "" and fails otherwise, so fall back to the first one.
---@return string?
function M.default_bin()
    local bins = M.cli_config().bin
    if type(bins) ~= "table" or #bins == 0 then
        return nil
    end
    for _, bin in ipairs(bins) do
        if bin.name == nil or bin.name == "" then
            return nil
        end
    end
    return bins[1].name
end

return M
