vim.pack.add({
	{ src = "https://github.com/rebelot/kanagawa.nvim", name = "kanagawa" },
})

require("kanagawa").setup({
	transparent = true,
	theme = "wave",
})

vim.cmd("colorscheme kanagawa-wave")
