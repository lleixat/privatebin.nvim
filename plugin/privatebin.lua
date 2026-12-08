if vim.g.loaded_privatebin then
    return
end
vim.g.loaded_privatebin = true

-- Link highlights, overridable; set again after each colorscheme (:hi clear drops them)
local function set_highlights()
    vim.api.nvim_set_hl(0, "PrivateBinLink", { link = "@markup.link.url", default = true })
    vim.api.nvim_set_hl(0, "PrivateBinLinkIcon", { link = "@markup.link.label", default = true })
end
set_highlights()
vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("privatebin.highlights", {}),
    callback = set_highlights,
})

vim.api.nvim_create_user_command("PrivateBin", function(cmd)
    require("privatebin").command(cmd)
end, {
    nargs = "*",
    range = true,
    bang = true,
    desc = "Share the buffer or the selection on PrivateBin (! to pick options)",
    complete = function(arglead)
        return require("privatebin").complete(arglead)
    end,
})

-- <Plug> mappings to map from user config. In visual mode, ":" passes the
-- selection as a range ('<,'>), so the exact selection is shared.
for _, plug in ipairs({
    { "<Plug>(PrivateBinShare)", "PrivateBin", "Share on PrivateBin" },
    { "<Plug>(PrivateBinShareInteractive)", "PrivateBin!", "Share on PrivateBin (pick options)" },
}) do
    local lhs, cmd, desc = plug[1], plug[2], plug[3]
    vim.keymap.set("n", lhs, "<Cmd>" .. cmd .. "<CR>", { silent = true, desc = desc .. ": buffer" })
    vim.keymap.set("x", lhs, ":" .. cmd .. "<CR>", { silent = true, desc = desc .. ": selection" })
end
