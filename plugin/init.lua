-- patch_it.nvim plugin entry point
-- This file is automatically loaded by neovim

if vim.g.loaded_patch_it then return end
vim.g.loaded_patch_it = 1

-- Load the plugin module
require("patch_it")
