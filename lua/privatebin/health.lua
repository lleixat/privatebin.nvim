local M = {}

function M.check()
    local config = require("privatebin.config")
    local cfg = config.options
    vim.health.start("privatebin.nvim")

    if vim.fn.has("nvim-0.10") == 0 then
        vim.health.error("Neovim >= 0.10 is required (vim.system, getregion)")
    end

    if vim.fn.executable(cfg.cmd) == 1 then
        local res = vim.system({ cfg.cmd, "--version" }, { text = true }):wait()
        vim.health.ok(vim.trim(res.stdout or cfg.cmd))
    else
        vim.health.error(("`%s` not found in PATH"):format(cfg.cmd), "Install the privatebin CLI (gearnode/privatebin)")
        return
    end

    local cli_cfg = config.cli_config()
    if vim.tbl_isempty(cli_cfg) then
        vim.health.warn("CLI config not found or unreadable", "Run `privatebin init` or set `config_file`")
    else
        local bins = vim.tbl_map(function(bin)
            return ("%s (%s)"):format(bin.name or "?", bin.host or "?")
        end, cli_cfg.bin or {})
        vim.health.ok("instances: " .. (#bins > 0 and table.concat(bins, ", ") or "none"))
        for _, key in ipairs({ "expire", "burn-after-reading", "formatter" }) do
            vim.health.info(("CLI %s: %s"):format(key, tostring(cli_cfg[key])))
        end
    end
end

return M
