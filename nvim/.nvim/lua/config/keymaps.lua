-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here

-- https://www.lazyvim.org/keymaps
-- https://www.lazyvim.org/configuration/general#keymaps

-- Neovim API aliases
-----------------------------------------------------------
local function map_opts(mode, lhs, rhs, opts)
  local options = { noremap = true, silent = true }
  if opts then
    options = vim.tbl_extend("force", options, opts)
  end
  vim.keymap.set(mode, lhs, rhs, options)
end

local function map(mode, lhs, rhs, desc)
  local options = { noremap = true, silent = true, desc = desc }
  vim.keymap.set(mode, lhs, rhs, options)
end

-- MacOS
-----------------------------------------------------------
-- Map ESC to physical key
map("n", "§", "<esc>", "MacOS: ESC")
map("i", "§", "<esc>", "MacOS: ESC")
map("x", "§", "<esc>", "MacOS: ESC")

-- VIM Diff
-----------------------------------------------------------
-- ]c - next change
-- [c - previous change
map("n", "<leader>ml", ":diffget LOCAL<cr>", "Diff: Use LOCAL")
map("n", "<leader>mb", ":diffget BASE<cr>", "Diff: Use BASE")
map("n", "<leader>mr", ":diffget REMOTE<cr>", "Diff: Use REMOTE")

-- Splits
-----------------------------------------------------------
--ctrl-arrow to navigate splits
map("n", "<c-Left>", "<cmd>wincmd h<cr>", "Splits: Go to left split")
map("n", "<c-Right>", "<cmd>wincmd l<cr>", "Splits: Go to right split")
-- ...but scroll the LSP hover / signature popup first, when one is open, the
-- same as `<c-f>`/`<c-b>` (and ctrl-arrows in picker previews)
local function scroll_popup_or(delta, wincmd, key)
  return function()
    if require("noice.lsp").scroll(delta) then
      return ""
    end
    return vim.fn.mode() == "n" and ("<cmd>wincmd " .. wincmd .. "<cr>") or key
  end
end
map_opts({ "n", "i", "s" }, "<c-Down>", scroll_popup_or(4, "j", "<c-Down>"), {
  expr = true,
  desc = "Scroll popup down / Go to split below",
})
map_opts({ "n", "i", "s" }, "<c-Up>", scroll_popup_or(-4, "k", "<c-Up>"), {
  expr = true,
  desc = "Scroll popup up / Go to split above",
})
-- Open current buffer in a vertical split
map("n", "<leader>|", ":vsp<cr>", "Splits: Split vertically")

-- Search
-----------------------------------------------------------
-- Clear highlighting on escape in normal mode
map("n", "<esc>", ":noh<return><esc>")
map("n", "§", ":noh<return><esc>")

-- Editing
-----------------------------------------------------------
-- Move lines
map("n", "<a-j>", ":m .+1<cr>")
map("n", "<a-k>", ":m .-2<cr>")
map("i", "<a-j>", "<esc>:m .+1<cr>gi")
map("i", "<a-k>", "<esc>:m .-2<cr>gi")
map("x", "<a-j>", ":m '>+1<cr>gv")
map("x", "<a-k>", ":m '<-2<cr>gv")
-- Duplicate lines
map("n", "<c-d>", "yyp")
map("i", "<c-d>", "<esc>yypi")
map("x", "<c-d>", "yP")
-- Indent without leaving mode
map("x", ">", ">gv")
map("x", "<", "<gv")
-- Comment with cmd+/
map_opts("n", "<c-_>", "gcc", { remap = true, desc = "Comment" })
map_opts("i", "<c-_>", "<esc>gcci", { remap = true, desc = "Comment" })
map_opts("x", "<c-_>", "gc", { remap = true, desc = "Comment" })

-- Open link under cursor
------------------------------------------------------------
if vim.fn.has("mac") == 1 then
  map("n", "<leader>o", '<cmd>call jobstart(["open", expand("<cfile>")], {"detach": v:true})<cr>', "Open link")
elseif vim.fn.has("unix") == 1 then
  map("n", "<leader>o", '<cmd>call jobstart(["xdg-open", expand("<cfile>")], {"detach": v:true})<cr>', "Open link")
end

-- Others
-----------------------------------------------------------
-- Save
map("n", "<c-s>", ":w<cr>")
map("i", "<c-s>", "<esc>:w<cr>i")
map("x", "<c-s>", ":w<cr>")

-- Quit
-- map('n', 'Q', ':qall!<cr>')
map("n", "Q", ":confirm qall<cr>", "Quit all")
map("n", "q", ":confirm q<cr>", "Quit buffer")

-- Reload
map("n", "<leader>rb", function()
  -- Reload all unmodified buffers
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if
      vim.api.nvim_buf_is_loaded(buf)
      and vim.api.nvim_get_option_value("buftype", { buf = buf }) == ""
      and not vim.api.nvim_get_option_value("modified", { buf = buf })
    then
      vim.api.nvim_buf_call(buf, function()
        vim.cmd("edit")
      end)
    end
  end
  vim.notify("Reloaded all", vim.log.levels.INFO)
end, "Refresh reload all buffers")

-- Test running (Rust / Go)
-----------------------------------------------------------
local code = require("util.code")

map("n", "<leader>t", code.run_test_at_cursor, "Test: Run test under cursor")
map("n", "<leader>T", code.run_tests_in_file, "Test: Run all tests in file")

-- Git: review changes vs a base commit
-----------------------------------------------------------
local review_base = "HEAD~1"
local review_on = false

require("which-key").add({ { "<leader>gv", group = "vs " .. review_base } })
map("n", "<leader>gvs", function()
  Snacks.picker.git_diff({ base = review_base, group = true })
end, "Git: Files changed vs " .. review_base)
map("n", "<leader>gvd", function()
  Snacks.picker.git_diff({ base = review_base })
end, "Git: Hunks changed vs " .. review_base)
map("n", "<leader>gvh", function()
  local gs = require("gitsigns")
  review_on = not review_on
  if review_on then
    gs.change_base(review_base, true)
  else
    gs.reset_base(true)
  end
  vim.notify("Gitsigns base: " .. (review_on and review_base or "index"), vim.log.levels.INFO)
end, "Git: Toggle gitsigns base " .. review_base)

-- Block LazyVim AI and GitHub integration keymaps
-----------------------------------------------------------
-- GitHub (snacks_picker auto-loaded by LazyVim when snacks.nvim is detected)
for _, key in ipairs({ "<leader>gi", "<leader>gI", "<leader>gp", "<leader>gP" }) do
  pcall(vim.keymap.del, "n", key)
end
-- AI group (defensive: copilot, avante, claudecode, etc.)
for _, mode in ipairs({ "n", "v", "x" }) do
  pcall(vim.keymap.del, mode, "<leader>a")
end

vim.keymap.set("n", "<leader>rr", function()
  vim.cmd("checktime")
  vim.diagnostic.reset()
  -- Stop all clients via their method (works with the vim.lsp.enable() native system).
  -- LspRestart/LspStart are lspconfig commands that don't integrate with vim.lsp.enable().
  for _, client in ipairs(vim.lsp.get_clients()) do
    client.stop()
  end
  -- Re-trigger FileType autocmds so vim.lsp.enable() re-attaches servers on each buffer.
  vim.defer_fn(function()
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_is_loaded(buf) then
        local ft = vim.api.nvim_get_option_value("filetype", { buf = buf })
        if ft ~= "" then
          vim.api.nvim_exec_autocmds("FileType", { buffer = buf })
        end
      end
    end
    vim.notify("LSP restarted", vim.log.levels.INFO)
  end, 500)
end, { desc = "Full LSP & Buffer Reload" })
