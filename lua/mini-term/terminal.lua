local config = require("mini-term.config")

---@class MiniTerm.Terminal
---@field id string
---@field cmd string|string[]
---@field opts MiniTerm.Opts
---@field buf? integer
---@field win? integer
---@field job? integer
---@field prev_win? integer ターミナルを開く直前にいたウィンドウ
---@field lazygit? boolean lazygit 連携で作られたターミナルか
---@field serial integer プロセスごとに一意な番号。子プロセスに $MINI_TERM_SERIAL として渡す
local Terminal = {}
Terminal.__index = Terminal

local M = {}

---@type table<string, MiniTerm.Terminal>
local terminals = {}
local next_serial = 0

local group = vim.api.nvim_create_augroup("mini-term", { clear = true })

local split_dirs = { bottom = "below", top = "above", left = "left", right = "right" }

---@param cmd string|string[]
---@param opts MiniTerm.Opts
local function make_id(cmd, opts)
  if opts.id then
    return opts.id
  end
  return vim.inspect({ cmd = cmd, cwd = opts.cwd, env = opts.env, count = opts.count })
end

--- 割合（0〜1）または絶対値をセル数に変換する
---@param value number
---@param total integer
local function to_size(value, total)
  if value <= 1 then
    value = math.floor(total * value)
  end
  return math.max(1, math.min(math.floor(value), total))
end

---@param border any
local function has_border(border)
  if border == nil then
    -- 'winborder' は Neovim 0.11 以降
    local ok, winborder = pcall(function()
      return vim.o.winborder
    end)
    border = ok and winborder or "none"
  end
  return border ~= "none" and border ~= "" and border ~= false
end

---@param cmd string|string[]
---@param opts MiniTerm.Opts
---@return MiniTerm.Terminal
function Terminal.new(cmd, opts)
  local self = setmetatable({}, Terminal)
  self.cmd = cmd
  self.opts = opts
  self.id = make_id(cmd, opts)
  next_serial = next_serial + 1
  self.serial = next_serial
  return self
end

function Terminal:buf_valid()
  return self.buf ~= nil and vim.api.nvim_buf_is_valid(self.buf)
end

function Terminal:win_valid()
  return self.win ~= nil and vim.api.nvim_win_is_valid(self.win)
end

--- ウィンドウが表示中で、かつこのターミナルのバッファを表示しているか
function Terminal:is_open()
  return self:win_valid() and self:buf_valid() and vim.api.nvim_win_get_buf(self.win) == self.buf
end

--- ジョブが実行中か
function Terminal:is_running()
  return self.job ~= nil and self.job > 0 and vim.fn.jobwait({ self.job }, 0)[1] == -1
end

--- タイトルなどに使う表示名
function Terminal:name()
  local cmd = self.cmd
  if type(cmd) == "table" then
    cmd = cmd[1]
  end
  local name = vim.fn.fnamemodify(vim.split(cmd, "%s+", { trimempty = true })[1] or "terminal", ":t")
  local count = self.opts.count
  if count and count > 1 then
    name = ("%s #%d"):format(name, count)
  end
  return name
end

---@return vim.api.keyset.win_config
function Terminal:win_config()
  local opts = self.opts
  local pos = opts.position or "float"
  if pos == "float" then
    local f = opts.float or {}
    local columns = vim.o.columns
    -- コマンドラインとグローバルステータスラインの分を除く
    local lines = vim.o.lines - vim.o.cmdheight - (vim.o.laststatus == 3 and 1 or 0)
    local width = to_size(f.width or 0.9, columns)
    local height = to_size(f.height or 0.9, lines)
    local bordered = has_border(f.border)
    local inner_w = bordered and math.max(1, width - 2) or width
    local inner_h = bordered and math.max(1, height - 2) or height
    ---@type vim.api.keyset.win_config
    local cfg = {
      relative = "editor",
      width = inner_w,
      height = inner_h,
      row = math.floor((lines - height) / 2),
      col = math.floor((columns - width) / 2),
      style = "minimal",
      border = f.border,
      zindex = f.zindex,
    }
    if bordered and f.title then
      cfg.title = type(f.title) == "string" and f.title or (" %s "):format(self:name())
      cfg.title_pos = f.title_pos or "center"
    end
    return cfg
  end

  local dir = split_dirs[pos]
  if not dir then
    error(("mini-term: invalid position %q"):format(pos))
  end
  local s = opts.split or {}
  ---@type vim.api.keyset.win_config
  local cfg = { split = dir, win = -1, style = "minimal" }
  if dir == "below" or dir == "above" then
    cfg.height = to_size(s.height or 0.3, vim.o.lines)
  else
    cfg.width = to_size(s.width or 0.4, vim.o.columns)
  end
  return cfg
end

function Terminal:is_float()
  return (self.opts.position or "float") == "float"
end

