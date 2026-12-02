local config = require("mini-term.config")
local terminal = require("mini-term.terminal")

local M = {}

--- 最後に表示した lazygit ターミナル
---@type MiniTerm.Terminal?
M.current = nil

local plugin_root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")

--- lazygit から呼ばれる、ファイルを親 Neovim へ送るスクリプト
M.edit_script = plugin_root .. "/scripts/lazygit-edit.lua"

--- lazygit は編集コマンドを bash -c で実行するので POSIX シェル向けにクォートする
---@param s string
local function shell_quote(s)
  return "'" .. s:gsub("'", [['\'']]) .. "'"
end

---@param v any
local function yaml_scalar(v)
  if type(v) == "string" then
    return "'" .. v:gsub("'", "''") .. "'"
  end
  return tostring(v)
end

--- 設定ファイル用の最小限の YAML エンコーダ（map / 文字列リスト / スカラーのみ）
---@param tbl table
---@param indent? string
---@param out? string[]
---@return string[]
local function to_yaml(tbl, indent, out)
  indent = indent or ""
  out = out or {}
  local keys = vim.tbl_keys(tbl)
  table.sort(keys, function(a, b)
    return tostring(a) < tostring(b)
  end)
  for _, k in ipairs(keys) do
    local v = tbl[k]
    if type(v) == "table" and vim.islist(v) then
      out[#out + 1] = ("%s%s: [%s]"):format(indent, k, table.concat(vim.tbl_map(yaml_scalar, v), ", "))
    elseif type(v) == "table" then
      out[#out + 1] = ("%s%s:"):format(indent, k)
      to_yaml(v, indent .. "  ", out)
    else
      out[#out + 1] = ("%s%s: %s"):format(indent, k, yaml_scalar(v))
    end
  end
  return out
end
M._to_yaml = to_yaml

---@param name string
---@param attr "fg"|"bg"
---@return string?
local function hl_color(name, attr)
  local hl = vim.api.nvim_get_hl(0, { name = name, link = false })
  local c = hl[attr]
  return c and ("#%06x"):format(c) or nil
end

--- 現在のカラースキームから lazygit のテーマを生成する
---@param spec table<string, {fg?: string, bg?: string, bold?: boolean}>
---@return table<string, string[]>
function M.theme(spec)
  local theme = {}
  for key, s in pairs(spec) do
    local color = s.fg and hl_color(s.fg, "fg") or s.bg and hl_color(s.bg, "bg") or nil
    if color then
      theme[key] = s.bold and { color, "bold" } or { color }
    end
  end
  return theme
end

--- 注入する lazygit 設定を組み立てる
---@param opts MiniTerm.LazygitOpts
---@return table
function M.build_config(opts)
  local cfg = {}
  if opts.configure then
    local remote = table.concat({
      shell_quote(vim.v.progpath),
      "--clean",
      "-l",
      shell_quote(M.edit_script),
    }, " ")
    cfg.os = {
      edit = remote .. " {{filename}}",
      editAtLine = remote .. " {{filename}} {{line}}",
      -- コミットメッセージ編集など完了を待つ必要がある場合は、ターミナル内で nvim を起動する
      editAtLineAndWait = shell_quote(vim.v.progpath) .. " +{{line}} -- {{filename}}",
      openDirInEditor = remote .. " {{dir}}",
      editInTerminal = false,
    }
  end
  if opts.theme then
    local theme = M.theme(opts.theme)
    if not vim.tbl_isempty(theme) then
      cfg.gui = { theme = theme }
    end
  end
  return cfg
end

--- 生成した設定を書き出し、そのパスを返す
---@param opts MiniTerm.LazygitOpts
---@return string?
function M.write_config(opts)
  local cfg = M.build_config(opts)
  if vim.tbl_isempty(cfg) then
    return nil
  end
  local dir = vim.fn.stdpath("cache") .. "/mini-term"
  vim.fn.mkdir(dir, "p")
  -- 内容ごとに別ファイルにして、起動中の lazygit が読む設定を後から上書きしないようにする
  local lines = to_yaml(cfg)
  local hash = vim.fn.sha256(table.concat(lines, "\n")):sub(1, 12)
  local path = ("%s/lazygit-%d-%s.yml"):format(dir, vim.fn.getpid(), hash)
  vim.fn.writefile(lines, path)
  if not M._written then
    M._written = {}
    vim.api.nvim_create_autocmd("VimLeavePre", {
      group = vim.api.nvim_create_augroup("mini-term-lazygit", { clear = true }),
      callback = function()
        for written in pairs(M._written) do
          vim.fn.delete(written)
        end
      end,
    })
  end
  M._written[path] = true
  return path
end

---@type table<string, string|false>
local config_dirs = {}

--- ユーザー自身の lazygit 設定ファイル（存在するもののみ）
---@param bin string
---@param env? string opts.env.LG_CONFIG_FILE（省略時は $LG_CONFIG_FILE）
---@return string[]
function M.user_config_files(bin, env)
  env = env or vim.env.LG_CONFIG_FILE
  if env and env ~= "" then
    return vim.split(env, ",", { trimempty = true })
  end
  if config_dirs[bin] == nil then
    local res = vim.system({ bin, "--print-config-dir" }, { text = true }):wait()
    config_dirs[bin] = res.code == 0 and vim.trim(res.stdout or "") or false
  end
  local dir = config_dirs[bin]
  local file = dir and (dir .. "/config.yml")
  if file and vim.uv.fs_stat(file) then
    return { file }
  end
  return {}
end

---@param opts? MiniTerm.LazygitOpts
---@return string[] cmd, MiniTerm.LazygitOpts opts
local function resolve(opts)
  opts = vim.tbl_deep_extend("force", vim.deepcopy(config.options.lazygit or {}), opts or {})
  local cmd = type(opts.cmd) == "table" and vim.deepcopy(opts.cmd) or { opts.cmd or "lazygit" }
  vim.list_extend(cmd, opts.args or {})
  if not opts.cwd then
    local name = vim.api.nvim_buf_get_name(0)
    local start = (name ~= "" and vim.bo.buftype == "") and vim.fs.dirname(name) or vim.uv.cwd()
    opts.cwd = vim.fs.root(start, ".git") or vim.uv.cwd()
  end
  if opts.configure or opts.theme then
    -- 共通設定の env も含めて、ユーザーが指定した LG_CONFIG_FILE を探す
    local env = vim.tbl_extend("force", config.options.env or {}, opts.env or {})
    local files = M.user_config_files(cmd[1], env.LG_CONFIG_FILE)
    local generated = M.write_config(opts)
    if generated then
      files[#files + 1] = generated
    end
    if #files > 0 then
      -- 生成ファイル名はテーマ (配色) で変わるので、ID は生成前の env から作る
      opts.id = opts.id or vim.inspect({ lazygit = cmd, cwd = opts.cwd, env = opts.env, count = opts.count })
      opts.env = vim.tbl_extend("force", opts.env or {}, { LG_CONFIG_FILE = table.concat(files, ",") })
    end
  end
  return cmd, opts
end

---@param action "toggle"|"show"
---@param opts? MiniTerm.LazygitOpts
local function run(action, opts)
  if action == "toggle" and opts == nil then
    -- 表示中の lazygit の中からのトグルは、cwd に関係なくそのインスタンスを隠す
    local current = terminal.from_win()
    if current and current.lazygit then
      return current:hide(vim.api.nvim_get_current_win())
    end
  end
  local merged = vim.tbl_deep_extend("force", config.options.lazygit or {}, opts or {})
  local bin = type(merged.cmd) == "table" and merged.cmd[1] or merged.cmd or "lazygit"
  if vim.fn.executable(bin) ~= 1 then
    vim.notify(("mini-term: %s is not executable"):format(bin), vim.log.levels.ERROR)
    return nil
  end
  local cmd, o = resolve(opts)
  local term = terminal.get(cmd, o) --[[@as MiniTerm.Terminal]]
  term.lazygit = true
  M.current = term
  return term[action](term)
end

--- lazygit をトグルする
---@param opts? MiniTerm.LazygitOpts
function M.toggle(opts)
  return run("toggle", opts)
end

--- lazygit を表示する
---@param opts? MiniTerm.LazygitOpts
function M.open(opts)
  return run("show", opts)
end

---@param win integer
local function is_edit_target(win)
  if not vim.api.nvim_win_is_valid(win) or vim.api.nvim_win_get_config(win).relative ~= "" then
    return false
  end
  local buf = vim.api.nvim_win_get_buf(win)
  -- 'winfixbuf' (0.10+) のウィンドウは別バッファに切り替えられない
  local ok, fixed = pcall(function()
    return vim.wo[win].winfixbuf
  end)
  return vim.b[buf].mini_term == nil and vim.bo[buf].buftype == "" and not (ok and fixed)
end

--- ファイルを開くウィンドウを選ぶ
---@param prev? integer
local function pick_win(prev)
  if prev and is_edit_target(prev) then
    return prev
  end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if is_edit_target(win) then
      return win
    end
  end
end

--- lazygit から呼ばれる: lazygit を隠して、元のウィンドウでファイルを開く
---@param file string
---@param line? integer
---@param serial? integer 呼び出し元ターミナルの $MINI_TERM_SERIAL
function M.edit(file, line, serial)
  line = type(line) == "number" and line or nil
  serial = type(serial) == "number" and serial > 0 and serial or nil
  local term ---@type MiniTerm.Terminal?
  if serial then
    -- 呼び出し元が既に閉じられていたら、無関係なターミナルは隠さない
    term = terminal.by_serial(serial)
  else
    term = terminal.from_win() or M.current
  end
  local prev = term and term.prev_win
  if term and term.buf then
    -- :split で複製したウィンドウも含め、lazygit を表示しているウィンドウをすべて閉じる
    for _, w in ipairs(vim.fn.win_findbuf(term.buf)) do
      if w ~= term.win then
        term:hide(w)
      end
    end
    term:hide()
  end
  local win = pick_win(prev)
  if win then
    vim.api.nvim_set_current_win(win)
  else
    -- 適切なウィンドウが無ければ (ファイラーなどを残して) 分割して開く
    vim.cmd("botright new")
  end
  vim.cmd.stopinsert()
  -- 既に開いているファイルなら :edit で読み直さず (E37 回避)、カーソル移動だけ行う。
  -- シンボリックリンク経由でも同じファイルと判定する
  local current = vim.api.nvim_buf_get_name(0)
  if current ~= "" and vim.fn.resolve(current) == vim.fn.resolve(file) then
    if not vim.bo.modified then
      -- lazygit 側での変更 (checkout など) を反映する
      pcall(vim.cmd.checktime, vim.api.nvim_get_current_buf())
    end
  else
    if vim.bo.modified and not vim.o.hidden then
      -- 'nohidden' で未保存のバッファは離れられないので分割する
      vim.cmd("split")
    end
    vim.cmd.edit(vim.fn.fnameescape(file))
  end
  if line and line > 0 then
    pcall(vim.api.nvim_win_set_cursor, 0, { line, 0 })
    vim.cmd("normal! zz")
  end
end

return M
