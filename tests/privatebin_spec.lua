local privatebin = require("privatebin")
local config = require("privatebin.config")
local cli = require("privatebin.cli")

describe("parse_args", function()
    before_each(function()
        privatebin.setup({ presets = { secret = { expire = "10min", burn = true, password = true } } })
    end)

    it("returns no override without arguments", function()
        assert.same({}, privatebin.parse_args({}))
    end)

    it("understands shorthands and bare values", function()
        assert.same(
            { expire = "1week", burn = false, password = true, formatter = "markdown" },
            privatebin.parse_args({ "1week", "noburn", "password", "markdown" })
        )
    end)

    it("applies presets then inline options", function()
        assert.same(
            { expire = "1hour", burn = true, password = true },
            privatebin.parse_args({ "secret", "expire=1hour" })
        )
    end)

    it("keeps default so it can override the configured options", function()
        local args = privatebin.parse_args({ "secret", "expire=default" })
        assert.same({ expire = "default", burn = true, password = true }, args)
        assert.same(
            { burn = true, password = true },
            privatebin.merge({ expire = "1week", formatter = "auto" }, args, {
                formatter = "default",
            })
        )
    end)

    it("rejects unknown arguments", function()
        local opts, err = privatebin.parse_args({ "foo=bar" })
        assert.is_nil(opts)
        assert.matches("unknown option", err)
        opts, err = privatebin.parse_args({ "burn=maybe" })
        assert.is_nil(opts)
        assert.matches("expects true or false", err)
    end)
end)

describe("build_args", function()
    it("only passes options that are set", function()
        assert.same(
            { "privatebin", "create", "--output", "json" },
            cli.build_args({ formatter = "auto" }, config.defaults)
        )
    end)

    it("passes every option", function()
        local cfg = vim.tbl_extend("force", config.defaults, { config_file = "/tmp/pb.json" })
        assert.same(
            {
                "privatebin",
                "create",
                "--output",
                "json",
                "--config",
                "/tmp/pb.json",
                "--bin",
                "work",
                "--expire",
                "1week",
                "--burn-after-reading=false",
                "--open-discussion=true",
                "--formatter",
                "markdown",
                "--password",
                "s3cret",
            },
            cli.build_args({
                bin = "work",
                expire = "1week",
                burn = false,
                discussion = true,
                formatter = "markdown",
                password = "s3cret",
            }, cfg)
        )
    end)
end)

describe("parse_url", function()
    it("reads the JSON output", function()
        assert.equals(
            "https://bin.example?abc#key",
            cli.parse_url('{"delete_token":"x","paste_id":"abc","paste_url":"https://bin.example?abc#key"}')
        )
    end)

    it("falls back to the first URL in plain output", function()
        assert.equals("https://bin.example/?abc#key", cli.parse_url("Paste: https://bin.example/?abc#key\n"))
    end)
end)

describe("validate", function()
    local path = vim.fn.tempname()

    before_each(function()
        local fd = assert(io.open(path, "w"))
        fd:write(vim.json.encode({ ["burn-after-reading"] = true }))
        fd:close()
        privatebin.setup({ config_file = path })
    end)

    it("rejects burn with discussion", function()
        assert.matches("cannot be combined", privatebin.validate({ burn = true, discussion = true }))
    end)

    it("takes burn from the CLI configuration", function()
        assert.matches("cannot be combined", privatebin.validate({ discussion = true }))
        assert.is_nil(privatebin.validate({ burn = false, discussion = true }))
        assert.is_nil(privatebin.validate({}))
    end)
end)

describe("default_bin", function()
    local path = vim.fn.tempname()

    local function with_bins(bins)
        local fd = assert(io.open(path, "w"))
        fd:write(vim.json.encode({ bin = bins }))
        fd:close()
        privatebin.setup({ config_file = path })
        return config.default_bin()
    end

    it('uses the first instance when none is named ""', function()
        assert.equals("work", with_bins({ { name = "work", host = "a" }, { name = "perso", host = "b" } }))
    end)

    it("lets the CLI pick its unnamed instance", function()
        assert.is_nil(with_bins({ { name = "work", host = "a" }, { name = "", host = "b" } }))
    end)

    it("returns nil without config", function()
        privatebin.setup({ config_file = path .. ".missing" })
        assert.is_nil(config.default_bin())
    end)
end)

