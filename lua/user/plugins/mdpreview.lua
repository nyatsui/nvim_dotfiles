return {
  -- mdpreview.nvim（ターミナル上でリアルタイムに左右分割プレビューできる純 Lua Markdown プラグイン）
  -- dev = true: ~/workspace/mdpreview.nvim があればそれを使い、無いマシンでは GitHub から取得
  {
    "nyatsui/mdpreview.nvim",
    dev = true,
    cmd = {
      "MdPreview",
      "MdPreviewToggle",
      "MdPreviewOpen",
      "MdPreviewClose",
      "MdPreviewToc",
      "MdPreviewRefresh",
      "MdPreviewMathMode",
    },
    keys = {
      { "<leader>mp", "<cmd>MdPreview<cr>", desc = "Markdown live preview" },
      { "<leader>mt", "<cmd>MdPreviewToc<cr>", desc = "Markdown TOC" },
    },
    opts = {
      split = "right",
      debounce_ms = 50,
      sync_scroll = true,
      treesitter_code = true,
      -- termaid (mermaid) や utftex (math/latex) が PATH にあれば非同期で自動利用
      auto_detect_renderers = true,
    },
  },
}
