return {
	{
		"anomalyco/blood",
		name = "blood.nvim",
		dependencies = { "nvim-treesitter/nvim-treesitter" },
		config = function(plugin)
			vim.opt.rtp:append(plugin.dir .. "/editors/nvim")
			vim.cmd("runtime! ftdetect/blood.lua")

			local parser_config = require("nvim-treesitter.parsers").get_parser_configs()
			parser_config.blood = {
				install_info = {
					url = "https://github.com/anomalyco/tree-sitter-blood",
					branch = "main",
					files = { "src/parser.c", "src/scanner.c" },
					generate_requires_npm = false,
					requires_generate_from_grammar = false,
				},
				filetype = "blood",
			}

			vim.api.nvim_create_autocmd("FileType", {
				pattern = "blood",
				callback = function()
					vim.treesitter.start()
					vim.wo[0][0].foldmethod = "expr"
					vim.wo[0][0].foldexpr = "v:lua.vim.treesitter.foldexpr()"
					vim.wo[0][0].foldlevel = 99
				end,
			})

			vim.lsp.config("blood", {
				cmd = { "blood", "lsp" },
				filetypes = { "blood" },
				root_dir = function(bufnr, on_dir)
					local name = vim.api.nvim_buf_get_name(bufnr)
					local root = vim.fs.root(name, "workspace.blood")
						or vim.fs.root(name, "package.blood")
						or vim.fs.root(name, ".git")
					if root then
						on_dir(root)
					end
				end,
			})
			vim.lsp.enable("blood")
		end,
	},
}
