-- End-to-end tests of privatebin.nvim against a local PrivateBin container.
-- Run through tests/e2e/run.sh (make e2e), which starts the container and
-- writes the CLI config this script reads.
local CONFIG = assert(os.getenv("E2E_CONFIG"), "E2E_CONFIG is not set")
local PORT = assert(os.getenv("E2E_PORT"), "E2E_PORT is not set")
local pb = require("privatebin")

local passed, failed = 0, 0
local function check(name, cond, detail)
    if cond then
        passed = passed + 1
        io.stdout:write("  ok   " .. name .. "\n")
    else
        failed = failed + 1
        io.stdout:write("  FAIL " .. name .. (detail and ("  -> " .. vim.inspect(detail)) or "") .. "\n")
    end
end

-- Stubs
local opened, notes, secret, answers = {}, {}, nil, {}
vim.ui.open = function(url)
    table.insert(opened, url)
end
vim.notify = function(msg, level)
    table.insert(notes, { msg = msg, level = level or vim.log.levels.INFO })
end
vim.fn.inputsecret = function()
    return secret
end
vim.ui.select = function(_, opts, cb)
    cb(answers[opts.prompt])
end

local function sh(cmd)
    local res = vim.system(cmd, { text = true }):wait()
    return res.code, res.stdout or "", res.stderr or ""
end

local function paste_id(url)
    return url:match("%?([%w]+)#")
end

-- Metadata from the server API. Reading a burn paste deletes it.
local function api(url)
    local host = url:match("^(https?://[^?/]+)")
    local _, out = sh({ "curl", "-s", "-H", "X-Requested-With: JSONHttpRequest", host .. "/?" .. paste_id(url) })
    local data = vim.json.decode(out)
    if data.status ~= 0 then
        return nil
    end
    return {
        formatter = data.adata[2],
        discussion = data.adata[3] == 1,
        burn = data.adata[4] == 1,
        ttl = data.meta.time_to_live,
    }
end

local function show(url, password)
    local cmd = { "privatebin", "-c", CONFIG, "show", "--insecure", "-o", "json", url }
    if password then
        vim.list_extend(cmd, { "--password", password })
    end
    local code, out = sh(cmd)
    if code ~= 0 then
        return nil
    end
    return vim.base64.decode(vim.json.decode(out).paste.data)
end

local function near(ttl, seconds)
    return ttl and math.abs(ttl - seconds) <= 5
end

local function setup(extra)
    pb.setup(vim.tbl_deep_extend("force", {
        config_file = CONFIG,
        register = "a",
        presets = {
            secret = { expire = "10min", burn = true, password = true },
            share = { expire = "1week", burn = false },
        },
    }, extra or {}))
end

--- Fill a fresh buffer, optionally make a visual selection, run a command.
--- Returns the URL put in register a (or nil) once the command settles.
local function run(spec)
    setup(spec.setup)
    opened, notes, secret, answers = {}, {}, spec.secret, spec.answers or {}
    vim.cmd("enew!")
    vim.api.nvim_buf_set_lines(0, 0, -1, false, spec.lines or { "local x = 1", "print(x)", "return x" })
    vim.bo.filetype = spec.ft or "lua"
    vim.fn.setreg("a", "")
    if spec.visual then
        vim.api.nvim_win_set_cursor(0, spec.visual.from)
        vim.cmd("normal! " .. spec.visual.keys .. "\27")
    end
    vim.cmd(spec.cmd)
    local function errored()
        for _, n in ipairs(notes) do
            if n.level >= vim.log.levels.WARN then
                return true
            end
        end
    end
    vim.wait(spec.wait or 10000, function()
        return vim.fn.getreg("a") ~= "" or errored()
    end, 20)
    local url = vim.fn.getreg("a")
    return url ~= "" and url or nil
end

