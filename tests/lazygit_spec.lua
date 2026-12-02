--# selene: allow(incorrect_standard_library_use)
local mt = require("mini-term")
local lazygit = require("mini-term.lazygit")

local T = {}

local fake = { "sh", "-c", "sleep 60" }

local function tmpfile(lines)
  local path = vim.fn.tempname() .. ".txt"
  vim.fn.writefile(lines, path)
  return path
end

T["yaml encoder"] = function()
  local out = table.concat(
    lazygit._to_yaml({ os = { edit = "it's", editInTerminal = false }, gui = { x = { "#fff", "bold" } } }),
    "\n"
  )
  local expected = table.concat({
    "gui:",
    "  x: ['#fff', 'bold']",
    "os:",
    "  edit: 'it''s'",
    "  editInTerminal: false",
  }, "\n")
  assert(out == expected, out)
end

T["theme is generated from highlight groups"] = function()
  vim.api.nvim_set_hl(0, "MiniTermTestFg", { fg = "#112233" })
  vim.api.nvim_set_hl(0, "MiniTermTestBg", { bg = "#445566" })
  local theme = lazygit.theme({
    a = { fg = "MiniTermTestFg", bold = true },
    b = { bg = "MiniTermTestBg" },
    c = { fg = "MiniTermTestMissing" },
  })
  assert(vim.deep_equal(theme, { a = { "#112233", "bold" }, b = { "#445566" } }), vim.inspect(theme))
end

T["config routes edits to the remote script"] = function()
  local cfg = lazygit.build_config({ configure = true, theme = false })
  assert(cfg.os.editInTerminal == false)
  assert(cfg.os.edit:find("lazygit-edit.lua", 1, true))
  assert(cfg.os.editAtLine:find("{{line}}", 1, true))
  assert(cfg.gui == nil)
end

T["LG_CONFIG_FILE includes the generated config"] = function()
  local term = mt.lazygit.open({ cmd = fake, theme = false })
  local env = term.opts.env.LG_CONFIG_FILE
  assert(env:find("mini%-term/lazygit%-%d+%-%x+%.yml"), env)
  assert(lazygit.current == term)
end

T["edit hides lazygit and opens the file in the previous window"] = function()
  local origin = vim.api.nvim_get_current_win()
  local term = mt.lazygit.open({ cmd = fake, theme = false })
  assert(vim.api.nvim_get_current_win() == term.win)
  local path = tmpfile({ "a", "b", "c" })

  lazygit.edit(path, 2)

  assert(not term:is_open(), "lazygit should be hidden")
  assert(term:is_running(), "lazygit keeps running")
  assert(vim.api.nvim_get_current_win() == origin)
  assert(vim.api.nvim_buf_get_name(0) == path)
  assert(vim.api.nvim_win_get_cursor(0)[1] == 2)
end

T["edit from a split lazygit uses the other window"] = function()
  local origin = vim.api.nvim_get_current_win()
  local term = mt.lazygit.open({ cmd = fake, theme = false, position = "right" })
  local path = tmpfile({ "x" })
  lazygit.edit(path)
  assert(not term:is_open())
  assert(vim.api.nvim_get_current_win() == origin)
  assert(vim.api.nvim_buf_get_name(0) == path)
end

T["remote script talks to this Neovim over RPC"] = function()
  local origin = vim.api.nvim_get_current_win()
  local term = mt.lazygit.open({ cmd = fake, theme = false })
  local path = tmpfile({ "1", "2", "3", "4" })
  local result
  vim.system(
    { vim.v.progpath, "--clean", "-l", lazygit.edit_script, path, "3" },
    { env = { NVIM = vim.v.servername, MINI_TERM_SERIAL = tostring(term.serial) }, text = true },
    function(r)
      result = r
    end
  )
  assert(
    vim.wait(5000, function()
      return result ~= nil
    end, 10),
    "remote script timed out"
  )
  assert(result.code == 0, result.stderr)
  assert(not term:is_open())
  assert(vim.api.nvim_get_current_win() == origin)
  assert(vim.api.nvim_buf_get_name(0) == path)
  assert(vim.api.nvim_win_get_cursor(0)[1] == 3)
