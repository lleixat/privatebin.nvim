local doc_dir = vim.fn.getcwd() .. "/doc"
local doc = doc_dir .. "/privatebin.txt"

describe("vimdoc", function()
    local lines = vim.fn.readfile(doc)

    it("generates tags without error", function()
        vim.cmd("helptags " .. vim.fn.fnameescape(doc_dir))
        assert.equals(1, vim.fn.filereadable(doc_dir .. "/tags"))
    end)

    it("only links to existing tags", function()
        vim.cmd("helptags " .. vim.fn.fnameescape(doc_dir))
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
