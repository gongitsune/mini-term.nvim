-- lazygit の編集コマンドとして `nvim --clean -l lazygit-edit.lua <file> [line]` の形で実行される。
-- 親 Neovim（$NVIM）に RPC で接続し、lazygit を隠してファイルを開かせる。
local file, line = arg[1], tonumber(arg[2])

local function fail(msg)
  -- selene: allow(incorrect_standard_library_use)
  io.stderr:write("mini-term: " .. msg .. "\n")
  os.exit(1)
end

if not file or file == "" then
  fail("no file given")
end

local addr = vim.env.NVIM
if not addr or addr == "" then
  fail("$NVIM is not set (lazygit is not running inside Neovim)")
end

-- 相対パスは lazygit の作業ディレクトリ基準で解決する
file = vim.fn.fnamemodify(file, ":p")

local mode = (addr:match("^[%w%.%-]+:%d+$") or addr:match("^%[.+%]:%d+$")) and "tcp" or "pipe"
local ok, chan = pcall(vim.fn.sockconnect, mode, addr, { rpc = true })
if not ok or chan == 0 then
  fail("could not connect to " .. addr)
end

local rpc_ok, err = pcall(
  vim.rpcrequest,
  chan,
  "nvim_exec_lua",
  "return require('mini-term.lazygit').edit(...)",
  -- nil は RPC で vim.NIL になるので、未指定は 0 で送る
  { file, line or 0, tonumber(vim.env.MINI_TERM_SERIAL) or 0 }
)
vim.fn.chanclose(chan)
if not rpc_ok then
  fail(tostring(err))
end
