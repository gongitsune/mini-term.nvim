local config = require("mini-term.config")
local terminal = require("mini-term.terminal")

local M = {}

---@param opts? MiniTerm.Config
function M.setup(opts)
  config.setup(opts)
end

--- ターミナルをトグルする。cmd を省略すると 'shell' を起動する
---@param cmd? string|string[]
---@param opts? MiniTerm.Opts
---@return MiniTerm.Terminal
function M.toggle(cmd, opts)
  if cmd == nil and opts == nil then
    -- ターミナルの中から引数なしで呼ばれたら、そのターミナルを隠す
    local current = terminal.from_win()
    if current then
      return current:hide(vim.api.nvim_get_current_win())
    end
  end
  return terminal.get(cmd, opts):toggle()
end

--- ターミナルを表示する（既にあれば再利用してフォーカスする）
---@param cmd? string|string[]
---@param opts? MiniTerm.Opts
---@return MiniTerm.Terminal
function M.open(cmd, opts)
  return terminal.get(cmd, opts):show()
end

--- ターミナルを取得する。create = false なら作成しない
---@param cmd? string|string[]
---@param opts? MiniTerm.Opts
---@param create? boolean
---@return MiniTerm.Terminal?
function M.get(cmd, opts, create)
  return terminal.get(cmd, opts, create)
end

--- 管理中のターミナル一覧
---@return MiniTerm.Terminal[]
function M.list()
  return terminal.list()
end

M.lazygit = setmetatable({}, {
  __call = function(_, opts)
    return require("mini-term.lazygit").toggle(opts)
  end,
  __index = function(_, k)
    return require("mini-term.lazygit")[k]
  end,
})

return M