--- 組み込みのキーアクション
---@type table<string, fun(term: MiniTerm.Terminal): string?>
local actions = {
  hide = function(term)
    -- :split で複製したウィンドウで押された場合はそのウィンドウを閉じる
    term:hide(vim.api.nvim_get_current_win())
  end,
  close = function(term)
    term:close()
  end,
  term_normal = function(term)
    -- 1 回目の <Esc> はそのままプログラムへ送り、200ms 以内の 2 回目でノーマルモードへ
    local now = vim.uv.hrtime()
    local last = term._last_esc
    term._last_esc = now
    if last and (now - last) < 200 * 1e6 then
      term._last_esc = nil
      return "<C-\\><C-n>"
    end
    return "<Esc>"
  end,
}

--- キーマップを (再) 設定する。前回設定したものは先に削除する
--- （その後ユーザーが同じキーを上書きしていたら、そのマッピングは残す）
function Terminal:setup_keys()
  for _, map in ipairs(self._maps or {}) do
    local mode, lhs, callback = map[1], map[2], map[3]
    local current = vim.fn.maparg(lhs, mode, false, true)
    if current.buffer == 1 and current.callback == callback then
      pcall(vim.keymap.del, mode, lhs, { buffer = self.buf })
    end
  end
  self._maps = {}
  for name, key in pairs(self.opts.keys or {}) do
    if key then
      local fn = key[2] or actions[name]
      if not fn then
        vim.notify(("mini-term: unknown key action %q"):format(name), vim.log.levels.WARN)
      else
        -- ユーザーが同じキーにバッファローカルのマッピングを定義していれば上書きしない
        -- （前回プラグインが設定したものは上で削除済み）
        local modes = {}
        for _, mode in ipairs(type(key.mode) == "table" and key.mode or { key.mode or "n" }) do
          if vim.fn.maparg(key[1], mode, false, true).buffer ~= 1 then
            modes[#modes + 1] = mode
          end
        end
        local callback = function()
          return fn(self)
        end
        if #modes > 0 then
          vim.keymap.set(modes, key[1], callback, {
            buffer = self.buf,
            expr = key.expr,
            nowait = true,
            desc = key.desc,
          })
        end
        for _, mode in ipairs(modes) do
          table.insert(self._maps, { mode, key[1], callback })
        end
      end
    end
  end
end

function Terminal:setup_buf()
  local buf = self.buf
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].buflisted = false
  vim.bo[buf].filetype = "mini_term"
  vim.b[buf].mini_term = self.id

  vim.api.nvim_create_autocmd("BufEnter", {
    group = group,
    buffer = buf,
    callback = function()
      if self.opts.auto_insert and self:is_running() then
        vim.cmd.startinsert()
      end
    end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    buffer = buf,
    callback = function()
      self.buf, self.job = nil, nil
      if terminals[self.id] == self then
        terminals[self.id] = nil
      end
    end,
  })
end

function Terminal:start()
  local cmd = self.cmd
  local job_opts = {
    cwd = self.opts.cwd,
    env = vim.tbl_extend("force", self.opts.env or {}, { MINI_TERM_SERIAL = tostring(self.serial) }),
    on_exit = function(job, code)
      -- close() 済み、または別プロセスに置き換わった後の通知は無視する
      if self.job ~= job then
        return
      end
      vim.schedule(function()
        -- lazygit などで外部から変更されたファイルを読み直す
        pcall(vim.cmd.checktime)
        if code ~= 0 then
          -- 異常終了時は出力を読めるようにバッファを残す
          vim.notify(("mini-term: %s exited with code %d"):format(self:name(), code), vim.log.levels.WARN)
        elseif self.opts.auto_close then
          self:close()
        end
      end)
    end,
  }
  local ok, job = pcall(vim.api.nvim_win_call, self.win, function()
    if vim.fn.has("nvim-0.11") == 1 then
      job_opts.term = true
      return vim.fn.jobstart(cmd, job_opts)
    end
    return vim.fn.termopen(cmd, job_opts)
  end)
  if not ok or not job or job <= 0 then
    self:close()
    error(("mini-term: failed to start %s: %s"):format(vim.inspect(cmd), ok and tostring(job) or job), 0)
  end
  self.job = job
  self:setup_buf()
end

function Terminal:apply_wo()
  if not self:is_float() then
    vim.wo[self.win].winfixheight = true
    vim.wo[self.win].winfixwidth = true
  end
  for k, v in pairs(self.opts.wo or {}) do
    vim.wo[self.win][k] = v
  end
end