local function last_note()
    return (notes[#notes] or {}).msg or ""
end

local function case(title, fn)
    io.stdout:write(title .. "\n")
    local ok, err = pcall(fn)
    if not ok then
        check("no Lua error", false, err)
    end
end

local LUA = "local x = 1\nprint(x)\nreturn x"

case("1. whole buffer, CLI defaults (burn, 1day), lua -> syntaxhighlighting", function()
    local url = run({ cmd = "PrivateBin" })
    check("URL in register", url ~= nil, notes)
    check("first instance used", url and vim.startswith(url, "http://127.0.0.1:" .. PORT), url)
    check("not opened (burn)", #opened == 0, opened)
    check(
        "notification mentions copy and burn",
        last_note():find("copied to a") and last_note():find("burn"),
        last_note()
    )
    local m = api(url)
    check("burn", m and m.burn, m)
    check("expire 1day", m and near(m.ttl, 86400), m)
    check("formatter syntaxhighlighting", m and m.formatter == "syntaxhighlighting", m)
    check("no discussion", m and not m.discussion, m)
    check("deleted after read", api(url) == nil)
end)

case("2. whole buffer content, noburn -> opened in browser", function()
    local url = run({ cmd = "PrivateBin noburn" })
    check("content is the whole buffer", show(url) == LUA, show(url))
    check("opened", opened[1] == url, opened)
end)

case("3. markdown filetype -> markdown formatter", function()
    local url = run({ cmd = "PrivateBin noburn", ft = "markdown", lines = { "# Title", "", "- item" } })
    local m = api(url)
    check("formatter markdown", m and m.formatter == "markdown", m)
    check("content", show(url) == "# Title\n\n- item", show(url))
end)

case("4. no filetype -> plaintext", function()
    local m = api(run({ cmd = "PrivateBin noburn", ft = "" }))
    check("formatter plaintext", m and m.formatter == "plaintext", m)
end)

case("5. line range without visual selection", function()
    vim.fn.setpos("'<", { 0, 0, 0, 0 })
    vim.fn.setpos("'>", { 0, 0, 0, 0 })
    local url = run({ cmd = "2,3PrivateBin noburn" })
    check("lines 2-3", show(url) == "print(x)\nreturn x", show(url))
end)

case("6. charwise visual selection", function()
    local url = run({ cmd = "'<,'>PrivateBin noburn", visual = { from = { 1, 6 }, keys = "vj0f(" } })
    check("exact charwise text", show(url) == "x = 1\nprint(", show(url))
end)

case("7. linewise visual selection", function()
    local url = run({ cmd = "'<,'>PrivateBin noburn", visual = { from = { 1, 3 }, keys = "Vj" } })
    check("full lines 1-2", show(url) == "local x = 1\nprint(x)", show(url))
end)

case("8. blockwise visual selection", function()
    local url = run({ cmd = "'<,'>PrivateBin noburn", visual = { from = { 1, 0 }, keys = "\22jjl" } })
    check("2-column block", show(url) == "lo\npr\nre", show(url))
end)

case("9. expire values: 5min, 1hour, 1week, 1month, 1year, never", function()
    local expected =
        { ["5min"] = 300, ["1hour"] = 3600, ["1week"] = 604800, ["1month"] = 2592000, ["1year"] = 31536000 }
    for value, ttl in pairs(expected) do
        local m = api(run({ cmd = "PrivateBin noburn expire=" .. value }))
        check("expire=" .. value, m and near(m.ttl, ttl), m)
    end
    local m = api(run({ cmd = "PrivateBin noburn never" }))
    check("never (bare value) -> no ttl", m and m.ttl == nil, m)
end)

case("10. open discussion", function()
    local m = api(run({ cmd = "PrivateBin noburn discussion" }))
    check("discussion enabled", m and m.discussion and not m.burn, m)
end)

case("11. burn + discussion rejected before sending", function()
    local url = run({ cmd = "PrivateBin burn discussion" })
    check("no paste", url == nil)
    check("clear error", last_note():find("cannot be combined") ~= nil, last_note())
    url = run({ cmd = "PrivateBin discussion" })
    check(
        "burn from CLI config also rejected",
        url == nil and last_note():find("cannot be combined") ~= nil,
        last_note()
    )
end)

case("12. password", function()
    local url = run({ cmd = "PrivateBin noburn password", secret = "s3cret" })
    check("unreadable without password", show(url) == nil)
    check("readable with password", show(url, "s3cret") == LUA)
    url = run({ cmd = "PrivateBin noburn password", secret = "" })
    check("empty password -> no password", show(url) == LUA)
end)

case("13. preset secret (10min, burn, password)", function()
    local url = run({ cmd = "PrivateBin secret", secret = "pw" })
    local m = api(url)
    check("10min + burn", m and near(m.ttl, 600) and m.burn, m)
    check("not opened", #opened == 0, opened)
end)

case("14. preset + override, preset share", function()
    local m = api(run({ cmd = "PrivateBin secret expire=1hour", secret = "pw" }))
    check("secret expire=1hour", m and near(m.ttl, 3600) and m.burn, m)
    local url = run({ cmd = "PrivateBin share" })
    m = api(url)
    check("share: 1week, no burn", m and near(m.ttl, 604800) and not m.burn, m)
    check("share: readable without password", show(url) == LUA)
end)

case("15. default resets to the CLI value", function()
    local m = api(run({ cmd = "PrivateBin share expire=default" }))
    check("expire back to 1day", m and near(m.ttl, 86400), m)
    m = api(run({ cmd = "PrivateBin noburn formatter=default" }))
    check("formatter back to CLI plaintext", m and m.formatter == "plaintext", m)
    m = api(run({ cmd = "PrivateBin noburn formatter=markdown" }))
    check("explicit formatter=markdown on lua", m and m.formatter == "markdown", m)
end)

case("16. setup paste options and formatter=false", function()
    local m =
        api(run({ cmd = "PrivateBin", setup = { paste = { expire = "1week", burn = false, formatter = false } } }))
    check("setup expire/burn used", m and near(m.ttl, 604800) and not m.burn, m)
    check("formatter=false -> CLI plaintext", m and m.formatter == "plaintext", m)
end)

case("17. bin selection (name with spaces)", function()
    local url = run({ cmd = [[PrivateBin noburn bin=Local\ Alias]] })
    check(
        "second instance",
        url and vim.startswith(url, "http://localhost:" .. PORT),
        { url = url, note = last_note() }
    )
end)

case("18. unreachable instance", function()
    local url = run({ cmd = "PrivateBin noburn bin=Down", wait = 45000 })
    check("no URL", url == nil)
    check("error notified", last_note():find("privatebin exited") ~= nil, last_note())
end)

case("19. invalid arguments and empty buffer", function()
    run({ cmd = "PrivateBin foo" })
    check("unknown argument", last_note():find("unknown argument") ~= nil, last_note())
    run({ cmd = "PrivateBin burn=maybe" })
    check("bad boolean", last_note():find("expects true or false") ~= nil, last_note())
    run({ cmd = "PrivateBin", lines = { "", "  " } })
    check("empty buffer warns", last_note():find("nothing to share") ~= nil, last_note())
end)

case("20. interactive menu", function()
    local url = run({
        cmd = "PrivateBin!",
        answers = { Expiration = "1week", ["Burn after reading"] = "no", Password = "yes", Formatter = "markdown" },
        secret = "menu",
    })
    local m = api(url)
    check("menu values applied", m and near(m.ttl, 604800) and not m.burn and m.formatter == "markdown", m)
    check("menu password", show(url) == nil and show(url, "menu") == LUA)
    url = run({
        cmd = "PrivateBin!",
        answers = { Expiration = "keep", ["Burn after reading"] = "keep", Password = "no", Formatter = "keep" },
    })
    m = api(url)
    check("keep -> CLI defaults", m and near(m.ttl, 86400) and m.burn and m.formatter == "syntaxhighlighting", m)
    url = run({ cmd = "PrivateBin!", answers = { Expiration = "1hour" } })
    check("cancel -> no paste", url == nil and last_note():find("cancelled") ~= nil, last_note())
    url = run({
        cmd = "'<,'>PrivateBin! share",
        visual = { from = { 2, 0 }, keys = "V" },
        answers = { Expiration = "keep", ["Burn after reading"] = "keep", Password = "no", Formatter = "keep" },
    })
    m = api(url)
    check("menu on selection keeps preset", m and near(m.ttl, 604800) and not m.burn, m)
    check("menu on selection content", show(url) == "print(x)", show(url))
end)

case("21. result handling options", function()
    local url = run({ cmd = "PrivateBin noburn", setup = { open_cmd = { "true" }, notify = false } })
    check("open_cmd used instead of vim.ui.open", url and #opened == 0, opened)
    check("notify=false", #notes == 0, notes)
    run({ cmd = "PrivateBin burn", setup = { open_when_burn = true } })
    check("open_when_burn opens burn paste", #opened == 1, opened)
    setup({ copy = false })
    notes = {}
    vim.fn.setreg("a", "")
    vim.cmd("PrivateBin noburn")
    vim.wait(10000, function()
        return #notes > 0
    end, 20)
    check("copy=false keeps register empty", vim.fn.getreg("a") == "" and notes[1].msg:find("^http") ~= nil, notes)
end)

case("22. completion", function()
    setup()
    local c = pb.complete("bin=")
    check("bin completion lists CLI instances", vim.tbl_contains(c, "bin=Local PrivateBin"), c)
    check("preset completion", vim.tbl_contains(pb.complete("sec"), "secret"))
    check("expire completion", vim.tbl_contains(pb.complete("expire=1w"), "expire=1week"))
end)

io.stdout:write(("\n%d passed, %d failed\n"):format(passed, failed))
vim.cmd(failed == 0 and "qa!" or "cq!")
