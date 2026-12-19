-- テストを走らせる Neovim と、テストが立てる子の Neovim の両方が読む
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.runtimepath:prepend(root)
vim.opt.runtimepath:prepend(root .. "/deps/mini.nvim")
vim.opt.swapfile = false

require("mini.test").setup()
