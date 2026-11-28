return {
  {
    "Shougo/ddu.vim",
    dependencies = {
      "vim-denops/denops.vim",
      "Shougo/ddu-commands.vim",
      -- UI
      "Shougo/ddu-ui-ff",
      { "Shougo/ddu-ui-filer", enabled = not (vim.g.use_defx or false) },
      -- Kind
      "Shougo/ddu-kind-file",
      "Shougo/ddu-kind-word",
      -- Source
      "shun/ddu-source-buffer",
      "Shougo/ddu-source-file",
      "Shougo/ddu-source-file_rec",
      "Shougo/ddu-source-file_old",
      "Shougo/ddu-source-file_point",
      "Shougo/ddu-source-line",
      "Shougo/ddu-source-register",
      "Shougo/ddu-source-action",
      "matsui54/ddu-source-file_external",
      "matsui54/ddu-source-command_history",
      "shun/ddu-source-rg",
      "mikanIchinose/ddu-source-markdown",
      "kuuote/ddu-source-mr",
      "lambdalisue/mr.vim", -- ddu-source-mrの依存関係
      -- Filter
      "Shougo/ddu-filter-matcher_substring",
      "Shougo/ddu-filter-matcher_relative",
      "Shougo/ddu-filter-matcher_hidden",
      "Shougo/ddu-filter-sorter_alpha",
      "Shougo/ddu-filter-converter_display_word",
      -- Column
      "Shougo/ddu-column-filename",
      "ryota2357/ddu-column-icon_filename",
    },

    config = function()
      local map = vim.keymap.set
      local cmd = vim.api.nvim_create_user_command
      local group = vim.api.nvim_create_augroup
      local autocmd = vim.api.nvim_create_autocmd
      local fn = vim.fn

      --======================================================================
      -- 選択行ハイライト (NormalFloat #232526 上で一目で分かるコントラスト)
      --======================================================================
      local function set_ddu_highlights()
        vim.api.nvim_set_hl(0, "DduCursorLine", {
          bg = "#2C4F6E",
          ctermbg = 24,
          bold = true,
        })
        vim.api.nvim_set_hl(0, "DduCursorSign", {
          fg = "#FD971F",
          bg = "#2C4F6E",
          ctermfg = 208,
          ctermbg = 24,
          bold = true,
        })
      end
      set_ddu_highlights()
      autocmd("ColorScheme", {
        group = group("DduHighlights", { clear = true }),
        callback = set_ddu_highlights,
      })

      -- 選択中の候補行の左端に "▸ " を表示する extmark
      local cursor_sign_ns = vim.api.nvim_create_namespace("ddu_ff_cursor_sign")
      local function update_ff_cursor_sign(ff_win, ff_buf)
        if not (ff_win and vim.api.nvim_win_is_valid(ff_win) and ff_buf and vim.api.nvim_buf_is_valid(ff_buf)) then
          return
        end
        vim.api.nvim_buf_clear_namespace(ff_buf, cursor_sign_ns, 0, -1)
        local line_count = vim.api.nvim_buf_line_count(ff_buf)
        if line_count == 0 then
          return
        end
        local row = vim.api.nvim_win_get_cursor(ff_win)[1]
        if row >= 1 and row <= line_count then
          local text = vim.api.nvim_buf_get_lines(ff_buf, row - 1, row, false)[1] or ""
          if text ~= "" then
            vim.api.nvim_buf_set_extmark(ff_buf, cursor_sign_ns, row - 1, 0, {
              sign_text = "▸",
              sign_hl_group = "DduCursorSign",
              line_hl_group = "DduCursorLine",
              priority = 200,
            })
          end
        end
      end

      --======================================================================
      -- ddu グローバル設定
      --======================================================================
      fn["ddu#custom#patch_global"]({
        ui = "ff", -- デフォルトUI
        sourceOptions = {
          _ = {
            ignoreCase = true,
            matchers = { "matcher_substring" },
          },
          file_rec = {
            matchers = { "matcher_hidden", "matcher_substring" },
          },
        },
        kindOptions = {
          file = {
            defaultAction = "open",
          },
        },
        filterParams = {
          matcher_substring = {
            highlightMatched = "Search",
          },
        },
        uiParams = {
          ff = {
            split = "floating",
            floatingBorder = "rounded",
            autoResize = false,
            overwriteStatusline = false,
            highlights = {
              floating = "NormalFloat",
              floatingBorder = "FloatBorder",
              floatingCursorLine = "DduCursorLine",
            },
            winWidth = "min([100, &columns - 6])",
            winHeight = "min([20, &lines - 8])",
            winRow = "max([1, (&lines - min([20, &lines - 8]) - 5) / 2])",
            winCol = "(&columns - min([100, &columns - 6])) / 2",
            previewSplit = "vertical",
            previewWidth = 60,
          },
        },
        sourceParams = {
          file_rec = {
            ignoredDirectories = {
              ".git",
              ".venv",
              "venv",
              "node_modules",
              "__pycache__",
              ".mypy_cache",
              ".pytest_cache",
              ".ruff_cache",
              ".dependencies",
              "dist",
              "build",
              "target",
              ".next",
              ".nuxt",
              ".cache",
            },
          },
          file_external = {
            updateItems = 50000,
          },
          rg = {
            args = { "--ignore-case", "--column", "--no-heading", "--color", "never" },
          },
        },
      })

      --======================================================================
      -- 高速ファイル検索ソースの選択 (fd > rg > git ls-files > file_rec)
      --======================================================================
      local function get_file_source()
        if fn.executable("fd") == 1 then
          return {
            name = "file_external",
            params = {
              cmd = { "fd", ".", "-t", "f", "--color", "never", "--exclude", ".git" },
            },
          }
        elseif fn.executable("rg") == 1 then
          return {
            name = "file_external",
            params = {
              cmd = { "rg", "--files", "--glob", "!.git", "--color", "never", "--no-messages" },
            },
          }
        elseif vim.fs.find(".git", { upward = true, path = fn.getcwd() })[1] then
          return {
            name = "file_external",
            params = {
              cmd = { "git", "ls-files", "--cached", "--others", "--exclude-standard" },
            },
          }
        end
        return { name = "file_rec" }
      end

      --======================================================================
      -- 結果 floating window の直下に表示する専用フィルター入力ウィンドウ
      -- ・実カーソルが Search 欄の中に置かれるため左上にカーソル点滅が出ない
      -- ・ext_cmdline を使わないため閉じる/開く時の全画面クリア(\x1b[2J)が起きない
      -- ・デバウンス + 収集完了後オープンにより点滅を抑止
      --======================================================================
      local filter_state = {
        win = nil,
        buf = nil,
        ff_win = nil,
        ff_buf = nil,
        prev_win = nil,
        ui_name = nil,
        last_input = "",
        closing = false,
        timer = nil,
      }

      local function stop_debounce()
        if filter_state.timer then
          pcall(function()
            filter_state.timer:stop()
            filter_state.timer:close()
          end)
          filter_state.timer = nil
        end
      end

      local function close_filter()
        if filter_state.closing then
          return
        end
        filter_state.closing = true
        stop_debounce()
        local win = filter_state.win
        filter_state.win = nil
        filter_state.buf = nil
        if win and vim.api.nvim_win_is_valid(win) then
          pcall(vim.api.nvim_win_close, win, true)
        end
        filter_state.closing = false
      end

      local function move_ff_cursor(delta)
        local ff_win = filter_state.ff_win
        local ff_buf = filter_state.ff_buf
        if not (ff_win and vim.api.nvim_win_is_valid(ff_win) and ff_buf and vim.api.nvim_buf_is_valid(ff_buf)) then
          return
        end
        local count = vim.api.nvim_buf_line_count(ff_buf)
        if count == 0 then
          return
        end
        local row = vim.api.nvim_win_get_cursor(ff_win)[1] + delta
        if row > count then
          row = 1
        elseif row < 1 then
          row = count
        end
        vim.api.nvim_win_set_cursor(ff_win, { row, 0 })
        update_ff_cursor_sign(ff_win, ff_buf)
        vim.api.nvim_win_call(ff_win, function()
          pcall(fn["ddu#ui#ff#_update_cursor"])
        end)
      end

      local function find_target_win(ff_win)
        if filter_state.prev_win and vim.api.nvim_win_is_valid(filter_state.prev_win)
          and filter_state.prev_win ~= ff_win
          and vim.api.nvim_win_get_config(filter_state.prev_win).relative == "" then
          return filter_state.prev_win
        end
        for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          if w ~= ff_win and vim.api.nvim_win_get_config(w).relative == "" then
            return w
          end
        end
        return nil
      end

      local function close_ff_smooth(ff_win, ff_buf)
        local ui_name = (ff_buf and vim.api.nvim_buf_is_valid(ff_buf) and vim.b[ff_buf].ddu_ui_name) or "default"
        local target_win = find_target_win(ff_win)
        if vim.api.nvim_win_get_config(ff_win).relative ~= "" then
          pcall(vim.api.nvim_win_close, ff_win, true)
          if target_win and vim.api.nvim_win_is_valid(target_win) then
            vim.api.nvim_set_current_win(target_win)
          end
          pcall(fn["ddu#event"], ui_name, "close")
          return true
        end
        return false
      end

      local function do_ff_action(action, params)
        local ff_win = filter_state.ff_win
        local ff_buf = filter_state.ff_buf
        vim.cmd("stopinsert")
        vim.schedule(function()
          if ff_win and vim.api.nvim_win_is_valid(ff_win) then
            if action == "quit" and not params then
              close_filter()
              if close_ff_smooth(ff_win, ff_buf) then
                return
              end
            end
            -- 選択したファイルをそのまま開く場合は、float を閉じる前に編集ウィンドウへ
            -- 先にファイルを読み込むことで、前のバッファが一瞬映るちらつきを防ぐ
            if action == "itemAction" and not params and ff_buf and vim.api.nvim_buf_is_valid(ff_buf) then
              local selected = vim.b[ff_buf].ddu_ui_selected_items
              local items = vim.b[ff_buf].ddu_ui_items
              local row = vim.api.nvim_win_get_cursor(ff_win)[1]
              local item = (type(items) == "table" and items[row]) or vim.b[ff_buf].ddu_ui_item
              if (not selected or #selected == 0)
                and type(item) == "table"
                and type(item.action) == "table"
                and type(item.action.path) == "string"
                and item.action.path ~= ""
                and not item.action.isDirectory then
                local path = item.action.path
                local line_nr = item.action.lineNr
                local ui_name = vim.b[ff_buf].ddu_ui_name or "default"
                local target_win = find_target_win(ff_win)
                if target_win and vim.api.nvim_win_is_valid(target_win) then
                  vim.api.nvim_win_call(target_win, function()
                    vim.cmd("edit " .. fn.fnameescape(path))
                    if line_nr and line_nr > 0 then
                      pcall(vim.api.nvim_win_set_cursor, 0, { line_nr, 0 })
                      vim.cmd("normal! zz")
                    end
                  end)
                  close_filter()
                  pcall(vim.api.nvim_win_close, ff_win, true)
                  vim.api.nvim_set_current_win(target_win)
                  pcall(fn["ddu#event"], ui_name, "close")
                  return
                end
              end
            end

            close_filter()
            vim.api.nvim_set_current_win(ff_win)
            if params then
              fn["ddu#ui#do_action"](action, params)
            else
              fn["ddu#ui#do_action"](action)
            end
          else
            close_filter()
          end
        end)
      end

      local function open_filter(ff_win, ff_buf)
        if not (ff_win and vim.api.nvim_win_is_valid(ff_win) and ff_buf and vim.api.nvim_buf_is_valid(ff_buf)) then
          return
        end
        if filter_state.win and vim.api.nvim_win_is_valid(filter_state.win) and filter_state.ff_win == ff_win then
          vim.api.nvim_set_current_win(filter_state.win)
          vim.cmd("startinsert!")
          return
        end
        close_filter()

        local ui_name = vim.b[ff_buf].ddu_ui_name or "default"
        local cfg = vim.api.nvim_win_get_config(ff_win)
        local has_border = cfg.border ~= nil and cfg.border ~= "none"
        local win_opts
        if cfg.relative and cfg.relative ~= "" then
          local row = type(cfg.row) == "table" and cfg.row[false] or cfg.row
          local col = type(cfg.col) == "table" and cfg.col[false] or cfg.col
          local width = cfg.width or vim.api.nvim_win_get_width(ff_win)
          local height = cfg.height or vim.api.nvim_win_get_height(ff_win)
          local filter_row = math.min(row + height + (has_border and 2 or 0), math.max(0, vim.o.lines - 4))
          win_opts = {
            relative = "editor",
            row = filter_row,
            col = col,
            width = width,
            height = 1,
            border = "rounded",
            title = " Search ",
            title_pos = "left",
            style = "minimal",
            zindex = (cfg.zindex or 50) + 1,
          }
        else
          win_opts = {
            relative = "win",
            win = ff_win,
            row = vim.api.nvim_win_get_height(ff_win),
            col = 0,
            width = vim.api.nvim_win_get_width(ff_win),
            height = 1,
            border = "rounded",
            title = " Search ",
            title_pos = "left",
            style = "minimal",
          }
        end

        vim.wo[ff_win].cursorline = true
        vim.wo[ff_win].signcolumn = "yes:1"
        update_ff_cursor_sign(ff_win, ff_buf)

        local buf = vim.api.nvim_create_buf(false, true)
        vim.bo[buf].buftype = "nofile"
        vim.bo[buf].bufhidden = "wipe"
        vim.bo[buf].swapfile = false
        vim.bo[buf].filetype = "ddu-ff-filter"
        vim.b[buf].cmp_enabled = false
        vim.b[buf].copilot_enabled = false
        vim.b[buf].autopairs_enabled = false
        pcall(function()
          require("cmp").setup.buffer({ enabled = false })
        end)

        local initial = vim.b[ff_buf].ddu_filter_input or ""
        if initial ~= "" then
          vim.api.nvim_buf_set_lines(buf, 0, -1, false, { initial })
        end

        local win = vim.api.nvim_open_win(buf, true, win_opts)
        vim.wo[win].winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder,FloatTitle:FloatTitle"
        vim.wo[win].cursorline = false
        vim.wo[win].cursorcolumn = false
        vim.wo[win].wrap = false
        vim.wo[win].signcolumn = "yes:1"
        vim.wo[win].statuscolumn = "%#FloatTitle#> %*"

        filter_state.win = win
        filter_state.buf = buf
        filter_state.ff_win = ff_win
        filter_state.ff_buf = ff_buf
        filter_state.ui_name = ui_name
        filter_state.last_input = initial

        local filter_group = group("DduCustomFilter_" .. buf, { clear = true })
        autocmd({ "TextChangedI", "TextChanged" }, {
          group = filter_group,
          buffer = buf,
          callback = function()
            if not vim.api.nvim_buf_is_valid(buf) then
              return
            end
            local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
            local input = lines[1] or ""
            if #lines > 1 then
              input = table.concat(lines, " ")
              vim.api.nvim_buf_set_lines(buf, 0, -1, false, { input })
            end
            if vim.api.nvim_buf_is_valid(ff_buf) then
              vim.b[ff_buf].ddu_filter_input = input
            end
            if input ~= filter_state.last_input then
              filter_state.last_input = input
              stop_debounce()
              local timer = vim.uv.new_timer()
              filter_state.timer = timer
              timer:start(30, 0, vim.schedule_wrap(function()
                stop_debounce()
                if filter_state.win and vim.api.nvim_win_is_valid(filter_state.win) then
                  fn["ddu#redraw"](ui_name, { input = input })
                end
              end))
            end
          end,
        })

        autocmd("WinClosed", {
          group = filter_group,
          pattern = tostring(ff_win),
          once = true,
          callback = function()
            close_filter()
          end,
        })

        local fopts = { buffer = buf, silent = true, nowait = true, noremap = true }
        map({ "i", "n" }, "<CR>", function()
          do_ff_action("itemAction")
        end, fopts)
        map({ "i", "n" }, "<C-g>", function()
          move_ff_cursor(1)
        end, fopts)
        map({ "i", "n" }, "<C-t>", function()
          move_ff_cursor(-1)
        end, fopts)
        map({ "i", "n" }, "<C-n>", function()
          move_ff_cursor(1)
        end, fopts)
        map({ "i", "n" }, "<C-p>", function()
          move_ff_cursor(-1)
        end, fopts)
        map({ "i", "n" }, "<Down>", function()
          move_ff_cursor(1)
        end, fopts)
        map({ "i", "n" }, "<Up>", function()
          move_ff_cursor(-1)
        end, fopts)
        map({ "i", "n" }, "<C-c>", function()
          do_ff_action("quit")
        end, fopts)
        map({ "i", "n" }, "<Esc>", function()
          do_ff_action("quit")
        end, fopts)
        map("n", "q", function()
          do_ff_action("quit")
        end, fopts)
        map("n", "j", function()
          move_ff_cursor(1)
        end, fopts)
        map("n", "k", function()
          move_ff_cursor(-1)
        end, fopts)
        map({ "i", "n" }, "<Tab>", function()
          vim.cmd("stopinsert")
          if ff_win and vim.api.nvim_win_is_valid(ff_win) then
            vim.api.nvim_set_current_win(ff_win)
          end
        end, fopts)

        vim.cmd("startinsert!")
      end

      --======================================================================
      -- カスタムコマンド
      --======================================================================
      cmd("DduRgLive", function()
        fn["ddu#start"]({
          volatile = true,
          sources = { { name = "rg", options = { matchers = {} } } },
          uiParams = { ff = { ignoreEmpty = false } },
        })
      end, {})

      --======================================================================
      -- ddu 起動キーマップ
      --======================================================================
      local function launch_filer(options)
        options = options or {}
        local launch_options = {
          ui = "filer",
          name = "filer-" .. fn.win_getid(),
          resume = true,
          sync = options.sync or false,
          sources = {
            {
              name = "file",
              params = {
                path = vim.t.ddu_ui_filer_path or fn.getcwd(),
              },
              options = {
                columns = { "icon_filename" },
              },
            },
          },
          uiParams = {
            filer = {
              autoResize = options.autoResize or false,
              split = options.split or "no",
            },
          },
          actionOptions = {
            narrow = {
              quit = false,
            },
            rename = {
              quit = false,
            },
          },
        }
        fn["ddu#start"](launch_options)
      end
      if not (vim.g.use_defx or false) then
        map("n", "<leader>f", function() launch_filer() end, { silent = true, noremap = true, desc = "Launch filer" })
        map("n", "<leader>v", function()
          launch_filer({ sync = true, autoResize = true, split = "vertical" })
        end, { silent = true, noremap = true, desc = "Launch vertical filer" })
      end

      local next_filter_input = {}

      local function start_ddu_fresh(opts)
        local cur = vim.api.nvim_get_current_win()
        if vim.api.nvim_win_get_config(cur).relative == "" then
          filter_state.prev_win = cur
        end
        local name = opts.name or "default"
        next_filter_input[name] = opts.input or ""
        fn["ddu#start"](opts)
      end

      map("n", "sp", function()
        start_ddu_fresh({
          sources = { { name = "buffer" }, get_file_source() },
        })
      end, { silent = true, desc = "DDU: Buffer & Files" })
      map("n", "sm", function()
        start_ddu_fresh({
          sources = { { name = "mr" } },
        })
      end, { silent = true, desc = "DDU: Most Recently Used" })
      map("n", "sg", function()
        local input = fn.input("Grep pattern: ")
        if input ~= "" then
          start_ddu_fresh({ name = "search-rg", sources = { { name = "rg", params = { input = input } } } })
        end
      end, { desc = "DDU: Live Grep" })
      map("n", "s/", function()
        start_ddu_fresh({ name = "search", resume = false, sources = { { name = "line" } } })
      end, { desc = "DDU: Search current buffer" })
      map("n", "s*", function()
        local word = fn.expand("<cword>")
        start_ddu_fresh({ name = "search", resume = false, input = word, sources = { { name = "line" } } })
      end, { desc = "DDU: Search word under cursor" })
      map("n", "sn", "<Cmd>Ddu -name=search -resume<CR>", { desc = "DDU: Resume search" })

      --======================================================================
      -- dduウィンドウ内でのキーマップ
      --======================================================================
      local ddu_keymaps_group = group("DduKeymaps", { clear = true })

      -- ddu-ff の更新ごとに選択行サイン (▸) を追従させ、起動時は Search 欄を自動で開く
      autocmd("User", {
        group = ddu_keymaps_group,
        pattern = "Ddu:uiRedraw",
        callback = function()
          vim.schedule(function()
            if filter_state.ff_win and vim.api.nvim_win_is_valid(filter_state.ff_win)
              and filter_state.ff_buf and vim.api.nvim_buf_is_valid(filter_state.ff_buf) then
              update_ff_cursor_sign(filter_state.ff_win, filter_state.ff_buf)
            else
              local win = vim.api.nvim_get_current_win()
              local buf = vim.api.nvim_win_get_buf(win)
              if vim.bo[buf].filetype == "ddu-ff" then
                update_ff_cursor_sign(win, buf)
              end
            end
          end)
        end,
      })

      autocmd("User", {
        group = ddu_keymaps_group,
        pattern = { "Ddu:uiDone", "Ddu:uiReady" },
        callback = function(ev)
          vim.schedule(function()
            local win = vim.api.nvim_get_current_win()
            local buf = vim.api.nvim_win_get_buf(win)
            if vim.bo[buf].filetype ~= "ddu-ff" then
              return
            end
            update_ff_cursor_sign(win, buf)
            if vim.b[buf].ddu_filter_opened_win == win then
              return
            end
            -- 初回は Ddu:uiDone (収集完了後) に開いてストリーミング中の点滅を防ぐ
            -- 既に収集済み or 再オープン時は少し待ってから開く
            if ev.match == "Ddu:uiReady" then
              vim.defer_fn(function()
                if vim.api.nvim_win_is_valid(win) and vim.api.nvim_get_current_win() == win
                  and vim.b[buf].ddu_filter_opened_win ~= win then
                  vim.b[buf].ddu_filter_opened_win = win
                  open_filter(win, buf)
                end
              end, 120)
              return
            end
            vim.b[buf].ddu_filter_opened_win = win
            open_filter(win, buf)
          end)
        end,
      })

      -- ddu-ff (Floating Filter) UI用
      autocmd("FileType", {
        group = ddu_keymaps_group,
        pattern = "ddu-ff",
        callback = function(ev)
          local buf = ev.buf
          local win = vim.api.nvim_get_current_win()
          local ui_name = vim.b[buf].ddu_ui_name or "default"
          vim.wo[win].cursorline = true
          vim.wo[win].signcolumn = "yes:1"
          vim.wo[win].winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder,CursorLine:DduCursorLine"
          if next_filter_input[ui_name] ~= nil then
            vim.b[buf].ddu_filter_input = next_filter_input[ui_name]
            next_filter_input[ui_name] = nil
          elseif vim.b[buf].ddu_filter_input == nil then
            vim.b[buf].ddu_filter_input = ""
          end
          vim.b[buf].ddu_filter_opened_win = nil
          update_ff_cursor_sign(win, buf)

          autocmd("CursorMoved", {
            group = group("DduFfSign_" .. buf, { clear = true }),
            buffer = buf,
            callback = function()
              update_ff_cursor_sign(vim.api.nvim_get_current_win(), buf)
            end,
          })

          map("n", "<CR>", function()
            filter_state.ff_win = vim.api.nvim_get_current_win()
            filter_state.ff_buf = buf
            do_ff_action("itemAction")
          end, { silent = true, buffer = buf, noremap = true })
          map("n", "<Space>", "<Cmd>call ddu#ui#do_action('toggleSelectItem')<CR>", { silent = true, buffer = buf, nowait = true, noremap = true })
          map("n", "i", function()
            open_filter(vim.api.nvim_get_current_win(), buf)
          end, { silent = true, buffer = buf, noremap = true })
          map("n", "q", function()
            close_filter()
            local ff_win = vim.api.nvim_get_current_win()
            if not close_ff_smooth(ff_win, buf) then
              fn["ddu#ui#do_action"]("quit")
            end
          end, { silent = true, buffer = buf, noremap = true })
        end,
      })

      -- ddu-filer 使用時のみ、ddu-filer バッファ限定で自動更新チェック
      if not (vim.g.use_defx or false) then
        autocmd({ "TabEnter", "WinEnter", "CursorHold", "FocusGained" }, {
          group = ddu_keymaps_group,
          pattern = "*",
          callback = function()
            if vim.bo.filetype == "ddu-filer" then
              fn["ddu#ui#do_action"]("checkItems")
            end
          end,
        })
      end

      -- ddu-filer (ファイラ) UI用
      autocmd("FileType", {
        group = ddu_keymaps_group,
        pattern = "ddu-filer",
        callback = function()
          local nmap_buf = function(lhs, rhs, desc) map("n", lhs, rhs, { silent = true, buffer = true, noremap = true, desc = desc }) end
          local item_action = function(name, params) fn["ddu#ui#do_action"]("itemAction", vim.tbl_extend("force", { name = name }, params or {})) end
          local multi_actions = function(actions) fn["ddu#ui#multi_actions"](actions) end

          map("n", "<CR>", function() local item = fn["ddu#ui#get_item"]() if item and item.isTree then item_action("narrow") else item_action("open") end end, { silent = true, buffer = true, noremap = true, expr = false, desc = "Open or narrow" })
          map("n", "l", function() local item = fn["ddu#ui#get_item"]() if item and item.isTree then item_action("narrow") end end, { silent = true, buffer = true, noremap = true, expr = false, desc = "Open or narrow" })
          nmap_buf(
            "h",
            "<Cmd>call ddu#ui#do_action('itemAction', #{ name: 'narrow', params: #{ path: '..' } })<CR>",
            "Parent directory"
          )
          nmap_buf("c", function() multi_actions({ { "itemAction", { name = "copy" } }, { "clearSelectAllItems" } }) end, "Copy")
          nmap_buf("m", function() item_action("move") end, "Move")
          nmap_buf("p", function() item_action("paste") end, "Paste")
          nmap_buf("dd", function() item_action("delete", { trash = true }) end, "Trash")
          nmap_buf("r", function() item_action("rename") end, "Rename")
          nmap_buf("K", function() item_action("newDirectory") end, "New directory")
          nmap_buf("N", function() item_action("newFile") end, "New file")
          nmap_buf("x", function() item_action("executeSystem") end, "Execute system command")
          nmap_buf("q", function() fn["ddu#ui#do_action"]("quit") end, "Quit")
          map("n", "<Space>", function() fn["ddu#ui#do_action"]("toggleSelectItem") end, { silent = true, buffer = true, nowait = true, noremap = true, desc = "Toggle select" })
          nmap_buf("*", function() fn["ddu#ui#do_action"]("toggleSelectAllItems") end, "Toggle select all")
          nmap_buf("u", function() item_action("undo") end, "Undo file operation")
          nmap_buf("o", function() item_action("expand_tree", { mode = "toggle" }) end, "Toggle expand")
          nmap_buf("L", function() item_action("link") end, "Create link")
          nmap_buf("~", function() item_action("narrow", { path = fn.expand("~") }) end, "Go to home directory")
          nmap_buf("=", function() item_action("narrow", { path = fn.getcwd() }) end, "Go to current directory")
          nmap_buf("H", function() fn["ddu#start"]({ sources = { { name = "path_history" } } }) end, "Show path history")
          nmap_buf("I", function() item_action("narrow", { path = fn.input("cwd: ", vim.b.ddu_ui_filer_path, "dir") }) end, "Input path to narrow")
        end,
      })
    end,
  },
}
