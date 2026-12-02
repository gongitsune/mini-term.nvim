-- 使い方: nvim --headless --clean -l tests/run.lua [pattern]
-- tests/*_spec.lua を読み込み、各ファイルが返す { [name] = fn } を順に実行する。
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.rtp:prepend(root)
vim.cmd("runtime plugin/mini-term.lua")
if vim.v.servername == "" then
  vim.fn.serverstart()
end

local filter = arg[1]
local failed, passed = 0, 0

local function reset()
  for _, term in ipairs(require("mini-term").list()) do
    term:close()
  end
  vim.cmd("silent! only | silent! tabonly | enew!")
  require("mini-term").setup({})
end

for _, file in ipairs(vim.fn.glob(root .. "/tests/*_spec.lua", false, true)) do
  local specs = dofile(file)
  local names = vim.tbl_keys(specs)
  table.sort(names)
  for _, name in ipairs(names) do
    local full = vim.fn.fnamemodify(file, ":t:r") .. " :: " .. name
    if not filter or full:find(filter, 1, true) then
      reset()
      local ok, err = xpcall(specs[name], debug.traceback)
      if ok then
        passed = passed + 1
        print("ok   " .. full)
      else
        failed = failed + 1
        print("FAIL " .. full .. "\n" .. err)
      end
    end
  end
end

reset()
print(("\n%d passed, %d failed"):format(passed, failed))
vim.cmd("doautocmd VimLeavePre")
os.exit(failed == 0 and 0 or 1)