--- ターミナルを表示してフォーカスする（必要ならプロセスを起動する）
---@return MiniTerm.Terminal
function Terminal:show()
  local cur = vim.api.nvim_get_current_win()
  if self:is_open() then
    if cur ~= self.win then
      self.prev_win = cur
      vim.api.nvim_set_current_win(self.win)
    end
  else
    self.prev_win = cur
    local new = not self:buf_valid()
    if new then
      self.buf = vim.api.nvim_create_buf(false, true)
    end
    self.win = vim.api.nvim_open_win(self.buf, true, self:win_config())
    self:apply_wo()
    if new then
      self:start()
    end
  end
  self:setup_keys()
  if self.opts.start_insert and self:is_running() then
    vim.cmd.startinsert()
  end
  return self
end

--- ウィンドウを閉じる。プロセスとバッファは残す
---@param win? integer :split で複製したウィンドウなど、self.win 以外を閉じたい場合に指定する
---@return MiniTerm.Terminal
function Terminal:hide(win)
  if win and win ~= self.win then
    if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == self.buf then
      if not pcall(vim.api.nvim_win_hide, win) then
        vim.api.nvim_win_call(win, function()
          vim.cmd("enew")
        end)
      end
    end
    return self
  end
  if not self:win_valid() then
    self.win = nil
    return self
  end
  local own = self.win --[[@as integer]]
  self.win = nil
  if vim.api.nvim_win_get_buf(own) ~= self.buf then
    -- 別のバッファに切り替えられていたら、そのウィンドウはもう管理しない
    return self
  end
  local was_current = vim.api.nvim_get_current_win() == own
  if not pcall(vim.api.nvim_win_hide, own) then
    -- 最後のウィンドウは閉じられないので空バッファに差し替える
    vim.api.nvim_win_call(own, function()
      vim.cmd("enew")
    end)
  end
  if was_current then
    vim.cmd.stopinsert()
    if self.prev_win and vim.api.nvim_win_is_valid(self.prev_win) then
      vim.api.nvim_set_current_win(self.prev_win)
    end
  end
  return self
end

---@return MiniTerm.Terminal
function Terminal:toggle()
  if self:is_open() then
    return self:hide()
  end
  return self:show()
end

--- プロセスを止め、ウィンドウとバッファを破棄する
function Terminal:close()
  if terminals[self.id] == self then
    terminals[self.id] = nil
  end
  self:hide()
  if self:is_running() then
    vim.fn.jobstop(self.job)
  end
  if self:buf_valid() then
    pcall(vim.api.nvim_buf_delete, self.buf, { force = true })
  end
  self.buf, self.win, self.job = nil, nil, nil
end

--- フロートの位置とサイズを画面サイズに合わせて再計算する
function Terminal:relayout()
  if self:is_open() and self:is_float() then
    vim.api.nvim_win_set_config(self.win, self:win_config())
  end
end

vim.api.nvim_create_autocmd("VimResized", {
  group = group,
  callback = function()
    for _, term in pairs(terminals) do
      term:relayout()
    end
  end,
})

M.Terminal = Terminal

--- cmd と opts に対応するターミナルを取得する。なければ作成する
---@param cmd? string|string[]
---@param opts? MiniTerm.Opts
---@param create? boolean false なら存在しない場合 nil を返す
---@return MiniTerm.Terminal?
function M.get(cmd, opts, create)
  opts = config.merge(opts)
  if opts.count == nil then
    opts.count = vim.v.count1
  end
  -- :cd / :lcd で移動したら別のターミナルにする
  -- 相対パスは呼び出し時のウィンドウの cwd で確定させ、ID とジョブの両方で同じ値を使う
  -- （vim.fs.normalize は $VAR を展開するので使わない）
  local cwd = vim.fn.fnamemodify(opts.cwd or vim.fn.getcwd(0), ":p")
  opts.cwd = #cwd > 1 and cwd:gsub("/+$", "") or cwd
  cmd = cmd or vim.o.shell
  local id = make_id(cmd, opts)
  local term = terminals[id]
  if term then
    if create ~= false then
      -- 位置やキーなど最新のオプションを反映する
      term.opts = opts
    end
  elseif create ~= false then
    term = Terminal.new(cmd, opts)
    terminals[id] = term
  end
  return term
end

--- ウィンドウ（省略時は現在のウィンドウ）に表示されているターミナルを返す
---@param win? integer
---@return MiniTerm.Terminal?
function M.from_win(win)
  win = win or vim.api.nvim_get_current_win()
  if not vim.api.nvim_win_is_valid(win) then
    return nil
  end
  local buf = vim.api.nvim_win_get_buf(win)
  for _, term in pairs(terminals) do
    if term.buf == buf then
      return term
    end
  end
end

---@param serial integer
---@return MiniTerm.Terminal?
function M.by_serial(serial)
  for _, term in pairs(terminals) do
    if term.serial == serial then
      return term
    end
  end
end

---@return MiniTerm.Terminal[]
function M.list()
  local ret = vim.tbl_values(terminals)
  table.sort(ret, function(a, b)
    return a.id < b.id
  end)
  return ret
end

return M
