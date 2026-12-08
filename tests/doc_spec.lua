local doc_dir = vim.fn.getcwd() .. "/doc"
local doc = doc_dir .. "/privatebin.txt"

-- Run :helptags in a clean child Neovim: plenary swaps the global assert for
-- luassert, which returns extra values and breaks the Lua :helptags of nightly
local function helptags()
    local res = vim.system(
        { vim.v.progpath, "--clean", "--headless", "-c", "helptags " .. vim.fn.fnameescape(doc_dir), "-c", "qa!" },
        { text = true }
    ):wait()
    return res.code, vim.trim(res.stderr .. res.stdout)
end

describe("vimdoc", function()
    local lines = vim.fn.readfile(doc)

    it("generates tags without error", function()
        local code, output = helptags()
        assert.equals("", output)
        assert.equals(0, code)
        assert.equals(1, vim.fn.filereadable(doc_dir .. "/tags"))
    end)

    it("only links to existing tags", function()
        assert.equals(0, (helptags()))
        local known = {}
        for _, tags in ipairs({ doc_dir .. "/tags", vim.env.VIMRUNTIME .. "/doc/tags" }) do
            for _, entry in ipairs(vim.fn.readfile(tags)) do
                known[entry:match("^[^\t]+")] = true
            end
        end
        local missing = {}
        for _, line in ipairs(lines) do
            for tag in line:gmatch("|([^|%s]+)|") do
                if not known[tag] then
                    table.insert(missing, tag)
                end
            end
        end
        assert.same({}, missing)
    end)

    it("keeps lines within 78 columns", function()
        local long = {}
        for i, line in ipairs(lines) do
            if vim.fn.strdisplaywidth(line) > 78 then
                table.insert(long, ("%d: %s"):format(i, line))
            end
        end
        assert.same({}, long)
    end)
end)
