--# selene: allow(incorrect_standard_library_use)
local mt = require("mini-term")

local T = {}

local function wait(fn, msg)
  assert(vim.wait(3000, fn, 10), msg or "timed out")
end

local sleep = { "sh", "-c", "sleep 60" }

T["toggle opens a float and hides it keeping the process"] = function()
  local origin = vim.api.nvim_get_current_win()
  local term = mt.toggle(sleep)
  assert(term:is_open())
  assert(vim.api.nvim_get_current_win() == term.win)
  assert(vim.api.nvim_win_get_config(term.win).relative == "editor")
  assert(term:is_running())
  local buf, job = term.buf, term.job

  mt.toggle(sleep)
  assert(not term:is_open())
  assert(vim.api.nvim_get_current_win() == origin, "focus returns to previous window")
  assert(term:is_running(), "process survives hide")

  mt.toggle(sleep)
  assert(term:is_open())
  assert(term.buf == buf and term.job == job, "same buffer and job are reused")
end

T["float title is derived from the command"] = function()
  local term = mt.open(sleep)
  local cfg = vim.api.nvim_win_get_config(term.win)
  local title = cfg.title[1][1]
  assert(title == " sh ", vim.inspect(cfg.title))
end

T["count creates separate instances"] = function()
  local a = mt.open(sleep, { count = 1 })
  local b = mt.open(sleep, { count = 2 })
  assert(a ~= b and a.buf ~= b.buf)
  assert(mt.get(sleep, { count = 2 }, false) == b)
  assert(#mt.list() == 2)
end

T["split positions"] = function()
  for pos, dir in pairs({ bottom = "below", top = "above", right = "right", left = "left" }) do
    local term = mt.open(sleep, { position = pos })
    local cfg = vim.api.nvim_win_get_config(term.win)
    assert(cfg.relative == "", pos .. " should be a split")
    assert(cfg.split == dir, pos .. ": " .. tostring(cfg.split))
    term:hide()
  end
end

T["split size respects ratio"] = function()
  local term = mt.open(sleep, { position = "bottom", split = { height = 10 } })
  assert(vim.api.nvim_win_get_height(term.win) == 10)
end

T["auto_close removes terminal when process exits"] = function()
  local term = mt.open({ "sh", "-c", "exit 0" })
  wait(function()
    return not term:buf_valid()
  end, "buffer should be deleted")
  assert(#mt.list() == 0)
end

T["auto_close = false keeps buffer after exit"] = function()
  local term = mt.open({ "sh", "-c", "exit 0" }, { auto_close = false })
  wait(function()
    return not term:is_running()
  end)
  vim.wait(50)
  assert(term:buf_valid())
end

T["hide key closes the window"] = function()
  local term = mt.open(sleep)
  vim.cmd.stopinsert()
  local map = vim.fn.maparg("q", "n", false, true)
  assert(map.buffer == 1, "q should be buffer-local")
  map.callback()
  assert(not term:is_open())
end

T["wiping the buffer unregisters the terminal"] = function()
  local term = mt.open(sleep)
  vim.api.nvim_buf_delete(term.buf, { force = true })
  assert(mt.get(sleep, {}, false) == nil)
end

T["float relayouts on VimResized"] = function()
  local term = mt.open(sleep, { float = { width = 0.5, height = 0.5, border = "none" } })
  assert(vim.api.nvim_win_get_width(term.win) == math.floor(vim.o.columns * 0.5))
  vim.o.columns = vim.o.columns - 20
  vim.api.nvim_exec_autocmds("VimResized", {})
  assert(vim.api.nvim_win_get_width(term.win) == math.floor(vim.o.columns * 0.5))
end

T[":MiniTerm command toggles with count"] = function()
  vim.cmd("2MiniTerm sleep 60")
  local term = mt.get("sleep 60", { count = 2 }, false)
  assert(term and term:is_open())
  vim.cmd("2MiniTerm sleep 60")
  assert(not term:is_open())
end

T["non-zero exit keeps the buffer for inspection"] = function()
  local term = mt.open({ "sh", "-c", "exit 3" })
  wait(function()
    return not term:is_running()
  end)
  vim.wait(50)
  assert(term:buf_valid(), "buffer should be kept on failure")
end

T["different cwd gives a different terminal"] = function()
  local a = mt.open(sleep)
  a:hide()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  vim.cmd.lcd(dir)
  local b = mt.open(sleep)
  assert(a ~= b, "should not reuse terminal from another cwd")
  assert(b.opts.cwd == vim.fs.normalize(dir), b.opts.cwd)
end

T["get(create=false) does not change options"] = function()
  local term = mt.open(sleep, { auto_close = false })
  mt.get(sleep, {}, false)
  assert(term.opts.auto_close == false)
end

T["keys are re-applied with new options"] = function()
  local term = mt.open(sleep)
  term:hide()
  mt.open(sleep, { keys = { hide = false } })
  assert(vim.fn.maparg("q", "n", false, true).buffer ~= 1, "q should be removed")
  assert(term:is_open())
end

T["failed start cleans up and can be retried"] = function()
  local cmd = { "mini-term-does-not-exist" }
  local ok = pcall(mt.open, cmd)
  assert(not ok, "should raise")
  assert(mt.get(cmd, {}, false) == nil, "should not stay registered")
  assert(#vim.api.nvim_tabpage_list_wins(0) == 1, "window should be closed")
  assert(not pcall(mt.open, cmd), "retry should raise again")
end

T["toggle() without args inside a terminal hides it"] = function()
  local term = mt.open(sleep, { count = 3 })
  mt.toggle()
  assert(not term:is_open())
end

T["child process gets MINI_TERM_SERIAL"] = function()
  local term = mt.open({ "sh", "-c", 'printf "serial=%s" "$MINI_TERM_SERIAL"; sleep 60' })
  wait(function()
    return table.concat(vim.api.nvim_buf_get_lines(term.buf, 0, -1, false)):find("serial=" .. term.serial, 1, true)
      ~= nil
  end, "serial not found in output")
end

T["relative cwd is resolved against the caller's cwd"] = function()
  local a = vim.fn.tempname()
  local b = vim.fn.tempname()
  vim.fn.mkdir(a .. "/child", "p")
  vim.fn.mkdir(b .. "/child", "p")
  vim.cmd.lcd(a)
  local ta = mt.open(sleep, { cwd = "child" })
  ta:hide()
  vim.cmd.lcd(b)
  local tb = mt.open(sleep, { cwd = "child" })
  assert(ta ~= tb)
  assert(tb.opts.cwd == vim.fn.resolve(b) .. "/child" or tb.opts.cwd == b .. "/child", tb.opts.cwd)
end

T["cwd with a literal $ is not expanded"] = function()
  local dir = vim.fn.tempname() .. "/$HOME"
  vim.fn.mkdir(dir, "p")
  local term = mt.open(sleep, { cwd = dir })
  assert(term.opts.cwd == dir, term.opts.cwd)
end

T[":MiniTerm without args inside a terminal hides it"] = function()
  local term = mt.open({ "sleep", "60" })
  vim.cmd("MiniTerm")
  assert(not term:is_open())
  assert(#mt.list() == 1, "no new shell should be opened")
end

T["toggle() in a duplicated split hides that split"] = function()
  local term = mt.open(sleep, { position = "bottom" })
  vim.cmd("split")
  local dup = vim.api.nvim_get_current_win()
  mt.toggle()
  assert(not vim.api.nvim_win_is_valid(dup), "duplicated window should be closed")
  assert(term:is_open(), "original window stays")
end

T["re-applying keys keeps user overrides"] = function()
  local term = mt.open(sleep)
  local mine = function() end
  vim.keymap.set("n", "q", mine, { buffer = term.buf })
  term:hide()
  mt.open(sleep, { keys = { hide = false } })
  assert(vim.fn.maparg("q", "n", false, true).callback == mine, "user mapping should be kept")
end

T["re-show keeps a user-overridden key with the same config"] = function()
  local term = mt.open(sleep)
  local mine = function() end
  vim.keymap.set("n", "q", mine, { buffer = term.buf })
  term:hide()
  mt.open(sleep)
  assert(vim.fn.maparg("q", "n", false, true).callback == mine, "user mapping should survive re-show")
end

T["q in a duplicated split closes that split"] = function()
  local term = mt.open(sleep, { position = "bottom" })
  vim.cmd.stopinsert()
  vim.cmd("split")
  local dup = vim.api.nvim_get_current_win()
  vim.fn.maparg("q", "n", false, true).callback()
  assert(not vim.api.nvim_win_is_valid(dup))
  assert(term:is_open())
end

return T
