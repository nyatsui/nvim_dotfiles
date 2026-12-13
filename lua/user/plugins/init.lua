local lazypath = vim.fn.stdpath('data') .. '/lazy/lazy.nvim'
if not vim.loop.fs_stat(lazypath) then
  vim.fn.system({
    'git', 'clone', '--filter=blob:none',
    'https://github.com/folke/lazy.nvim.git',
    '--branch=stable', lazypath,
  })
end
vim.opt.rtp:prepend(lazypath)

-- 最終的にlazy.nvimに渡す、空のプラグインリストを作成
local plugins = {}

-- 読み込むプラグイン設定ファイルのリスト
local plugin_config_files = {
  "user.plugins.ui",
  -- "user.plugins.autocmd",
  "user.plugins.completion",
  -- "user.plugins.ddu", -- telescope.nvim を試用中 (戻す場合はこちらを有効化して telescope をコメントアウト)
  "user.plugins.telescope",
  -- "user.plugins.terminal", -- deol.nvim を使用しているため ddt.vim (denops/ddu 依存) は無効化
  "user.plugins.ai",
  "user.plugins.git",
  "user.plugins.editing",
  -- "user.plugins.defx", -- luafx.nvim を試用中 (戻す場合はこちらを有効化して luafx をコメントアウト)
  "user.plugins.luafx",
  "user.plugins.deol",
  "user.plugins.mdpreview",
}

-- 各ファイルを読み込み、メインのpluginsリストに内容を結合していく
for _, file in ipairs(plugin_config_files) do
  local loaded_plugins = require(file)
  vim.list_extend(plugins, loaded_plugins)
end

require("lazy").setup(plugins, {
  -- dev = true のプラグインは ~/workspace/<名前> を優先し、無ければ GitHub から取得
  dev = {
    path = "~/workspace",
    fallback = true,
  },
  checker = {
    enabled = true,
    notify = true,
  },
  change_detection = {
    enabled = true,
    notify = true,
  },
})
