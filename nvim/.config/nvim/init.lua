vim.g.mapleader = ","

-- Load settings
require("config.runtime")
require("config.options")
require("config.keymaps")
require("config.autocmds")

-- Load plugins
require("config.lazy")

require("config.lsp")
require("config.completion")
require("features.palette")
require("features.review")
require("features.ask").setup()
require("features.agent").setup()
require("features.preview").setup()

