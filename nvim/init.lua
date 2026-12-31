-- Neovim config
--
-- Three things live here:
--   1. a transparent background, so kitty's background_opacity (60%) shows
--      through nvim as well - without this nvim paints its own solid
--      background and the terminal looks opaque again
--   2. scrolling behaviour (smooth scrolling, a useful scrolloff, mouse wheel)
--   3. the keymaps, in lua/keymaps.lua
--
-- kitty-scrollback.nvim's setup lives in plugin/ so it loads after the
-- packages.

-- the leader keys have to be set before any plugin (or keymaps.lua) creates a
-- mapping, otherwise the maps are built with the old leader
vim.g.mapleader = " "
vim.g.maplocalleader = " "

vim.opt.termguicolors = true
vim.opt.background = "dark"

-- colorscheme matching the desktop environment (Catppuccin Mocha)
vim.cmd.colorscheme("catppuccin")

-- relative line numbers: the cursor line shows the absolute number, every
-- other line is numbered relative to it
vim.opt.number = true
vim.opt.relativenumber = true
vim.opt.signcolumn = "no"

-- transparency and markdown heading colors
local function apply_theme_customizations()
    -- transparency: let the terminal background shine through while preserving text foregrounds
    for _, group in ipairs({ "Normal", "NormalNC", "SignColumn", "EndOfBuffer", "NormalFloat", "FloatBorder" }) do
        local hl = vim.api.nvim_get_hl(0, { name = group })
        hl.bg = "NONE"
        hl.ctermbg = "NONE"
        vim.api.nvim_set_hl(0, group, hl)
    end

    -- Markdown headings: # is blue, ## is orange, ### is yellow, etc.
    local heading_colors = {
        "#89b4fa", -- H1: Blue
        "#fab387", -- H2: Peach / Orange
        "#f9e2af", -- H3: Yellow
        "#a6e3a1", -- H4: Green
        "#74c7ec", -- H5: Sapphire / Sky
        "#cba6f7", -- H6: Mauve / Purple
    }
    for i, color in ipairs(heading_colors) do
        local hl_def = { fg = color, bold = true }
        -- Treesitter heading and delimiter groups
        vim.api.nvim_set_hl(0, "@markup.heading." .. i, hl_def)
        vim.api.nvim_set_hl(0, "@markup.heading." .. i .. ".markdown", hl_def)
        vim.api.nvim_set_hl(0, "@markup.heading." .. i .. ".delimiter", hl_def)
        vim.api.nvim_set_hl(0, "@markup.heading." .. i .. ".delimiter.markdown", hl_def)
        -- Vim regex syntax groups
        vim.api.nvim_set_hl(0, "markdownH" .. i, hl_def)
        vim.api.nvim_set_hl(0, "markdownH" .. i .. "Delimiter", hl_def)
    end
end

apply_theme_customizations()

-- re-apply customizations if colorscheme changes
vim.api.nvim_create_autocmd("ColorScheme", {
    pattern = "*",
    callback = apply_theme_customizations,
})

-- ---------------------------------- scrolling -----------------------------
-- smoothscroll makes CTRL-D/CTRL-U, CTRL-F/CTRL-B, the mouse wheel and j/k
-- over wrapped lines move by screen line instead of jumping a whole line at a
-- time.  It needs no plugin.
vim.opt.smoothscroll = true

-- keep eight lines of context above and below the cursor, so the view does
-- not sit glued to the edge of the screen
vim.opt.scrolloff = 8
vim.opt.sidescrolloff = 8

-- mouse wheel: 2 lines per notch instead of nvim's default 3, and 6 columns
-- horizontally.  "a" turns the mouse on in every mode (click, drag, wheel).
vim.opt.mouse = "a"
vim.opt.mousescroll = "ver:2,hor:6"

-- wrap long lines at word boundaries and keep the indentation of the wrapped
-- part, which makes prose and long log lines readable
vim.opt.wrap = true
vim.opt.linebreak = true
vim.opt.breakindent = true

-- no swap file / backup files cluttering the config dir
vim.opt.swapfile = false
vim.opt.undofile = false
vim.opt.backup = false
vim.opt.writebackup = false
vim.opt.shada = ""

-- --------------------------------- clipboard ------------------------------
-- Make every yank/delete use the system clipboard, so selecting text and
-- pressing y copies it for other apps too.  wl-clipboard is installed, so
-- Neovim auto-detects wl-copy/wl-paste as the "+"/"*" provider.
vim.opt.clipboard = "unnamedplus"

-- Fallback for machines without wl-clipboard/xclip/xsel (e.g. over SSH):
-- Neovim ships an OSC 52 provider and kitty accepts OSC 52 writes by default.
--
-- Probe the executables instead of calling has("clipboard"): that call caches
-- its answer, and asking it before defining g:clipboard would freeze it at 0
-- (kitty-scrollback checks it again after the yank to decide whether to
-- close).
if
    vim.fn.executable("wl-copy") == 0
    and vim.fn.executable("xclip") == 0
    and vim.fn.executable("xsel") == 0
then
    local osc52 = require("vim.ui.clipboard.osc52")
    vim.g.clipboard = {
        name = "OSC 52",
        copy = { ["+"] = osc52.copy("+"), ["*"] = osc52.copy("*") },
        paste = { ["+"] = osc52.paste("+"), ["*"] = osc52.paste("*") },
    }
end

-- ----------------------------------- keymaps ------------------------------
require("keymaps")

-- Normal mode: move single line without altering indentation
vim.keymap.set("n", "<A-j>", ":m .+1<CR>", { silent = true, desc = "Move line down" })
vim.keymap.set("n", "<A-k>", ":m .-2<CR>", { silent = true, desc = "Move line up" })

-- Visual mode: move selected block without altering indentation
vim.keymap.set("v", "<A-j>", ":m '>+1<CR>gv", { silent = true, desc = "Move selection down" })
vim.keymap.set("v", "<A-k>", ":m '<-2<CR>gv", { silent = true, desc = "Move selection up" })

vim.keymap.set({ "n", "v" }, "H", "^", { desc = "Jump to start of line text" })
vim.keymap.set({ "n", "v" }, "L", "$", { desc = "Jump to end of line" })
