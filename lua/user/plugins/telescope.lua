return {
  {
    "nvim-telescope/telescope.nvim",
    branch = "master", -- Neovim 0.11 / 0.12 対応
    dependencies = {
      "nvim-lua/plenary.nvim",
      "nvim-tree/nvim-web-devicons",
    },
    config = function()
      local telescope = require("telescope")
      local actions = require("telescope.actions")
      local builtin = require("telescope.builtin")
      local map = vim.keymap.set
      local fn = vim.fn

      --======================================================================
      -- ハイライト (molokai の NormalFloat #232526 に馴染む高コントラスト)
      --======================================================================
      local function set_telescope_highlights()
        local hl = vim.api.nvim_set_hl
        hl(0, "TelescopeNormal", { link = "NormalFloat" })
        hl(0, "TelescopeBorder", { link = "FloatBorder" })
        hl(0, "TelescopeTitle", { link = "FloatTitle" })
        hl(0, "TelescopePromptNormal", { link = "NormalFloat" })
        hl(0, "TelescopePromptBorder", { link = "FloatBorder" })
        hl(0, "TelescopePromptTitle", { link = "FloatTitle" })
        hl(0, "TelescopePromptPrefix", { fg = "#FD971F", bg = "#232526", ctermfg = 208, ctermbg = 235, bold = true })
        hl(0, "TelescopeResultsNormal", { link = "NormalFloat" })
        hl(0, "TelescopeResultsBorder", { link = "FloatBorder" })
        hl(0, "TelescopeResultsTitle", { link = "FloatTitle" })
        hl(0, "TelescopePreviewNormal", { link = "NormalFloat" })
        hl(0, "TelescopePreviewBorder", { link = "FloatBorder" })
        hl(0, "TelescopePreviewTitle", { link = "FloatTitle" })
        hl(0, "TelescopeSelection", { bg = "#2C4F6E", ctermbg = 24, bold = true })
        hl(0, "TelescopeSelectionCaret", { fg = "#FD971F", bg = "#2C4F6E", ctermfg = 208, ctermbg = 24, bold = true })
        hl(0, "TelescopeMatching", { link = "Search" })
        hl(0, "TelescopeBufferBadge", { fg = "#66D9EF", ctermfg = 81, bold = true })
        hl(0, "TelescopeBufferModifiedBadge", { fg = "#FD971F", ctermfg = 208, bold = true })
      end
      set_telescope_highlights()
      vim.api.nvim_create_autocmd("ColorScheme", {
        group = vim.api.nvim_create_augroup("UserTelescopeHighlights", { clear = true }),
        callback = set_telescope_highlights,
      })

      --======================================================================
      -- ファイル一覧・Grep コマンド (rg/fd が無くても git / find で高速動作)
      --======================================================================
      local function is_git_repo()
        return vim.fs.find(".git", { upward = true, path = fn.getcwd() })[1] ~= nil
      end

      local function detect_local_venvs(cwd)
        local found = {}
        local handle = vim.uv.fs_scandir(cwd)
        if not handle then
          return found
        end
        while true do
          local name, ftype = vim.uv.fs_scandir_next(handle)
          if not name then
            break
          end
          if name ~= ".git" and name ~= ".venv" and name ~= "venv" and name ~= "node_modules" then
            local abs = cwd .. "/" .. name
            if not ftype or ftype == "link" then
              local st = vim.uv.fs_stat(abs)
              ftype = st and st.type or nil
            end
            if ftype == "directory" then
              if vim.uv.fs_stat(abs .. "/pyvenv.cfg") or vim.uv.fs_stat(abs .. "/conda-meta") then
                found[#found + 1] = name
              end
            end
          end
        end
        return found
      end

      local function get_find_command(cwd)
        local dir = cwd or fn.getcwd()
        local heavy_dirs = {
          ".git", ".venv", "venv", ".conda", "virtualenv",
          "node_modules", "__pycache__", "site-packages", "dist-packages",
          ".mypy_cache", ".pytest_cache", ".ruff_cache", ".dependencies",
        }
        for _, v in ipairs(detect_local_venvs(dir)) do
          heavy_dirs[#heavy_dirs + 1] = v
        end

        if fn.executable("fd") == 1 then
          local cmd = { "fd", "--type", "f", "--color", "never" }
          for _, d in ipairs(heavy_dirs) do
            cmd[#cmd + 1] = "--exclude"
            cmd[#cmd + 1] = d
          end
          return cmd
        elseif fn.executable("rg") == 1 then
          local cmd = { "rg", "--files", "--color", "never", "--no-messages" }
          for _, d in ipairs(heavy_dirs) do
            cmd[#cmd + 1] = "--glob"
            cmd[#cmd + 1] = "!" .. d
            cmd[#cmd + 1] = "--glob"
            cmd[#cmd + 1] = "!" .. d .. "/**"
          end
          return cmd
        elseif is_git_repo() then
          local cmd = { "git", "ls-files", "--cached", "--others", "--exclude-standard", "--", "." }
          for _, d in ipairs(heavy_dirs) do
            cmd[#cmd + 1] = ":(exclude)" .. d
          end
          return cmd
        end
        -- 非 Git ディレクトリ (ホーム等) でも重いディレクトリを除外して高速検索
        local cmd = { "find", ".", "-maxdepth", "5", "(" }
        local extra = { "Library", "Applications", ".Trash", ".cache", ".local", ".npm", ".cargo" }
        local all_prune = vim.list_extend(vim.deepcopy(heavy_dirs), extra)
        for i, d in ipairs(all_prune) do
          if i > 1 then
            cmd[#cmd + 1] = "-o"
          end
          cmd[#cmd + 1] = "-name"
          cmd[#cmd + 1] = d
        end
        vim.list_extend(cmd, { ")", "-prune", "-o", "-type", "f", "-print" })
        return cmd
      end

      local function new_cancelable_job_finder(command_generator, entry_maker, cwd)
        local async = require("plenary.async")
        local channel = require("plenary.async.control").channel

        local active_cancel = nil

        local function cancel_active()
          if active_cancel then
            local fn_cancel = active_cancel
            active_cancel = nil
            fn_cancel()
          end
        end

        local function callable(_, prompt, process_result, process_complete)
          cancel_active()

          local cmd = command_generator(prompt)
          if not cmd or #cmd == 0 then
            process_complete()
            return
          end

          local bin = cmd[1]
          local args = {}
          for i = 2, #cmd do
            args[#args + 1] = cmd[i]
          end

          local stdout = vim.uv.new_pipe(false)
          local cancelled = false
          local eof = false
          local closed = false
          local pending_wakeup = nil
          local handle = nil

          local function cleanup(kill_proc)
            if closed then
              return
            end
            closed = true
            if stdout and not stdout:is_closing() then
              pcall(stdout.read_stop, stdout)
              pcall(stdout.close, stdout)
            end
            if handle and not handle:is_closing() then
              if kill_proc then
                pcall(vim.uv.process_kill, handle, "sigterm")
              end
              pcall(handle.close, handle)
            end
          end

          local function cancel()
            if cancelled then
              return
            end
            cancelled = true
            cleanup(true)
            local wake = pending_wakeup
            pending_wakeup = nil
            if wake then
              vim.schedule(function()
                wake(false)
              end)
            end
          end

          active_cancel = cancel

          handle = vim.uv.spawn(bin, {
            args = args,
            cwd = cwd,
            stdio = { nil, stdout, nil },
          }, function()
            if handle and not handle:is_closing() then
              pcall(handle.close, handle)
            end
          end)

          if not handle then
            cleanup(false)
            if active_cancel == cancel then
              active_cancel = nil
            end
            process_complete()
            return
          end

          local function read_next_chunk()
            if cancelled or eof then
              return false
            end
            local done = false
            local read_tx, read_rx = channel.oneshot()
            pending_wakeup = function(val)
              if not done then
                done = true
                pending_wakeup = nil
                read_tx(val)
              end
            end
            local ok = pcall(stdout.read_start, stdout, function(err, data)
              if stdout and not stdout:is_closing() then
                pcall(stdout.read_stop, stdout)
              end
              if cancelled then
                return
              end
              if err or data == nil then
                eof = true
                if pending_wakeup then
                  pending_wakeup(nil)
                end
              else
                if pending_wakeup then
                  pending_wakeup(data)
                end
              end
            end)
            if not ok then
              eof = true
              pending_wakeup = nil
              return nil
            end
            return read_rx()
          end

          local remainder = ""
          local line_num = 0
          local aborted = false

          while true do
            local chunk = read_next_chunk()
            if cancelled or chunk == false then
              aborted = true
              break
            end

            -- libuv コールバックからメインループへ戻す
            async.util.scheduler()
            if cancelled then
              aborted = true
              break
            end

            if chunk == nil then
              if remainder ~= "" then
                line_num = line_num + 1
                local entry = entry_maker(remainder)
                if entry then
                  entry.index = line_num
                  if process_result(entry) then
                    aborted = true
                  end
                end
              end
              break
            end

            local data = remainder .. chunk:gsub("\r", "")
            local start_idx = 1
            local batch = 0

            while true do
              local nl = data:find("\n", start_idx, true)
              if not nl then
                remainder = data:sub(start_idx)
                break
              end
              local line = data:sub(start_idx, nl - 1)
              start_idx = nl + 1

              batch = batch + 1
              if batch >= 50 then
                batch = 0
                async.util.scheduler()
                if cancelled then
                  aborted = true
                  break
                end
              end

              line_num = line_num + 1
              local entry = entry_maker(line)
              if entry then
                entry.index = line_num
                if process_result(entry) then
                  aborted = true
                  break
                end
              end
            end

            if aborted then
              break
            end
          end

          if active_cancel == cancel then
            active_cancel = nil
          end

          if aborted or cancelled then
            cleanup(true)
            return
          end

          cleanup(false)
          process_complete()
        end

        return setmetatable({
          close = cancel_active,
          cancel = cancel_active,
        }, {
          __call = callable,
        })
      end

      -- リスト収集中でも先頭候補 (1行目) を即座に選択ハイライトし、
      -- <CR> で開く対象と <C-g> の移動元が常に視覚的に分かるようにする
      local function enable_live_selection(picker)
        local orig_entry_adder = picker.entry_adder
        local orig_move_selection = picker.move_selection
        local orig_do_selection = picker._do_selection
        local user_moved_find_id = nil
        local select_scheduled = false

        picker.move_selection = function(self, change)
          user_moved_find_id = self._find_id
          return orig_move_selection(self, change)
        end

        picker.entry_adder = function(self, index, entry, score, insert)
          orig_entry_adder(self, index, entry, score, insert)
          if index == 1 and user_moved_find_id ~= self._find_id and not select_scheduled then
            select_scheduled = true
            local target_find_id = self._find_id
            vim.schedule(function()
              select_scheduled = false
              if self.closed or self._find_id ~= target_find_id then
                return
              end
              if user_moved_find_id == self._find_id then
                return
              end
              if self.results_bufnr and vim.api.nvim_buf_is_valid(self.results_bufnr)
                and self.results_win and vim.api.nvim_win_is_valid(self.results_win)
                and self.manager and self.manager:num_results() > 0 then
                self:set_selection(self:get_reset_row())
              end
            end)
          end
        end

        picker._do_selection = function(self, prompt)
          -- 収集中にユーザーがすでに <C-g>/<C-t> で移動済みなら、完了時に先頭へ戻さない
          if user_moved_find_id == self._find_id and self._selection_row ~= nil and self:can_select_row(self._selection_row) then
            self:set_selection(self._selection_row)
            return
          end
          return orig_do_selection(self, prompt)
        end

        return picker
      end

      local function run_live_grep()
        local pickers = require("telescope.pickers")
        local sorters = require("telescope.sorters")
        local make_entry = require("telescope.make_entry")
        local conf = require("telescope.config").values
        local cwd = vim.uv.cwd()

        local has_rg = fn.executable("rg") == 1
        local use_git_grep = (not has_rg) and is_git_repo()

        local function command_generator(prompt)
          if not prompt or prompt == "" then
            return nil
          end
          if has_rg then
            return {
              "rg", "--color=never", "--no-heading", "--with-filename",
              "--line-number", "--column", "--smart-case", "--", prompt,
            }
          elseif use_git_grep then
            return {
              "git", "grep", "--no-color", "-nI", "-i", "--untracked", "-e", prompt,
            }
          else
            return {
              "grep", "-rnIH", "-i",
              "--exclude-dir=.git",
              "--exclude-dir=.venv",
              "--exclude-dir=venv",
              "--exclude-dir=node_modules",
              "--exclude-dir=__pycache__",
              "--exclude-dir=.dependencies",
              "--exclude-dir=Library",
              "--exclude-dir=Applications",
              "--exclude-dir=.Trash",
              "--exclude-dir=.cache",
              "--exclude-dir=.local",
              "--exclude-dir=.npm",
              "--exclude-dir=.cargo",
              "--exclude-dir=.gemini",
              "--", prompt, ".",
            }
          end
        end

        local entry_maker
        if has_rg then
          entry_maker = make_entry.gen_from_vimgrep({ cwd = cwd })
        else
          -- git grep / BSD grep の file:line:text 形式をパース
          entry_maker = function(line)
            local filename, lnum, text = line:match("^(.-):(%d+):(.*)$")
            if not filename then
              return nil
            end
            filename = filename:gsub("^%./", "")
            local num = tonumber(lnum) or 1
            return {
              value = line,
              ordinal = filename .. ":" .. lnum .. ":" .. text,
              display = string.format("%s:%d: %s", filename, num, vim.trim(text)),
              filename = filename,
              cwd = cwd,
              lnum = num,
              col = 1,
              text = text,
            }
          end
        end

        local finder = new_cancelable_job_finder(command_generator, entry_maker, cwd)

        enable_live_selection(pickers.new({ cwd = cwd }, {
          prompt_title = "Live Grep",
          finder = finder,
          previewer = conf.grep_previewer({ cwd = cwd }),
          sorter = sorters.highlighter_only({}),
          push_cursor_on_edit = true,
          attach_mappings = function(prompt_bufnr, keymap)
            keymap("i", "<c-space>", actions.to_fuzzy_refine)
            -- 入力が変わった瞬間に実行中の検索プロセスを即時キャンセルして次の検索へ切り替える
            vim.api.nvim_buf_attach(prompt_bufnr, false, {
              on_lines = function()
                finder.cancel()
              end,
            })
            return true
          end,
        })):find()
      end

      --======================================================================
      -- Telescope 基本設定
      --======================================================================
      telescope.setup({
        defaults = {
          prompt_prefix = "> ",
          selection_caret = "▸ ",
          entry_prefix = "  ",
          sorting_strategy = "ascending",
          layout_strategy = "horizontal",
          layout_config = {
            prompt_position = "bottom",
            horizontal = {
              width = 0.85,
              height = 0.80,
              preview_width = 0.50,
              preview_cutoff = 100,
            },
          },
          border = true,
          preview = {
            treesitter = false, -- Neovim 0.12 + nvim-treesitter 未導入環境でも確実に色付け
          },
          mappings = {
            i = {
              ["<C-g>"] = actions.move_selection_next,
              ["<C-t>"] = actions.move_selection_previous,
              ["<C-n>"] = actions.move_selection_next,
              ["<C-p>"] = actions.move_selection_previous,
              ["<Esc>"] = actions.close,
              ["<C-c>"] = actions.close,
            },
            n = {
              ["q"] = actions.close,
              ["<Esc>"] = actions.close,
              ["<C-g>"] = actions.move_selection_next,
              ["<C-t>"] = actions.move_selection_previous,
            },
          },
        },
        pickers = {
          current_buffer_fuzzy_find = {
            sorting_strategy = "ascending",
            previewer = false,
          },
        },
      })

      --======================================================================
      -- sp で除外するバイナリ・非テキストファイル (O(1) 拡張子/ファイル名判定)
      --======================================================================
      local ignored_filenames = {
        [".ds_store"] = true,
        ["thumbs.db"] = true,
        ["desktop.ini"] = true,
        [".localized"] = true,
      }

      local ignored_extensions = {
        -- 画像 (svg はテキスト編集対象なので残す)
        png = true, jpg = true, jpeg = true, gif = true, webp = true,
        bmp = true, ico = true, icns = true, tif = true, tiff = true,
        heic = true, heif = true, avif = true, psd = true, ai = true,
        eps = true, raw = true, cr2 = true, nef = true,
        -- 音声・動画
        mp3 = true, wav = true, flac = true, aac = true, ogg = true,
        m4a = true, wma = true, aiff = true, mid = true, midi = true,
        mp4 = true, mov = true, avi = true, mkv = true, webm = true,
        wmv = true, flv = true, m4v = true, mpeg = true, mpg = true,
        -- アーカイブ・パッケージ・ディスクイメージ
        zip = true, tar = true, gz = true, tgz = true, bz2 = true,
        xz = true, ["7z"] = true, rar = true, zst = true, lz4 = true,
        jar = true, war = true, ear = true, whl = true, egg = true,
        dmg = true, pkg = true, iso = true, deb = true, rpm = true,
        apk = true, ipa = true,
        -- コンパイル済み・バイナリ・共有ライブラリ・バイトコード
        o = true, a = true, so = true, dylib = true, dll = true,
        exe = true, bin = true, obj = true, lib = true, class = true,
        pyc = true, pyo = true, pyd = true, wasm = true, beam = true,
        elc = true, luac = true, rlib = true, pdb = true, ilk = true,
        exp = true, out = true, node = true,
        -- Office・PDF・電子書籍
        pdf = true, doc = true, docx = true, xls = true, xlsx = true,
        xlsm = true, xlsb = true, ppt = true, pptx = true, odt = true,
        ods = true, odp = true, pages = true, numbers = true, key = true,
        epub = true, mobi = true,
        -- フォント
        ttf = true, otf = true, woff = true, woff2 = true, eot = true,
        -- DB・機械学習モデル・バイナリデータ・スワップ
        db = true, sqlite = true, sqlite3 = true, ["sqlite-wal"] = true,
        ["sqlite-shm"] = true, ldb = true, mdb = true, parquet = true,
        feather = true, arrow = true, hdf5 = true, h5 = true, npy = true,
        npz = true, pkl = true, pickle = true, pt = true, pth = true,
        ckpt = true, onnx = true, safetensors = true, gguf = true,
        pb = true, avro = true, orc = true, dat = true, ibgzenc = true,
        swp = true, swo = true, swn = true,
      }

      local function is_binary_or_junk(rel)
        if rel:find("%.dSYM/", 1) or rel:find("%.app/", 1) then
          return true
        end
        local basename = (rel:match("([^/]+)$") or rel):lower()
        if ignored_filenames[basename] then
          return true
        end
        local ext = basename:match(".+%.([^.]+)$")
        return ext ~= nil and ignored_extensions[ext] == true
      end

      -- async_oneshot_finder の既知バグ (Lua では 0 が真のため 1 行ごとに yield される・
      -- nil 穴で ipairs が止まる・収集中のキー入力で stdout:iter が競合して絞り込みが止まる) を
      -- 回避する高速キャッシュ付き非同期ファインダー
      local function new_cached_async_finder(opts)
        local async = require("plenary.async")
        local channel = require("plenary.async.control").channel

        local entries = {}
        for _, e in ipairs(opts.results or {}) do
          e.index = #entries + 1
          entries[#entries + 1] = e
        end

        local entry_maker = opts.entry_maker
        local max_results = opts.max_results or 50000
        local job_started = false
        local job_done = false
        local closed = false
        local handle = nil
        local stdout = nil
        local active = nil
        local gen = 0

        local function wake_consumer(c)
          if c and c.wake then
            local w = c.wake
            c.wake = nil
            w()
          end
        end

        local function stop_job(kill_proc)
          if stdout and not stdout:is_closing() then
            pcall(stdout.read_stop, stdout)
            pcall(stdout.close, stdout)
          end
          stdout = nil
          if handle and not handle:is_closing() then
            if kill_proc then
              pcall(vim.uv.process_kill, handle, "sigterm")
            end
            pcall(handle.close, handle)
          end
          handle = nil
        end

        local function feed_new_to_active()
          local c = active
          if not c or not c.caught_up or c.finished then
            return
          end
          while c.next_idx <= #entries do
            if active ~= c or closed then
              return
            end
            local e = entries[c.next_idx]
            c.next_idx = c.next_idx + 1
            if c.process_result(e) then
              c.finished = true
              wake_consumer(c)
              return
            end
          end
          if job_done and not c.finished then
            c.finished = true
            c.process_complete()
            wake_consumer(c)
          end
        end

        local function finish_collection(kill_proc)
          if job_done then
            return
          end
          job_done = true
          stop_job(kill_proc)
          feed_new_to_active()
        end

        local function start_collection()
          if job_started then
            return
          end
          job_started = true

          local cmd_spec = opts.fn_command()
          if not cmd_spec or not cmd_spec.command then
            job_done = true
            return
          end

          stdout = vim.uv.new_pipe(false)
          local remainder = ""

          handle = vim.uv.spawn(cmd_spec.command, {
            args = cmd_spec.args or {},
            cwd = opts.cwd,
            stdio = { nil, stdout, nil },
          }, function()
            vim.schedule(function()
              if handle and not handle:is_closing() then
                pcall(handle.close, handle)
              end
              handle = nil
            end)
          end)

          if not handle then
            finish_collection(false)
            return
          end

          stdout:read_start(function(err, data)
            vim.schedule(function()
              if closed or job_done then
                return
              end
              if err or data == nil then
                if remainder ~= "" and #entries < max_results then
                  local e = entry_maker(remainder)
                  if e then
                    e.index = #entries + 1
                    entries[#entries + 1] = e
                  end
                end
                remainder = ""
                finish_collection(false)
                return
              end

              local buf = remainder .. data:gsub("\r", "")
              local start_i = 1
              while true do
                local nl = buf:find("\n", start_i, true)
                if not nl then
                  remainder = buf:sub(start_i)
                  break
                end
                local line = buf:sub(start_i, nl - 1)
                start_i = nl + 1
                if #entries >= max_results then
                  remainder = ""
                  finish_collection(true)
                  return
                end
                local e = entry_maker(line)
                if e then
                  e.index = #entries + 1
                  entries[#entries + 1] = e
                end
              end
              feed_new_to_active()
            end)
          end)
        end

        local function close()
          closed = true
          local prev = active
          active = nil
          wake_consumer(prev)
          finish_collection(true)
        end

        local function callable(_, _, process_result, process_complete)
          if closed then
            return
          end
          start_collection()

          gen = gen + 1
          local prev = active
          local consumer = {
            gen = gen,
            process_result = process_result,
            process_complete = process_complete,
            next_idx = 1,
            caught_up = false,
            finished = false,
            wake = nil,
          }
          active = consumer
          wake_consumer(prev)

          local batch = 0
          while consumer.next_idx <= #entries do
            if active ~= consumer or closed then
              return
            end
            local e = entries[consumer.next_idx]
            consumer.next_idx = consumer.next_idx + 1
            if process_result(e) then
              consumer.finished = true
              return
            end
            batch = batch + 1
            if batch >= 500 then
              batch = 0
              async.util.scheduler()
            end
          end

          if active ~= consumer or closed then
            return
          end

          if job_done then
            consumer.finished = true
            process_complete()
            return
          end

          -- 収集中: 新規チャンクを feed_new_to_active() で逐次流し込み、完了か次の入力で終了
          local tx, rx = channel.oneshot()
          consumer.wake = tx
          consumer.caught_up = true
          feed_new_to_active()
          if not consumer.finished and active == consumer and not closed then
            rx()
          end
        end

        return setmetatable({
          close = close,
          results = entries,
          entry_maker = entry_maker,
        }, {
          __call = callable,
        })
      end

      local function run_buffers_and_files()
        local pickers = require("telescope.pickers")
        local sorters = require("telescope.sorters")
        local conf = require("telescope.config").values
        local entry_display = require("telescope.pickers.entry_display")
        local utils = require("telescope.utils")

        local cwd = vim.uv.cwd()
        local real_cwd = vim.uv.fs_realpath(cwd) or cwd
        local cwd_prefix = cwd:sub(-1) == "/" and cwd or (cwd .. "/")
        local real_cwd_prefix = real_cwd:sub(-1) == "/" and real_cwd or (real_cwd .. "/")

        local displayer = entry_display.create({
          separator = " ",
          items = {
            { width = 1 }, -- "●" (開いているバッファ) / 空白 (通常ファイル)
            { width = 2 }, -- ファイルアイコン
            { remaining = true }, -- パス
          },
        })

        local function make_display(entry)
          local badge = ""
          local badge_hl = nil
          if entry.is_buffer then
            badge = "●"
            badge_hl = entry.is_modified and "TelescopeBufferModifiedBadge" or "TelescopeBufferBadge"
          end
          local icon, icon_hl = utils.get_devicons(entry.filename or entry.value, false)
          return displayer({
            badge_hl and { badge, badge_hl } or badge,
            icon_hl and { icon, icon_hl } or (icon or ""),
            entry.display_path,
          })
        end

        -- 1. 開いている listed バッファ（Terminal 除く）を MRU 順で先に収集
        local bufnrs = vim.tbl_filter(function(bufnr)
          if fn.buflisted(bufnr) ~= 1 then
            return false
          end
          if vim.bo[bufnr].buftype == "terminal" then
            return false
          end
          local name = vim.api.nvim_buf_get_name(bufnr)
          if name == "" and not vim.bo[bufnr].modified then
            -- 空の未編集 [No Name] バッファはノイズになるため除外
            local lines = vim.api.nvim_buf_get_lines(bufnr, 0, 2, false)
            if #lines <= 1 and (lines[1] or "") == "" then
              return false
            end
          end
          return true
        end, vim.api.nvim_list_bufs())

        table.sort(bufnrs, function(a, b)
          local ia = fn.getbufinfo(a)[1]
          local ib = fn.getbufinfo(b)[1]
          return (ia and ia.lastused or 0) > (ib and ib.lastused or 0)
        end)

        local buffer_entries = {}
        local seen_rel = {}
        local seen_abs = {}

        for rank, bufnr in ipairs(bufnrs) do
          local name = vim.api.nvim_buf_get_name(bufnr)
          local abs_path = ""
          local display_path = "[No Name]"
          if name ~= "" then
            abs_path = vim.uv.fs_realpath(name) or fn.fnamemodify(name, ":p")
            if vim.startswith(abs_path, real_cwd_prefix) then
              display_path = abs_path:sub(#real_cwd_prefix + 1)
            elseif vim.startswith(name, cwd_prefix) then
              display_path = name:sub(#cwd_prefix + 1)
            else
              display_path = fn.fnamemodify(name, ":~")
            end
            seen_rel[display_path] = true
            seen_abs[abs_path] = true
          end

          buffer_entries[#buffer_entries + 1] = {
            index = rank,
            value = display_path,
            ordinal = display_path,
            display = make_display,
            display_path = display_path,
            filename = name ~= "" and name or display_path,
            path = abs_path ~= "" and abs_path or nil,
            bufnr = bufnr,
            cwd = cwd,
            is_buffer = true,
            is_modified = vim.bo[bufnr].modified,
            buf_rank = rank,
          }
        end

        -- 2. ファイル一覧を非同期取得（開いているバッファと重複するファイルは除外）
        local cmd_list = vim.deepcopy(get_find_command(cwd))
        local command = table.remove(cmd_list, 1)

        local function file_entry_maker(line)
          if not line or line == "" then
            return nil
          end
          local rel = line:gsub("^%./", "")
          if is_binary_or_junk(rel) then
            return nil
          end
          if seen_rel[rel] then
            return nil
          end
          local full = cwd_prefix .. rel
          if seen_abs[full] then
            return nil
          end
          return {
            value = rel,
            ordinal = rel,
            display = make_display,
            display_path = rel,
            filename = rel,
            path = full,
            cwd = cwd,
            is_buffer = false,
          }
        end

        local finder = new_cached_async_finder({
          results = buffer_entries,
          entry_maker = file_entry_maker,
          cwd = cwd,
          max_results = 50000,
          fn_command = function()
            return {
              command = command,
              args = cmd_list,
            }
          end,
        })

        -- 3. バッファを常に優先表示しつつ fzy ファジー検索を維持するソーター
        local base_sorter = sorters.get_fzy_sorter({})
        local buffer_first_sorter = sorters.Sorter:new({
          discard = true,
          scoring_function = function(_, prompt, line, entry)
            if not prompt or prompt == "" then
              if entry and entry.is_buffer then
                return 0.0001 * (entry.buf_rank or 1)
              end
              return 2
            end

            local base_score = base_sorter:scoring_function(prompt, line, entry)
            if base_score == -1 then
              return -1
            end

            if entry and entry.is_buffer then
              return base_score
            end
            return 2 + base_score
          end,
          highlighter = base_sorter.highlighter,
        })

        enable_live_selection(pickers.new({ cwd = cwd }, {
          prompt_title = "Buffers & Files",
          __locations_input = true,
          finder = finder,
          previewer = conf.grep_previewer({ cwd = cwd }),
          sorter = buffer_first_sorter,
        })):find()
      end

      --======================================================================
      -- キーマップ (ddu と同じ操作体系を維持)
      --======================================================================
      map("n", "sp", run_buffers_and_files, { silent = true, desc = "Telescope: Buffers & Files" })

      map("n", "sb", function()
        builtin.buffers({
          prompt_title = "Buffers",
          sort_mru = true,
        })
      end, { silent = true, desc = "Telescope: Buffers" })

      map("n", "sm", function()
        builtin.oldfiles({
          prompt_title = "Recent Files",
        })
      end, { silent = true, desc = "Telescope: Recent Files" })

      map("n", "sg", run_live_grep, { silent = true, desc = "Telescope: Live Grep" })

      map("n", "s/", function()
        builtin.current_buffer_fuzzy_find({
          prompt_title = "Lines",
        })
      end, { silent = true, desc = "Telescope: Search current buffer" })

      map("n", "s*", function()
        builtin.current_buffer_fuzzy_find({
          prompt_title = "Lines",
          default_text = fn.expand("<cword>"),
        })
      end, { silent = true, desc = "Telescope: Search word under cursor" })

      map("n", "sn", function()
        builtin.resume()
      end, { silent = true, desc = "Telescope: Resume search" })
    end,
  },
}
