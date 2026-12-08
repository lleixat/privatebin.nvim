local config = require("privatebin.config")
local cli = require("privatebin.cli")

local M = {}

-- Value that resets an option to "use the CLI configuration" from the command line
local DEFAULT = "default"

local function notify(msg, level, opts)
    vim.notify(msg, level or vim.log.levels.INFO, vim.tbl_extend("force", { title = "PrivateBin" }, opts or {}))
end

local link_ns = vim.api.nvim_create_namespace("privatebin.hyperlink")

--- Make every occurrence of `text` in `buf` a clickable link to `url`
--- (OSC 8 hyperlink in the TUI), highlighted with PrivateBinLink. When `icon`
--- directly precedes it, the icon gets PrivateBinLinkIcon.
---@param buf integer
---@param text string
---@param url string
---@param icon? string
---@return integer count Number of links set
function M.link_text(buf, text, url, icon)
    local count = 0
    for row, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
        local col = line:find(text, 1, true)
        while col do
            if icon and icon ~= "" and line:sub(col - #icon, col - 1) == icon then
                vim.api.nvim_buf_set_extmark(buf, link_ns, row - 1, col - 1 - #icon, {
                    end_col = col - 1,
                    hl_group = "PrivateBinLinkIcon",
                })
            end
            vim.api.nvim_buf_set_extmark(buf, link_ns, row - 1, col - 1, {
                end_col = col - 1 + #text,
                url = url,
                hl_group = "PrivateBinLink",
            })
            count = count + 1
            col = line:find(text, col + #text, true)
        end
    end
    return count
end

--- Short text shown for the link: `<bin name>:<paste id>`. Falls back to the
--- host when the instance has no name, and to the URL when there is no id.
---@param url string
---@param bin? string
---@return string
function M.link_label(url, bin)
    local id = url:match("%?([%w]+)")
    if not id then
        return url
    end
    local name = (bin and bin ~= "") and bin or url:match("^%a+://([^/?#]+)") or "paste"
    return config.options.hyperlink_label(name, id, url)
end

--- nvim-notify renderer: draws `lines` instead of the notification message with
--- the renderer configured in nvim-notify, then links `label` to `url`.
---@param lines string[]
---@param label string
---@param url string
---@param icon string
---@return function
function M.link_renderer(lines, label, url, icon)
    return function(buf, notif, highlights, notify_config)
        local base = notify_config.render()
        if type(base) ~= "function" then
            base = require("notify.render")[base] or require("notify.render").default
        end
        base(buf, setmetatable({ message = lines }, { __index = notif }), highlights, notify_config)
        pcall(M.link_text, buf, label, url, icon)
    end
end

--- Whether notifications can carry a hyperlink: the notifier must
--- accept a custom `render` per notification, which nvim-notify does.
---@return boolean
function M.can_link()
    local notify_mod = package.loaded["notify"]
    return config.options.hyperlink and vim.fn.has("nvim-0.10") == 1 and notify_mod ~= nil and vim.notify == notify_mod
end

---@param opts? PrivateBinConfig
function M.setup(opts)
    config.setup(opts)
end

--- Merge option layers from left to right, keeping `DEFAULT` markers so a
--- later merge with the configured options can still apply them.
---@param ... PrivateBinPasteOpts?
---@return PrivateBinPasteOpts
local function stack(...)
    local result = {}
    for i = 1, select("#", ...) do
        local layer = select(i, ...) or {}
        for _, key in ipairs(config.paste_keys) do
            if layer[key] ~= nil then
                result[key] = layer[key]
            end
        end
    end
    return result
end

--- Merge option layers from left to right. `DEFAULT` resets a key to nil.
---@param ... PrivateBinPasteOpts?
---@return PrivateBinPasteOpts
function M.merge(...)
    local result = stack(...)
    for key, value in pairs(result) do
        if value == DEFAULT then
            result[key] = nil
        end
    end
    return result
end

local BOOL_KEYS = { burn = true, discussion = true }
local BOOL_VALUES = { ["true"] = true, yes = true, on = true, ["false"] = false, no = false, off = false }

--- Parse `:PrivateBin` arguments: preset names, `key=value`, `burn`/`noburn`,
--- `discussion`/`nodiscussion`, `password`/`nopassword`, or a bare expire/formatter value.
--- `key=default` is kept as is, to override the configured options in `share`.
---@param fargs string[]
---@return PrivateBinPasteOpts? opts, string? err
function M.parse_args(fargs)
    local cfg = config.options
    local layers = {}
    local inline = {}
    for _, arg in ipairs(fargs) do
        local key, value = arg:match("^([%w_-]+)=(.*)$")
        if key then
            if not vim.tbl_contains(config.paste_keys, key) then
                return nil, "unknown option: " .. key
            end
            if value == DEFAULT then
                inline[key] = DEFAULT
            elseif BOOL_KEYS[key] then
                if BOOL_VALUES[value] == nil then
                    return nil, ("%s expects true or false, got %q"):format(key, value)
                end
                inline[key] = BOOL_VALUES[value]
            elseif key == "password" and BOOL_VALUES[value] ~= nil then
                inline[key] = BOOL_VALUES[value]
            else
                inline[key] = value
            end
        elseif cfg.presets[arg] then
            table.insert(layers, cfg.presets[arg])
        elseif arg == "burn" or arg == "discussion" or arg == "password" then
            inline[arg] = true
        elseif arg == "noburn" or arg == "nodiscussion" or arg == "nopassword" then
            inline[arg:sub(3)] = false
        elseif vim.tbl_contains(config.expire_values, arg) then
            inline.expire = arg
        elseif vim.tbl_contains(config.formatter_values, arg) then
            inline.formatter = arg
        else
            return nil, "unknown argument: " .. arg
        end
    end
    table.insert(layers, inline)
    return stack(unpack(layers))
end

---@param formatter string
---@param buf integer
---@return string
function M.resolve_formatter(formatter, buf)
    if formatter ~= "auto" then
        return formatter
    end
    local ft = vim.bo[buf].filetype
    return config.options.formatters[ft] or "syntaxhighlighting"
end

--- Text of the whole buffer, or of `range`. When the range matches the last
--- visual selection, the exact selection (charwise/blockwise) is used.
---@param buf integer
---@param range? integer[] { line1, line2 }
---@return string
function M.get_text(buf, range)
    if not range then
        return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
    end
    local vstart, vend = vim.fn.getpos("'<"), vim.fn.getpos("'>")
    if vstart[2] == range[1] and vend[2] == range[2] then
        local lines = vim.fn.getregion(vstart, vend, { type = vim.fn.visualmode() })
        return table.concat(lines, "\n")
    end
    return table.concat(vim.api.nvim_buf_get_lines(buf, range[1] - 1, range[2], false), "\n")
end

--- Ask for each option in turn. Runs inside a coroutine.
---@param opts PrivateBinPasteOpts
---@return PrivateBinPasteOpts? nil when cancelled
local function ask(opts)
    local co = coroutine.running()
    local function pick(items, prompt, format)
        vim.ui.select(items, { prompt = prompt, format_item = format }, function(choice)
            vim.schedule(function()
                local ok, err = coroutine.resume(co, choice)
                if not ok then
                    notify(tostring(err), vim.log.levels.ERROR)
                end
            end)
        end)
        return coroutine.yield()
    end
    local cli_cfg = config.cli_config()
    local function current(value, cli_value)
        if value ~= nil then
            return tostring(value)
        end
        return ("CLI config: %s"):format(cli_value == nil and "unset" or tostring(cli_value))
    end

    local keep = "keep"
    local expire = pick(vim.list_extend({ keep }, config.expire_values), "Expiration", function(item)
        return item == keep and ("keep (%s)"):format(current(opts.expire, cli_cfg.expire)) or item
    end)
    if not expire then
        return nil
    end

    local burn = pick({ keep, "yes", "no" }, "Burn after reading", function(item)
        return item == keep and ("keep (%s)"):format(current(opts.burn, cli_cfg["burn-after-reading"])) or item
    end)
    if not burn then
        return nil
    end

    local password = pick({ "no", "yes" }, "Password")
    if not password then
        return nil
    end

    local formatter = pick(vim.list_extend({ keep }, config.formatter_values), "Formatter", function(item)
        return item == keep and ("keep (%s)"):format(current(opts.formatter, cli_cfg.formatter)) or item
    end)
    if not formatter then
        return nil
    end

    local burn_value = nil
    if burn ~= keep then
        burn_value = burn == "yes"
    end
    return M.merge(opts, {
        expire = expire ~= keep and expire or nil,
        burn = burn_value,
        password = password == "yes",
        formatter = formatter ~= keep and formatter or nil,
    })
end

--- Value of a boolean option, falling back to the CLI configuration.
---@param opts PrivateBinPasteOpts
---@param key "burn"|"discussion"
---@return boolean
function M.effective(opts, key)
    if opts[key] ~= nil then
        return opts[key]
    end
    local cli_key = key == "burn" and "burn-after-reading" or "open-discussion"
    return config.cli_config()[cli_key] == true
end

--- Reject combinations the PrivateBin server refuses ("Invalid data").
---@param opts PrivateBinPasteOpts
---@return string? err
function M.validate(opts)
    if M.effective(opts, "burn") and M.effective(opts, "discussion") then
        return "burn after reading and open discussion cannot be combined (PrivateBin rejects it)"
    end
end

---@param url string
---@param opts PrivateBinPasteOpts
local function handle_url(url, opts)
    local cfg = config.options
    local done = {}
    if cfg.copy and pcall(vim.fn.setreg, cfg.register, url) then
        table.insert(done, "copied to " .. cfg.register)
    end

    local burn = M.effective(opts, "burn")
    if cfg.open then
        if burn and not cfg.open_when_burn then
            table.insert(done, "not opened (burn after reading)")
        elseif cfg.open_cmd then
            local open_cmd = cfg.open_cmd
            ---@type string[]
            local cmd = type(open_cmd) == "table" and vim.deepcopy(open_cmd) or { open_cmd }
            table.insert(cmd, url)
            pcall(vim.system, cmd, { detach = true })
        else
            vim.ui.open(url)
        end
    end

    if cfg.notify then
        local suffix = #done > 0 and ("\n" .. table.concat(done, ", ")) or ""
        if M.can_link() then
            -- The message (kept by :Notifications) holds the full URL; the
            -- notification window shows a short label linked to it instead.
            local label = M.link_label(url, opts.bin)
            local icon = cfg.hyperlink_icon or ""
            local shown = vim.split(icon .. label .. suffix, "\n")
            notify(url .. suffix, vim.log.levels.INFO, { render = M.link_renderer(shown, label, url, icon) })
        else
            notify(url .. suffix)
        end
    end
end

---@class PrivateBinShareOpts
---@field buf? integer
---@field range? integer[] { line1, line2 }; whole buffer when nil
---@field paste? PrivateBinPasteOpts Overrides on top of the configured options
---@field interactive? boolean Ask for the options through vim.ui.select

--- Create a paste from a buffer or a range of it.
---@param share_opts? PrivateBinShareOpts
function M.share(share_opts)
    share_opts = share_opts or {}
    local cfg = config.options
    local buf = share_opts.buf or vim.api.nvim_get_current_buf()
    local text = M.get_text(buf, share_opts.range)
    if vim.trim(text) == "" then
        return notify("nothing to share", vim.log.levels.WARN)
    end

    coroutine.wrap(function()
        local opts = M.merge(cfg.paste, share_opts.paste)
        if share_opts.interactive then
            local picked = ask(opts)
            if not picked then
                return notify("cancelled", vim.log.levels.WARN)
            end
            opts = picked
        end

        local invalid = M.validate(opts)
        if invalid then
            return notify(invalid, vim.log.levels.ERROR)
        end

        opts.bin = opts.bin or config.default_bin()
        if opts.formatter then
            opts.formatter = M.resolve_formatter(opts.formatter, buf)
        end
        if opts.password == true then
            local ok, password = pcall(vim.fn.inputsecret, "PrivateBin password: ")
            if not ok then
                return notify("cancelled", vim.log.levels.WARN)
            end
            opts.password = password ~= "" and password or nil
        elseif opts.password == false then
            opts.password = nil
        end

        cli.create(text, opts, cfg, function(err, url)
            if err then
                return notify(err, vim.log.levels.ERROR)
            end
            handle_url(url, opts)
        end)
    end)()
end

--- Handler for the :PrivateBin user command.
function M.command(cmd)
    local paste, err = M.parse_args(cmd.fargs)
    if not paste then
        return notify(err, vim.log.levels.ERROR)
    end
    M.share({
        range = cmd.range > 0 and { cmd.line1, cmd.line2 } or nil,
        paste = paste,
        interactive = cmd.bang,
    })
end

--- Completion for the :PrivateBin user command.
function M.complete(arglead)
    local key = arglead:match("^([%w_-]+)=")
    local candidates
    if key == "expire" then
        candidates = vim.list_extend({ DEFAULT }, config.expire_values)
    elseif key == "formatter" then
        candidates = vim.list_extend({ DEFAULT }, config.formatter_values)
    elseif key == "burn" or key == "discussion" or key == "password" then
        candidates = { "true", "false", DEFAULT }
    elseif key == "bin" then
        candidates = { DEFAULT }
        for _, bin in ipairs(config.cli_config().bin or {}) do
            table.insert(candidates, bin.name)
        end
    end
    if candidates then
        candidates = vim.tbl_map(function(v)
            return key .. "=" .. v
        end, candidates)
    else
        candidates = vim.tbl_keys(config.options.presets)
        table.sort(candidates)
        vim.list_extend(candidates, {
            "burn",
            "noburn",
            "password",
            "nopassword",
            "discussion",
            "nodiscussion",
        })
        for _, k in ipairs(config.paste_keys) do
            table.insert(candidates, k .. "=")
        end
    end
    return vim.tbl_filter(function(c)
        return vim.startswith(c, arglead)
    end, candidates)
end

return M