end

T["remote script fails without $NVIM"] = function()
  local r = vim.system({ vim.v.progpath, "--clean", "-l", lazygit.edit_script, "x" }, { env = { NVIM = "" } }):wait()
  assert(r.code ~= 0)
end

T["edit uses the terminal identified by serial"] = function()
  local origin = vim.api.nvim_get_current_win()
  local lg = mt.lazygit.open({ cmd = fake, theme = false })
  local other = mt.open({ "sh", "-c", "sleep 61" })
  assert(vim.api.nvim_get_current_win() == other.win)
  lazygit.edit(tmpfile({ "x" }), nil, lg.serial)
  assert(not lg:is_open(), "requesting lazygit should be hidden")
  assert(other:is_open(), "unrelated terminal should stay open")
  assert(vim.api.nvim_get_current_win() == origin)
end

T["toggle inside lazygit hides it regardless of cwd"] = function()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir .. "/.git", "p")
  local term = mt.lazygit.open({ cmd = fake, theme = false, cwd = dir })
  local n = #mt.list()
  mt.lazygit()
  assert(not term:is_open())
  assert(#mt.list() == n, "no new lazygit should be created")
end

T["LG_CONFIG_FILE from opts.env is preserved"] = function()
  local term = mt.lazygit.open({ cmd = fake, theme = false, env = { LG_CONFIG_FILE = "/x/user.yml" } })
  local env = term.opts.env.LG_CONFIG_FILE
  assert(vim.startswith(env, "/x/user.yml,"), env)
end

T["generated config is per process"] = function()
  local path = lazygit.write_config({ configure = true })
  assert(path:find("lazygit%-" .. vim.fn.getpid() .. "%-%x+%.yml$"), path)
end

T["missing lazygit is reported, not thrown"] = function()
  local notified
  local orig = vim.notify
  vim.notify = function(msg)
    notified = msg
  end
  local ok, ret = pcall(mt.lazygit.open, { cmd = "mini-term-no-lazygit" })
  vim.notify = orig
  assert(ok and ret == nil, tostring(ret))
  assert(notified and notified:find("not executable"), notified)
end

T["edit splits when no suitable window exists"] = function()
  vim.bo.buftype = "nofile"
  local filer = vim.api.nvim_get_current_buf()
  mt.lazygit.open({ cmd = fake, theme = false })
  local path = tmpfile({ "x" })
  lazygit.edit(path)
  assert(vim.api.nvim_buf_get_name(0) == path)
  assert(vim.fn.bufwinid(filer) ~= -1, "filer window should be kept")
end

T["edit splits when current buffer cannot be abandoned"] = function()
  vim.o.hidden = false
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "unsaved" })
  local modified = vim.api.nvim_get_current_buf()
  mt.lazygit.open({ cmd = fake, theme = false })
  local path = tmpfile({ "x" })
  local ok, err = pcall(lazygit.edit, path)
  vim.o.hidden = true
  assert(ok, err)
  assert(vim.api.nvim_buf_get_name(0) == path)
  assert(vim.fn.bufwinid(modified) ~= -1)
  vim.bo[modified].modified = false
end

T["remote script without line number succeeds"] = function()
  local origin = vim.api.nvim_get_current_win()
  local term = mt.lazygit.open({ cmd = fake, theme = false })
  local path = tmpfile({ "1" })
  local result
  vim.system(
    { vim.v.progpath, "--clean", "-l", lazygit.edit_script, path },
    { env = { NVIM = vim.v.servername, MINI_TERM_SERIAL = tostring(term.serial) }, text = true },
    function(r)
      result = r
    end
  )
  assert(
    vim.wait(5000, function()
      return result ~= nil
    end, 10),
    "timed out"
  )
  assert(result.code == 0, result.stderr)
  assert(not term:is_open())
  assert(vim.api.nvim_get_current_win() == origin)
  assert(vim.api.nvim_buf_get_name(0) == path)
end

