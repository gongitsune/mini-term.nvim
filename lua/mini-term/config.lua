---@class MiniTerm.FloatOpts
---@field width? number 0〜1 なら画面に対する割合、1 より大きければ桁数
---@field height? number 0〜1 なら画面に対する割合、1 より大きければ行数
---@field border? string|string[]
---@field title? boolean|string true ならコマンド名から生成
---@field title_pos? "left"|"center"|"right"
---@field zindex? integer

---@class MiniTerm.SplitOpts
---@field height? number top/bottom 時の高さ（割合または行数）
---@field width? number left/right 時の幅（割合または桁数）

---@class MiniTerm.Key
---@field [1] string lhs
---@field [2]? fun(term: MiniTerm.Terminal):string? 省略時はキー名に対応する組み込みアクション
---@field mode? string|string[]
---@field expr? boolean
---@field desc? string

---@class MiniTerm.Opts
---@field position? "float"|"bottom"|"top"|"left"|"right"
---@field float? MiniTerm.FloatOpts
---@field split? MiniTerm.SplitOpts
---@field wo? table<string, any> ウィンドウローカルオプション
---@field cwd? string
---@field env? table<string, string>
---@field id? string 識別子を明示する（省略時は cmd・cwd・env・count から生成）
---@field count? integer 同じコマンドで別インスタンスを持つための番号（省略時は v:count1）
---@field start_insert? boolean 表示時にターミナルモードへ入る
---@field auto_insert? boolean バッファに入るたびにターミナルモードへ入る
---@field auto_close? boolean プロセス終了時にバッファを削除する
---@field keys? table<string, MiniTerm.Key|false>

---@class MiniTerm.LazygitOpts: MiniTerm.Opts
---@field cmd? string|string[] lazygit の実行ファイル
---@field args? string[] lazygit に渡す追加引数
---@field configure? boolean 編集コマンドを現在の Neovim に向ける設定を注入する
---@field theme? table<string, {fg?: string, bg?: string, bold?: boolean}>|false

---@class MiniTerm.Config: MiniTerm.Opts
---@field lazygit? MiniTerm.LazygitOpts

local M = {}

---@type MiniTerm.Config
M.defaults = {
  position = "float",
  float = {
    width = 0.9,
    height = 0.9,
    border = "rounded",
    title = true,
    title_pos = "center",
    zindex = 50,
  },
  split = {
    height = 0.3,
    width = 0.4,
  },
  wo = {},
  start_insert = true,
  auto_insert = true,
  auto_close = true,
  -- selene: allow(mixed_table)
  keys = {
    -- ノーマルモードの q でターミナルを隠す
    hide = { "q", mode = "n", desc = "Hide terminal" },
    -- ターミナルモードで <Esc> を素早く 2 回押すとノーマルモードへ
    term_normal = { "<Esc>", mode = "t", expr = true, desc = "Double escape to normal mode" },
  },
  lazygit = {
    cmd = "lazygit",
    args = {},
    count = 1,
    configure = true,
    keys = {
      -- lazygit は <Esc> を多用するので二度押し判定を無効にする
      term_normal = false,
    },
    theme = {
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
  },
}

---@type MiniTerm.Config
M.options = vim.deepcopy(M.defaults)

---@param opts? MiniTerm.Config
function M.setup(opts)
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})
end

--- グローバル設定（lazygit 以外）に opts を重ねたターミナル用オプションを返す
---@param opts? table
---@return MiniTerm.Opts
function M.merge(opts)
  local base = vim.deepcopy(M.options)
  base.lazygit = nil
  return vim.tbl_deep_extend("force", base, opts or {})
end

return M