describe("buffer helpers", function()
    local buf

    before_each(function()
        privatebin.setup()
        buf = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_set_current_buf(buf)
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "one", "two three", "four" })
    end)

    it("resolves the formatter from the filetype", function()
        vim.bo[buf].filetype = "python"
        assert.equals("syntaxhighlighting", privatebin.resolve_formatter("auto", buf))
        vim.bo[buf].filetype = "markdown"
        assert.equals("markdown", privatebin.resolve_formatter("auto", buf))
        assert.equals("plaintext", privatebin.resolve_formatter("plaintext", buf))
    end)

    it("gets the whole buffer or a line range", function()
        assert.equals("one\ntwo three\nfour", privatebin.get_text(buf))
        assert.equals("one\ntwo three", privatebin.get_text(buf, { 1, 2 }))
    end)

    it("links every occurrence of the label to the URL", function()
        local url = "https://bin.example/?abc#key"
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "Work:abc", "copied to +", "again Work:abc" })
        assert.equals(2, privatebin.link_text(buf, "Work:abc", url))
        local ns = vim.api.nvim_get_namespaces()["privatebin.hyperlink"]
        local marks = vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })
        assert.equals(2, #marks)
        assert.same({ 0, 0, url, 8 }, { marks[1][2], marks[1][3], marks[1][4].url, marks[1][4].end_col })
        assert.same({ 2, 6 }, { marks[2][2], marks[2][3] })
        -- Neovim 0.10 applies the highlight but omits hl_group from the details of an extmark with a url
        if vim.fn.has("nvim-0.11") == 1 then
            assert.equals("PrivateBinLink", marks[1][4].hl_group)
        end
    end)

    it("highlights the icon right before the label", function()
        local url = "https://bin.example/?abc#key"
        local icon = "󰌹 "
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, { icon .. "Work:abc" })
        assert.equals(1, privatebin.link_text(buf, "Work:abc", url, icon))
        local ns = vim.api.nvim_get_namespaces()["privatebin.hyperlink"]
        local marks = vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })
        assert.equals(2, #marks)
        assert.same({ 0, #icon, "PrivateBinLinkIcon" }, { marks[1][3], marks[1][4].end_col, marks[1][4].hl_group })
        assert.is_nil(marks[1][4].url)
        assert.same({ #icon, url }, { marks[2][3], marks[2][4].url })
    end)

    it("renders the label with the configured renderer and links it", function()
        local url = "https://bin.example/?abc#key"
        local seen
        local base = function(b, notif)
            seen = notif
            vim.api.nvim_buf_set_lines(b, 0, -1, false, notif.message)
        end
        local render = privatebin.link_renderer({ "󰌹 Work:abc", "copied to +" }, "Work:abc", url, "󰌹 ")
        render(buf, { message = { url, "copied to +" }, title = { "PrivateBin" } }, {}, {
            render = function()
                return base
            end,
        })
        assert.same({ "󰌹 Work:abc", "copied to +" }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
        assert.same({ "PrivateBin" }, seen.title)
        local ns = vim.api.nvim_get_namespaces()["privatebin.hyperlink"]
        assert.equals(2, #vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, {}))
    end)

    it("defines link highlights that survive a colorscheme change", function()
        vim.cmd("colorscheme default")
        assert.equals("@markup.link.url", vim.api.nvim_get_hl(0, { name = "PrivateBinLink" }).link)
        assert.equals("@markup.link.label", vim.api.nvim_get_hl(0, { name = "PrivateBinLinkIcon" }).link)
    end)

    it("builds the link label from the instance name and paste id", function()
        local url = "https://bin.example?48544c7103a6b5a1#key"
        assert.equals("Work:48544c7103a6b5a1", privatebin.link_label(url, "Work"))
        assert.equals("bin.example:48544c7103a6b5a1", privatebin.link_label(url, nil))
        assert.equals("https://bin.example/", privatebin.link_label("https://bin.example/", "Work"))
        privatebin.setup({
            hyperlink_label = function(bin, id)
                return ("[%s] %s"):format(bin, id:sub(1, 6))
            end,
        })
        assert.equals("[Work] 48544c", privatebin.link_label(url, "Work"))
    end)

    it("only links with nvim-notify as vim.notify", function()
        local saved_notify, saved_mod = vim.notify, package.loaded["notify"]
        local fake = setmetatable({}, { __call = function() end })
        package.loaded["notify"], vim.notify = fake, fake
        assert.is_true(privatebin.can_link())
        privatebin.setup({ hyperlink = false })
        assert.is_false(privatebin.can_link())
        privatebin.setup()
        vim.notify = saved_notify
        assert.is_false(privatebin.can_link())
        package.loaded["notify"] = saved_mod
    end)

    it("gets the exact charwise visual selection", function()
        vim.api.nvim_win_set_cursor(0, { 2, 4 })
        vim.cmd("normal! vee\27")
        assert.equals("three\nfour", privatebin.get_text(buf, { 2, 3 }))
    end)
end)

describe("<Plug> mappings", function()
    local calls, command

    before_each(function()
        calls = {}
        command = privatebin.command
        privatebin.command = function(cmd)
            table.insert(calls, { range = cmd.range, line1 = cmd.line1, line2 = cmd.line2, bang = cmd.bang })
        end
        vim.cmd("enew!")
        vim.api.nvim_buf_set_lines(0, 0, -1, false, { "one", "two", "three" })
    end)

    after_each(function()
        privatebin.command = command
    end)

    it("shares the buffer in normal mode", function()
        vim.cmd([[execute "normal \<Plug>(PrivateBinShare)"]])
        assert.same({ { range = 0, line1 = 1, line2 = 1, bang = false } }, calls)
    end)

    it("shares the selection in visual mode", function()
        vim.api.nvim_win_set_cursor(0, { 2, 0 })
        vim.cmd([[execute "normal Vj\<Plug>(PrivateBinShare)"]])
        assert.same({ { range = 2, line1 = 2, line2 = 3, bang = false } }, calls)
    end)

    it("opens the menus with the interactive mapping", function()
        vim.cmd([[execute "normal V\<Plug>(PrivateBinShareInteractive)"]])
        assert.same({ { range = 2, line1 = 1, line2 = 1, bang = true } }, calls)
    end)
end)
