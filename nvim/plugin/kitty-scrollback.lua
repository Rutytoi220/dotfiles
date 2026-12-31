-- kitty-scrollback.nvim setup
--
-- Lives in plugin/ so it is sourced *after* the packages in
-- ~/.local/share/nvim/site/pack/mikesmithgh/start are loaded.
--
-- IMPORTANT: setup() takes a *table of named configs*, not an options table.
-- configs[1] is the global config - it is applied to every invocation - and
-- the other entries are picked by name with the kitten's --config argument.
-- An options table passed directly to setup() is silently ignored, because
-- the plugin looks up configs[1] and finds nothing there.
--
-- The kitten is wired up in kitty.conf:
--   ctrl+shift+h  opens the whole scrollback
--   ctrl+shift+g  opens the output of the last command
--
-- With the kitten mappings generated into kitty.conf, ctrl+shift+h opens
-- kitty's scrollback buffer in nvim, where it can be searched, copied and
-- executed.  See :KittyScrollbackCheckHealth for the state of the setup.

-- The paste window is a small float that opens at the selection and holds the
-- text you copy into it for editing.  Do not stretch it over the whole screen:
-- it sits on top of the scrollback, so a full-screen paste window hides the
-- buffer behind the few lines it contains.

require("kitty-scrollback").setup({
  -- the global config, used by every invocation
  {
    -- the scrollback window looks like the rest of the setup: transparent, and
    -- the same font as the terminal
    paste_window = {
      highlight_as_normal_win = true,
      hide_footer = false,
      winblend = 0,
      yank_register = "",
      yank_register_enabled = true,
    },

    -- read the whole scrollback, not just what is on screen, and keep the ANSI
    -- colours so the output still looks like it did in the terminal
    kitty_get_text = {
      ansi = true,
      extent = "all",
      clear_selection = true,
    },

    -- the little status window in the corner while it loads
    status_window = {
      enabled = true,
      style_simple = false,
      autoclose = true,
      show_timer = true,
    },

    -- close the window once the text has been yanked
    close_after_yank = true,

    -- a wider column while reading the text, so long lines do not wrap
    scrollback_columns = 300,

    -- write the buffer to a temporary file as well, so rg and friends can
    -- search it
    scrollback_tempfile = true,

    -- the default keymaps inside the scrollback window
    keymaps_enabled = true,

    callbacks = {
      -- Runs once the scrollback buffer is loaded and the cursor is placed.
      --
      -- Map y/Y here, globally in this nvim instance (the kitten launches a
      -- dedicated nvim just for the scrollback).  Mapping them on the paste
      -- buffer was the bug: the selection is made in the scrollback window,
      -- and a plain y there yanks to the unnamed register, which the plugin
      -- deliberately turns into "open the paste window".  That floated a
      -- window containing just the selection over the scrollback - which is
      -- why the text seemed to have to be selected a second time.
      --
      -- A plain string mapping is deliberate: feeding "+y from a Lua callback
      -- remaps by default, so the trailing y landed back in this same mapping
      -- and nothing was yanked.  The plugin's TextYankPost handler closes the
      -- window after a "+" yank (close_after_yank = true), so no manual quit.
      after_ready = function()
        vim.keymap.set({ "x" }, "y", '"+y', { nowait = true })
        vim.keymap.set({ "x" }, "Y", '"+Y', { nowait = true })

        -- The plugin disables line numbers globally before showing the
        -- scrollback.  Turn them back on for this window only, with relative
        -- numbers like the rest of nvim: the cursor line is absolute, the
        -- others count the distance from it.
        vim.wo.number = true
        vim.wo.relativenumber = true
      end,

      -- Runs once the paste window (the small float used when you yank into
      -- it or press i) is open.  Window options only.
      --
      -- The line numbers have to be set here rather than through
      -- paste_window.winopts_overrides: neovim 0.12 rejects "number",
      -- "relativenumber" and "signcolumn" in nvim_open_win() ("invalid key"),
      -- and that error aborted the window creation altogether.
      after_paste_window_ready = function(paste_window_data, kitty_data, opts)
        local win = paste_window_data.winid
        local buf = paste_window_data.bufid

        -- relative line numbers, like the rest of nvim
        for _, o in ipairs({ { "number", true }, { "relativenumber", true }, { "signcolumn", "no" } }) do
          pcall(vim.api.nvim_set_option_value, o[1], o[2], { win = win })
        end
        pcall(vim.api.nvim_set_option_value, "number", true, { buf = buf })
      end,
    },
  },
})