T["editing the already-open modified file only moves the cursor"] = function()
  local path = tmpfile({ "a", "b", "c" })
  vim.cmd.edit(path)
  vim.api.nvim_buf_set_lines(0, 0, 1, false, { "changed" })
  mt.lazygit.open({ cmd = fake, theme = false })
  local ok, err = pcall(lazygit.edit, path, 3)
  assert(ok, err)
  assert(vim.api.nvim_buf_get_lines(0, 0, 1, false)[1] == "changed", "unsaved change kept")
  assert(vim.api.nvim_win_get_cursor(0)[1] == 3)
  vim.bo.modified = false
end

T["stale serial does not hide unrelated terminals"] = function()
  local lg = mt.lazygit.open({ cmd = fake, theme = false })
  local serial = lg.serial
  lg:close()
  local other = mt.open({ "sh", "-c", "sleep 62" })
  lazygit.edit(tmpfile({ "x" }), nil, serial)
  assert(other:is_open(), "unrelated terminal should stay open")
end

T["different configs get different files"] = function()
  local a = lazygit.write_config({ configure = true })
  local b = lazygit.write_config({ configure = false, theme = { x = { fg = "Normal" } } })
  assert(a ~= b)
  assert(vim.fn.readfile(a)[1] ~= nil)
  assert(table.concat(vim.fn.readfile(a), "\n"):find("edit:", 1, true), "first config must stay intact")
end

T["global env LG_CONFIG_FILE is preserved"] = function()
  mt.setup({ env = { LG_CONFIG_FILE = "/x/global.yml" } })
  local term = mt.lazygit.open({ cmd = fake, theme = false })
  local env = term.opts.env.LG_CONFIG_FILE
  assert(vim.startswith(env, "/x/global.yml,"), env)
end

T["winfixbuf windows are not used as edit target"] = function()
  vim.wo.winfixbuf = true
  local fixed = vim.api.nvim_get_current_win()
  mt.lazygit.open({ cmd = fake, theme = false })
  local path = tmpfile({ "x" })
  local ok, err = pcall(lazygit.edit, path)
  vim.wo[fixed].winfixbuf = false
  assert(ok, err)
  assert(vim.api.nvim_buf_get_name(0) == path)
  assert(vim.api.nvim_get_current_win() ~= fixed)
end

T["editing the already-open file reloads external changes"] = function()
  local path = tmpfile({ "one" })
  vim.cmd.edit(path)
  mt.lazygit.open({ cmd = fake, theme = false })
  vim.fn.writefile({ "one", "two" }, path)
  vim.uv.fs_utime(path, os.time() + 5, os.time() + 5)
  lazygit.edit(path, 2)
  assert(vim.api.nvim_buf_line_count(0) == 2, "buffer should be reloaded")
  assert(vim.api.nvim_win_get_cursor(0)[1] == 2)
end

T["symlink to the modified open file does not raise E37"] = function()
  local path = tmpfile({ "a" })
  local link = vim.fn.tempname()
  vim.uv.fs_symlink(path, link)
  vim.cmd.edit(path)
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "changed" })
  mt.lazygit.open({ cmd = fake, theme = false })
  vim.o.hidden = false
  local ok, err = pcall(lazygit.edit, link)
  vim.o.hidden = true
  assert(ok, err)
  vim.bo.modified = false
end

T["colorscheme change reuses the same lazygit"] = function()
  vim.api.nvim_set_hl(0, "MiniTermThemeTest", { fg = "#000001" })
  local spec = { x = { fg = "MiniTermThemeTest" } }
  local a = mt.lazygit.open({ cmd = fake, theme = spec })
  a:hide()
  vim.api.nvim_set_hl(0, "MiniTermThemeTest", { fg = "#000002" })
  local b = mt.lazygit.open({ cmd = fake, theme = spec })
  assert(a == b, "should reuse the running lazygit")
end

T["edit closes duplicated lazygit splits too"] = function()
  local term = mt.lazygit.open({ cmd = fake, theme = false, position = "bottom" })
  vim.cmd("split")
  lazygit.edit(tmpfile({ "x" }), nil, term.serial)
  assert(#vim.fn.win_findbuf(term.buf) == 0, "no window should show lazygit")
end

return T
