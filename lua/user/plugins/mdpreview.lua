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
      "MdPreviewImages",
      "MdPreviewMathMode",
      "MdPreviewTableBorders",
    },
    keys = {
      { "<leader>mp", "<cmd>MdPreview<cr>", desc = "Markdown live preview" },
      { "<leader>mt", "<cmd>MdPreviewToc<cr>", desc = "Markdown TOC" },
      { "<leader>mi", "<cmd>MdPreviewImages<cr>", desc = "Markdown inline images" },
      { "<leader>mb", "<cmd>MdPreviewTableBorders<cr>", desc = "Markdown table row borders" },
    },
    opts = {
      split = "right",
      debounce_ms = 50,
      sync_scroll = true,
      treesitter_code = true,
      table_row_separator = true, -- 各データ行の間に細線（タイトル行下は太線）
      -- termaid (mermaid) や utftex (math/latex) が PATH にあれば非同期で自動利用
      auto_detect_renderers = true,
    },
  },
}
