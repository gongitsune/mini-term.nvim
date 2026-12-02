# mini-term.nvim

[Snacks.terminal](https://github.com/folke/snacks.nvim) を参考にした小さなフローティングターミナルプラグインです。

- フローティング / 分割（bottom・top・left・right）ウィンドウでターミナルをトグル
- コマンド・cwd（`:lcd` も考慮）・env・count ごとに別々のターミナルを保持
- プロセスが正常終了したら自動で閉じ、異常終了なら出力を残して通知。終了時に `:checktime` で外部での変更を読み直す
- lazygit 連携
  - lazygit で `e` を押すと、lazygit を隠し（プロセスは残したまま）、今の Neovim でファイルを開く
  - カラースキームから lazygit のテーマを生成

## インストール

Neovim 0.10 以降が必要です（0.11 以降を推奨）。lazygit 連携を使う場合は lazygit も必要です。

### vim.pack（Neovim 0.12 以降）

```lua
vim.pack.add({ "https://github.com/gongitsune/mini-term.nvim" })
require("mini-term").setup()

vim.keymap.set({ "n", "t" }, "<C-/>", function()
  require("mini-term").toggle()
end, { desc = "Toggle terminal" })
vim.keymap.set("n", "<leader>gg", function()
  require("mini-term").lazygit()
end, { desc = "Lazygit" })
```

### lazy.nvim

```lua
{
  "gongitsune/mini-term.nvim",
  opts = {},
  keys = {
    { "<C-/>", function() require("mini-term").toggle() end, mode = { "n", "t" }, desc = "Toggle terminal" },
    { "<leader>gg", function() require("mini-term").lazygit() end, desc = "Lazygit" },
  },
}
```

`setup()` を呼ばなくてもデフォルト設定で動きます。

## 使い方

### Lua API

```lua
local mt = require("mini-term")

mt.toggle()                         -- 'shell' をトグル（ターミナル内で呼ぶとそのターミナルを隠す）
mt.toggle("htop")                   -- コマンドを指定
mt.toggle(nil, { position = "bottom" })
mt.toggle(nil, { count = 2 })       -- 2 番目のシェル（省略時は v:count1）
mt.open("btop")                     -- トグルせず表示・フォーカス
mt.get("htop", {}, false)           -- 取得のみ（無ければ nil）
mt.list()                           -- 管理中のターミナル一覧

mt.lazygit()                        -- lazygit をトグル
mt.lazygit({ args = { "log" } })    -- 引数付き
mt.lazygit.open()                   -- トグルせず表示
```

`toggle` / `open` は `MiniTerm.Terminal` を返します。`term:show()` `term:hide()` `term:toggle()` `term:close()` `term:is_open()` `term:is_running()` が使えます。

マッピングで `3<C-/>` のようにカウントを付けると、そのカウントに対応するターミナルが開きます。

### コマンド

| コマンド | 説明 |
| --- | --- |
| `:[N]MiniTerm [cmd]` | ターミナルをトグル（`N` は count） |
| `:MiniTermLazygit [args]` | lazygit をトグル |

### デフォルトのキー

| モード | キー | 動作 |
| --- | --- | --- |
| ノーマル | `q` | ターミナルを隠す |
| ターミナル | `<Esc>` を素早く 2 回 | ノーマルモードへ（lazygit では無効） |

## 設定

デフォルト値は次のとおりです。

```lua
require("mini-term").setup({
  position = "float", -- "float" | "bottom" | "top" | "left" | "right"
  float = {
    width = 0.9,      -- 0〜1 は割合、それより大きい値はセル数
    height = 0.9,
    border = "rounded",
    title = true,     -- true ならコマンド名、文字列なら固定タイトル
    title_pos = "center",
    zindex = 50,
  },
  split = {
    height = 0.3,     -- bottom / top のとき
    width = 0.4,      -- left / right のとき
  },
  wo = {},            -- ウィンドウローカルオプション
  start_insert = true, -- 表示時にターミナルモードへ
  auto_insert = true,  -- バッファに入るたびにターミナルモードへ
  auto_close = true,   -- 正常終了（終了コード 0）時にバッファを削除
  keys = {
    hide = { "q", mode = "n" },
    term_normal = { "<Esc>", mode = "t", expr = true },
    -- 独自のキー: { lhs, function(term) ... end, mode = ... }
    -- false で無効化
  },
  lazygit = {
    cmd = "lazygit",
    args = {},
    configure = true, -- 編集コマンドを現在の Neovim へ向ける
    keys = { term_normal = false },
    theme = {         -- false で無効化
      activeBorderColor = { fg = "MatchParen", bold = true },
      inactiveBorderColor = { fg = "FloatBorder" },
      searchingActiveBorderColor = { fg = "MatchParen", bold = true },
      optionsTextColor = { fg = "Function" },
      selectedLineBgColor = { bg = "Visual" },
      cherryPickedCommitFgColor = { fg = "Function" },
      cherryPickedCommitBgColor = { fg = "Identifier" },
      unstagedChangesColor = { fg = "DiagnosticError" },
      defaultFgColor = { fg = "Normal" },
    },
    -- 上記以外のターミナル用オプション（position, float など）も指定できる
  },
})
```

## lazygit 連携の仕組み

1. lazygit の起動時に `stdpath("cache")/mini-term/lazygit-<pid>-<hash>.yml` を生成し、`LG_CONFIG_FILE` でユーザー自身の設定の後ろに重ねます。生成するファイルは設定の内容ごとに分け、Neovim の終了時に削除します。ユーザー自身の設定は `opts.env.LG_CONFIG_FILE`、`$LG_CONFIG_FILE`、`config.yml` の順に探します。ユーザー設定はそのまま有効です。
2. 生成した設定では `os.edit` などを `nvim --clean -l scripts/lazygit-edit.lua {{filename}} {{line}}` に置き換えます。
3. このスクリプトはターミナル内で自動的に設定される `$NVIM` を使って親 Neovim に RPC で接続し、`require("mini-term.lazygit").edit(file, line, serial)` を呼びます。`serial` は各ターミナルの子プロセスに渡される `$MINI_TERM_SERIAL` で、どの lazygit からの要求かを特定するのに使います。
4. 親 Neovim 側では lazygit のウィンドウを隠し、lazygit を開く前にいたウィンドウでファイルを開きます。
   使える通常ウィンドウがない場合や、`nohidden` で未保存のバッファを離れられない場合は分割して開きます。
   lazygit のプロセスは残るので、もう一度トグルすると同じ画面に戻れます。

コミットメッセージの編集のように、編集の完了を待つ必要がある操作（`editAtLineAndWait`）では、lazygit のターミナル内で nvim を起動します。

lazygit の作業ディレクトリは、現在のバッファが属する git リポジトリのルートです（ルートが見つからなければ cwd）。リポジトリごとに別の lazygit が保持されます。

## 開発

```sh
mise run test
# または
nvim --headless --clean -l tests/run.lua [フィルタ]
```
