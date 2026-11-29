return {
  {
    "nyatsui/luafx.nvim",
    dev = true,
    dependencies = { "nvim-tree/nvim-web-devicons" },
    config = function()
      local luafx = require("luafx")
      local map = vim.keymap.set

      luafx.setup({
        columns = { "mark", "indent", "icon", "filename" },
        toggle_columns = { "mark", "indent", "icon", "filename", "type", "size", "time" },
        column_config = {
          filename = {
            min_width = 80,
            max_width = 300,
          },
        },
      })

      -- 起動キーマップ (タブ固有 ID ごとに独立した luafx インスタンスを保持)
      map("n", "<Space>f", function()
        luafx.open({
          listed = true,
          resume = true,
          split = "no",
          winwidth = 200,
          buffer_name = "tab" .. vim.api.nvim_get_current_tabpage(),
        })
      end, { silent = true, desc = "Luafx: Full filer" })

      map("n", "<Space>t", function()
        luafx.open({
          split = "vertical",
          direction = "topleft",
          resume = true,
          columns = "mark:indent:icon:filename",
          winwidth = 35,
          buffer_name = "tab" .. vim.api.nvim_get_current_tabpage(),
        })
      end, { silent = true, desc = "Luafx: Sidebar tree" })

      -- luafx バッファ内キーマップ (defx.vim 完全再現)
      vim.api.nvim_create_autocmd("FileType", {
        group = vim.api.nvim_create_augroup("UserLuafxKeymaps", { clear = true }),
        pattern = "luafx",
        callback = function(ev)
          local buf = ev.buf
          local function bmap(mode, lhs, rhs, extra)
            local opts = vim.tbl_extend("force", { buffer = buf, silent = true, nowait = true }, extra or {})
            map(mode, lhs, rhs, opts)
          end
          local function act(name, arg)
            return function()
              luafx.action(name, arg)
            end
          end

          bmap("n", "<CR>", act("open"))
          bmap("n", "O", act("drop"))
          bmap("n", "c", act("copy"))
          bmap("n", "!", act("execute_command"))
          bmap("n", "m", act("move"))
          bmap("n", "p", act("paste"))
          bmap("n", "l", act("open_directory"))
          bmap("n", "E", act("open", "vsplit"))
          bmap("n", "P", act("open", "pedit"))
          bmap("n", "o", act("open_or_close_tree"))
          bmap("n", "K", act("new_directory"))
          bmap("n", "N", act("new_file"))
          bmap("n", "M", act("new_multiple_files"))
          bmap("n", "dd", act("remove_trash"))
          bmap("n", "r", act("rename"))
          bmap("n", "x", act("execute_system"))
          bmap("n", ">", act("toggle_ignored_files"))
          bmap("n", ".", act("repeat"))
          bmap("n", "yy", act("yank_path", ":t"))
          bmap("n", "ya", act("yank_path"))
          bmap("n", "h", act("cd", { ".." }))
          bmap("n", "~", act("cd"))
          bmap("n", "\\", function()
            luafx.action("cd", vim.fn.getcwd())
          end)
          bmap("n", "q", act("quit"))
          bmap("n", "sq", "sq", { remap = true })
          bmap("n", "<Space>", act("toggle_select", { move = 1 }))
          bmap("v", "<Space>", act("toggle_select_visual"))
          bmap("n", "*", act("toggle_select_all"))
          bmap("n", "j", function()
            return vim.fn.line(".") == vim.fn.line("$") and "gg" or "j"
          end, { expr = true })
          bmap("n", "k", function()
            return vim.fn.line(".") == 1 and "G" or "k"
          end, { expr = true })
          bmap("n", "<C-l>", act("redraw"))
          bmap("n", "<C-g>", act("print"))
          bmap("n", "<Tab>", function()
            if vim.fn.winnr("$") ~= 1 then
              vim.cmd("wincmd w")
            else
              local cur_view = luafx.current_view()
              luafx.open({
                path = cur_view and cur_view.tree.root or vim.fn.getcwd(),
                buffer_name = "tab" .. vim.api.nvim_get_current_tabpage() .. "_sub",
                split = "vertical",
                direction = "botright",
                winwidth = math.floor(vim.o.columns / 2),
                resume = false,
              })
            end
          end)
          bmap("n", "C", act("toggle_columns", "mark:indent:icon:filename:type:size:time"))
          bmap("n", "S", act("sort"))
          bmap("n", "L", act("toggle_symlink_target"))
        end,
      })
    end,
  },
}
