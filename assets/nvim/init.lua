-- Bootstrap lazy.nvim ala https://lazy.folke.io/installation
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not (vim.uv or vim.loop).fs_stat(lazypath) then
	local lazyrepo = "https://github.com/folke/lazy.nvim.git"
	local out = vim.fn.system({ "git", "clone", "--filter=blob:none", "--branch=stable", lazyrepo, lazypath })
	if vim.v.shell_error ~= 0 then
		vim.api.nvim_echo({
			{ "Failed to clone lazy.nvim:\n", "ErrorMsg" },
			{ out, "WarningMsg" },
			{ "\nPress any key to exit..." },
		}, true, {})
		vim.fn.getchar()
		os.exit(1)
	end
end
vim.opt.rtp:prepend(lazypath)

-- Set <Space> as a more ergonomic leader key.
-- NOTE: MUST be done before anything else to ensure that key mappings get setup as expect.
-- TODO: Might be interesting to have multiple leaders to make certain keyhooks work.
vim.g.mapleader = " "
vim.g.maplocalleader = ","

-- Meta table hack to make defining keys binds in lazy less annoying.
-- plugins.foo.bar -> function(...) require('foo').bar(...) end.
-- Use brackets for submodules: plugins["foo.baz"].bar.
local plugins = setmetatable({}, {
	__index = function(t, mod)
		-- Build and cache a proxy for this module name
		local proxy = setmetatable({}, {
			__index = function(_, fn)
				return function(...)
					require(mod)[fn](...)
				end
			end,
		})
		rawset(t, mod, proxy) -- cache: next access hits the table directly, not __index
		return proxy
	end,
})

