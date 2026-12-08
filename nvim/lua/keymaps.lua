-- Keymaps and navigation.
--
-- House rules:
--   * every mapping here is global and (except where noted) normal-mode only.
--   * Neovim gives buffer-local mappings precedence over global ones, so a
--     plugin that maps a key inside its own buffer (telescope's <C-u>/<C-d>
--     preview scrolling, nvim-tree's <CR>/q/..., and so on) keeps that key.
--     Nothing below reaches into a plugin window.
--   * no core motion is replaced by something that does not still perform the
--     motion: <C-d> is still "half page down", it just re-centres the cursor
--     afterwards with "zz".

local map = vim.keymap.set

-- ------------------------------- scrolling --------------------------------
-- keep the motion, then put the cursor in the middle of the screen
map("n", "<C-d>", "<C-d>zz", { desc = "half page down, centred" })
map("n", "<C-u>", "<C-u>zz", { desc = "half page up, centred" })

-- search: jump to the match, but land in the middle of the screen instead of
-- on the first or last visible line
map("n", "n", "nzzzv", { desc = "next match, centred" })
map("n", "N", "Nzzzv", { desc = "previous match, centred" })

-- ESC clears the search highlight (it has no other job in normal mode)
map("n", "<Esc>", "<cmd>nohlsearch<CR>", { silent = true, desc = "clear search highlight" })

-- --------------------------- window navigation ----------------------------
-- <C-h/j/k/l> in normal mode only.  In insert mode they stay "move the
-- cursor", so telescope's insert-mode <C-u>/<C-d> preview scrolling and every
-- plugin's insert-mode maps are untouched.
map("n", "<C-h>", "<C-w>h", { desc = "focus window left" })
map("n", "<C-j>", "<C-w>j", { desc = "focus window down" })
map("n", "<C-k>", "<C-w>k", { desc = "focus window up" })
map("n", "<C-l>", "<C-w>l", { desc = "focus window right" })

-- resize splits with CTRL + arrow keys, two cells at a time
map("n", "<C-Left>", "<cmd>vertical resize -2<CR>", { silent = true, desc = "narrower split" })
map("n", "<C-Right>", "<cmd>vertical resize +2<CR>", { silent = true, desc = "wider split" })
map("n", "<C-Up>", "<cmd>resize -2<CR>", { silent = true, desc = "shorter split" })
map("n", "<C-Down>", "<cmd>resize +2<CR>", { silent = true, desc = "taller split" })

-- --------------------------------- buffers --------------------------------
-- <leader> is space (set at the top of init.lua).  These are leader maps, so
-- they cannot collide with a plugin's single-key or <C-x> mappings.
map("n", "<leader>w", "<cmd>write<CR>", { silent = true, desc = "write buffer" })
map("n", "<leader>q", "<cmd>quit<CR>", { silent = true, desc = "quit window" })
map("n", "<leader>bn", "<cmd>bnext<CR>", { silent = true, desc = "next buffer" })
map("n", "<leader>bp", "<cmd>bprevious<CR>", { silent = true, desc = "previous buffer" })
map("n", "<leader>bd", "<cmd>bdelete<CR>", { silent = true, desc = "delete buffer" })
