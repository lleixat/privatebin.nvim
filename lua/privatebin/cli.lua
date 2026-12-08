local M = {}

--- Build the privatebin command line. Options left to nil are not passed,
--- so the CLI configuration applies.
---@param opts PrivateBinPasteOpts Resolved options (formatter already concrete, password a string or nil)
---@param cfg PrivateBinConfig
---@return string[]
function M.build_args(opts, cfg)
    local args = { cfg.cmd, "create", "--output", "json" }
    local function add(...)
        vim.list_extend(args, { ... })
    end
    if cfg.config_file then
        add("--config", vim.fs.normalize(cfg.config_file))
    end
    if opts.bin then
        add("--bin", opts.bin)
    end
    if opts.expire then
        add("--expire", opts.expire)
    end
    if opts.burn ~= nil then
        add("--burn-after-reading=" .. tostring(opts.burn))
    end
    if opts.discussion ~= nil then
        add("--open-discussion=" .. tostring(opts.discussion))
    end
    if opts.formatter and opts.formatter ~= "auto" then
        add("--formatter", opts.formatter)
    end
    if type(opts.password) == "string" and opts.password ~= "" then
        add("--password", opts.password)
    end
    return args
end

--- Extract the paste URL from the CLI output.
---@param stdout string
---@return string?
function M.parse_url(stdout)
    local ok, decoded = pcall(vim.json.decode, stdout)
    if ok and type(decoded) == "table" then
        local url = decoded.paste_url or decoded.url
        if type(url) == "string" then
            return url
        end
    end
    return stdout:match("https?://%S+")
end

--- Create a paste from `text`, asynchronously.
---@param text string
---@param opts PrivateBinPasteOpts
---@param cfg PrivateBinConfig
---@param callback fun(err: string?, url: string?)
function M.create(text, opts, cfg, callback)
    local args = M.build_args(opts, cfg)
    local ok, err = pcall(vim.system, args, { stdin = text, text = true }, function(res)
        vim.schedule(function()
            if res.code ~= 0 then
                local msg = vim.trim((res.stderr ~= "" and res.stderr or res.stdout) or "")
                return callback(("privatebin exited with %d: %s"):format(res.code, msg))
            end
            local url = M.parse_url(res.stdout or "")
            if not url then
                return callback("could not find the paste URL in: " .. vim.trim(res.stdout or ""))
            end
            callback(nil, url)
        end)
    end)
    if not ok then
        callback(tostring(err))
    end
end

return M