-- TODO continue "borrowing" plugins from https://www.lazyvim.org/plugins/coding
-- Flit or Leap seem worthwhile https://www.lazyvim.org/plugins/editor#flitnvim
-- https://github.com/folke/trouble.nvim
-- https://www.lazyvim.org/plugins/editor#todo-commentsnvim
-- https://www.lazyvim.org/plugins/ui#bufferlinenvim
-- https://www.lazyvim.org/plugins/ui#lualinenvim
-- https://www.lazyvim.org/plugins/ui#miniindentscope
-- https://github.com/folke/neoconf.nvim
-- https://github.com/folke/persistence.nvim
require("lazy").setup({
	{ import = "plugins" },
	{ import = "plugins.lang" },
	{
		"folke/which-key.nvim",
		event = "VeryLazy",
		init = function()
			vim.o.timeout = true
			vim.o.timeoutlen = 300
		end,
		tag = "v3.10.0", -- Pinned until https://github.com/folke/which-key.nvim/issues/809 is resolved.
		opts = {
			-- your configuration comes here
			-- or leave it empty to use the default settings
			-- refer to the configuration section below
		},
	},
	{
		"neanias/everforest-nvim",
		version = false,
		lazy = false,
		priority = 1000, -- make sure to load this before all the other start plugins
		config = function()
			require("everforest").setup({})
			vim.o.background = "dark"
			vim.cmd([[colorscheme everforest]])
		end,
	},
	{
		"romgrk/barbar.nvim",
		dependencies = {
			"lewis6991/gitsigns.nvim", -- OPTIONAL: for git status
			"nvim-tree/nvim-web-devicons", -- OPTIONAL: for file icons
		},
		init = function()
			vim.g.barbar_auto_setup = false
		end,
		opts = {
			-- lazy.nvim will automatically call setup for you. put your options here, anything missing will use the default:
			-- animation = true,
			-- insert_at_start = true,
			-- …etc.
		},
		version = "^1.0.0", -- optional: only update when a new 1.x version is released
	},
	{
		"ibhagwan/fzf-lua",
		dependencies = { "nvim-tree/nvim-web-devicons" },
		config = function()
			local fzf_lua = require("fzf-lua")

			fzf_lua.setup({
				ui_select = {},
			})

			vim.keymap.set("n", "<C-p>", fzf_lua.files, { desc = "Files" })
			vim.keymap.set("n", "<leader>f", fzf_lua.live_grep, { desc = "Live Search" })
		end,
	},
	-- Git diff info + blame support.
	{
		"lewis6991/gitsigns.nvim",
		config = true,
		keys = {
			{ "<leader>gb", "<Cmd>Gitsigns blame<CR>", mode = "n", desc = "Git Blame" },
		},
	},
	-- Multiplexer navigation
	{
		"smart-splits-nvim/smart-splits.nvim",
		lazy = false,
		keys = {
			{ "<C-h>", plugins["smart-splits"].move_cursor_left, mode = "n" },
		},
		config = function()
			local ss = require("smart-splits")
			local mux_utils = require("smart-splits.mux.utils")

			ss.setup({
				multiplexer_integration = "wezterm",
				disable_multiplexer_nav_when_zoomed = false,
				log_level = "trace",
			})

			-- mux_utils.startup()

			vim.keymap.set("n", "<C-h>", ss.move_cursor_left)
			vim.keymap.set("n", "<C-j>", ss.move_cursor_down)
			vim.keymap.set("n", "<C-k>", ss.move_cursor_up)
			vim.keymap.set("n", "<C-l>", ss.move_cursor_right)
		end,
	},
	{
		-- Comment toggler powered by treesitter and friends
		"numToStr/Comment.nvim",
		dependencies = { "JoosepAlviste/nvim-ts-context-commentstring" },
		keys = {
			{ "<leader>/", "<Plug>(comment_toggle_linewise_current)", mode = "n", desc = "Comment toggle current line" },
			{ "<leader>/", "<Plug>(comment_toggle_linewise_visual)", mode = "v", desc = "Comment toggle current line" },
		},
		config = function()
			require("Comment").setup({
				mappings = false,
				pre_hook = require("ts_context_commentstring.integrations.comment_nvim").create_pre_hook(),
			})
		end,
	},
	{
		-- Support yanking to system clipboards across SSH
		"ojroques/nvim-osc52",
		config = function()
			require("osc52").setup({
				max_length = 0, -- Maximum length of selection (0 for no limit)
				silent = true, -- Disable message on successful copy
				trim = false, -- Trim surrounding whitespaces before copy
			})

			-- Configure yanking to also copy to the system clipboard via OSC
			local function copy()
				if vim.v.event.operator == "y" and vim.v.event.regname == "" then
					require("osc52").copy_register("")
				end
			end

			vim.api.nvim_create_autocmd("TextYankPost", { callback = copy })
		end,
	},

	{
		-- NERDTree provides a file browser
		-- TODO: Consider replacing with https://github.com/nvim-neo-tree/neo-tree.nvim
		"scrooloose/nerdtree",
		config = function()
			vim.cmd([[ let g:NERDTreeRepsectWildIgnore = 1 ]])
		end,
		lazy = false,
		keys = {
			{ "<leader>d", ":NERDTreeToggle<CR>", desc = "Toggle File Tree" },
			{ "<leader>D", ":NERDTreeFind<CR>", desc = "Find in File Tree" },
		},
	},

	{
		"L3MON4D3/LuaSnip",
		version = "2.*",
		build = "make install_jsregexp",
		config = function()
			-- TODO lua snippets seem ripe for a fennel integration.

			-- See https://github.com/L3MON4D3/LuaSnip/blob/master/DOC.md#config-options
			require("luasnip").setup({
				update_events = { "TextChanged", "TextChangedI" },
			})

			require("luasnip.loaders.from_lua").lazy_load({
				paths = { "./lua/snippets", "./lua/snips" },
			})
		end,
		keys = {
			{
				"<leader>es",
				plugins["luasnip.loaders"].edit_snippet_files,
				"n",
				desc = "Edit Snippets",
			},
		},
	},
	-- Treesitter is a better syntax highlighter for neovim.
	{
		"nvim-treesitter/nvim-treesitter",
		branch = "main",
		lazy = false,
		build = ":TSUpdate",
		opts_extend = { "ensure_installed" },
		opts = {
			ensure_installed = {
				"lua",
				"vim",
				"vimdoc",
				"markdown",
				"markdown_inline",
				"query",
				"regex",
				"bash",
				"json",
				"yaml",
				"toml",
			},
		},
		config = function(_, opts)
			vim.api.nvim_create_autocmd("User", {
				pattern = "TSUpdate",
				callback = function()
					-- Configure any custom parsers from parser_config
					for name, config in pairs(opts.parser_config) do
						require("nvim-treesitter.parsers")[name] = config
					end
				end,
			})

			local ts = require("nvim-treesitter")
			ts.setup({ install_dir = vim.fn.stdpath("data") .. "/site" })

			-- install from the accumulated opts.ensure_installed
			ts.install(opts.ensure_installed or {})

			-- Indentation (experimental)
			vim.bo.indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"

			-- TS folding
			-- vim.opt.foldmethod = "expr"
			-- vim.opt.foldexpr = "v:lua.vim.treesitter.foldexpr()"

			-- TS highlighting for all files.
			vim.api.nvim_create_autocmd("FileType", {
				callback = function()
					pcall(vim.treesitter.start)
				end,
			})
		end,
	},
	{
		"kevinhwang91/nvim-ufo",
		dependencies = { "kevinhwang91/promise-async" },
		keys = {
			{ "zR", plugins.ufo.openAllFolds, mode = "n" },
			{ "zM", plugins.ufo.closeAllFolds, mode = "n" },
		},
		config = function()
			vim.o.foldcolumn = "1" -- '0' is not bad
			vim.o.foldlevel = 99 -- Using ufo provider need a large value, feel free to decrease the value
			vim.o.foldlevelstart = 99
			vim.o.foldenable = true
			vim.o.fillchars = "eob: ,fold: ,foldopen:,foldsep: ,foldinner: ,foldclose:"

			require("ufo").setup({
				provider_selector = function(bufnr, filetype, buftype)
					return { "lsp", "treesitter", "indent" }
				end,
			})
		end,
	},
	{
		-- Easily open a file on GitHub for sharing. Defaults to the branch and falls back to the commit.
		-- Kinda slow but better than manually searching.
		"almo7aya/openingh.nvim",
		keys = {
			{ "gog", "<cmd>OpenInGHFile<cr>", mode = "n", desc = "Open In GitHub" },
			{ "gog", "<cmd>OpenInGHFileLines<cr>", mode = "v", desc = "Open In GitHub" },
		},
	},
	{
		"rickhowe/diffchar.vim",
		config = function()
			-- Use bold/underline on adjacent chars instead of virtual blank columns.
			vim.g.DiffDelPosVisible = 1

			-- Disable diffchar default keymaps.
			-- See: https://github.com/rickhowe/diffchar.vim/issues/21
			vim.cmd([[
      nmap <leader>g <Nop>
      nmap <leader>p <Nop>
    ]])
		end,
	},
	{
		"dlyongemallo/diffview-plus.nvim",
		opts = {
			preferred_adapter = "jj",
			enhanced_diff_hl = true,
			git_cmd = { "git", "-c", "diff.external=difft" },
			diffopt = { algorithm = "histogram" },
		},
	},
	{
		"m00qek/baleia.nvim",
		config = function()
			-- For some reason neogit expects baleia to be on vim.g rather than requiring it?
			vim.g.baleia = require("baleia").setup({})
		end,
	},
	{
		"NeogitOrg/neogit",
		dependencies = {
			"nvim-lua/plenary.nvim",
			"dlyongemallo/diffview.nvim",
			"m00qek/baleia.nvim",
			-- "esmuellert/codediff.nvim",
			"ibhagwan/fzf-lua",
		},
		opts = {
			treesitter_diff_highlight = true,
			word_diff_highlight = true,
			graph_style = "ascii",
			log_pager = { "delta", "--width", "117" },
			diff_viewer = "diffview", -- codediff is cool but diffview works better with neogit.
			-- kind = "floating",
			-- floating = {
			-- 	relative = "editor",
			-- 	width = 0.9,
			-- 	height = 0.9,
			-- 	style = "minimal",
			-- 	border = "rounded",
			-- },
		},
		keys = {
			{ "<leader>gg", "<cmd>Neogit<cr>", mode = "n", desc = "Open Neogit" },
		},
	},
	{
		"NicholasZolton/neojj",
		version = "^1.0.0", -- recommended: track 1.x releases (see Versioning below)
		lazy = true,
		dependencies = {
			"nvim-lua/plenary.nvim",
			"dlyongemallo/diffview.nvim",
			"ibhagwan/fzf-lua",
		},
		cmd = "Neojj",
		keys = {
			{ "<leader>jj", "<cmd>Neojj<cr>", desc = "Show Neojj UI" },
		},
		opts = {
			treesitter_diff_highlight = true,
			word_diff_highlight = true,
			graph_style = "ascii",
			log_pager = { "delta", "--width", "117" },
			diff_viewer = "diffview", -- codediff is cool but diffview works better with neogit.
		},
	},
	{
		"julienvincent/hunk.nvim",
		dependencies = {
			"MunifTanjim/nui.nvim",
		},
		cmd = { "HunkDiffView", "HunkDiffEditor" },
		config = function()
			require("hunk").setup() -- optional
		end,
	},
	{
		"pwntester/octo.nvim",
		cmd = "Octo",
		opts = {
			picker = "fzf-lua",
			enable_builtin = true,
			use_local_fs = true,
			ui = {
				use_signcolumn = true,
			},
		},
		keys = {
			{
				"<leader>oi",
				"<CMD>Octo issue list<CR>",
				desc = "List GitHub Issues",
			},
			{
				"<leader>op",
				"<CMD>Octo pr list<CR>",
				desc = "List GitHub PullRequests",
			},
			{
				"<leader>od",
				"<CMD>Octo discussion list<CR>",
				desc = "List GitHub Discussions",
			},
			{
				"<leader>on",
				"<CMD>Octo notification list<CR>",
				desc = "List GitHub Notifications",
			},
			{
				"<leader>os",
				function()
					require("octo.utils").create_base_search_command({ include_current_repo = true })
				end,
				desc = "Search GitHub",
			},
		},
		dependencies = {
			"nvim-lua/plenary.nvim",
			"ibhagwan/fzf-lua",
			"nvim-tree/nvim-web-devicons",
		},
	},
}, {
	change_detection = {
		enabled = false,
	},
})

