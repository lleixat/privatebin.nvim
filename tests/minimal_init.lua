local plenary = vim.env.PLENARY_DIR or vim.fn.stdpath("data") .. "/lazy/plenary.nvim"
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.rtp:prepend(plenary)
vim.cmd("runtime plugin/plenary.vim")
vim.cmd("runtime plugin/privatebin.lua")