-- Persistent undo
-- TODO use persitent.nvim?
vim.opt.undodir = vim.fn.stdpath("cache") .. "/undo"
vim.opt.undofile = true

vim.opt.diffopt:append({ "algorithm:histogram" })
vim.opt.fillchars:append({ diff = "╱" })

-- TODO convert to lua.
vim.cmd([[
	set spell
	set spelllang=en,cjk
	set spellsuggest=best,9

	" Yanks to the system clipboard
	set clipboard=unnamed
	" Faster saving
	nnoremap <leader>w :w<CR>
	" Remap jk to esc. the "Smash" setting
	imap jk <Esc>
	" Only insert one space between sentences when wrapping comments
	set nojoinspaces
	" Don't wrap lines by default
	set nowrap
	" Only expand tabs to 4 spaces. Defaults to 8 which is too much.
	set tabstop=4
	set shiftwidth=4
	" search case insensitively until a capital becomes present.
	set ignorecase
	set smartcase
	" Move vertically over wrapped lines
	nnoremap j gj
	nnoremap k gk

	" Show line numbers
	set number
	" Use smart case searching
	set smartcase
	" Make sure Vim returns to the same line when you reopen a file.
	" TODO: There's gotta be a better way to handle this at this point.
	augroup line_return
		au!
		au BufReadPost *
			\ if line("'\"") > 0 && line("'\"") <= line("$") |
			\     execute 'normal! g`"zvzz' |
			\ endif
	augroup END

	" Visible white space
	set list listchars=tab:▸\ ,trail:▫

	" No Bells
	set noerrorbells visualbell t_vb=

	cnoreabbrev Q qall
]])
