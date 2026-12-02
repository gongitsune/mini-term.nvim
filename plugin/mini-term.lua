if vim.g.loaded_mini_term then
  return
end
vim.g.loaded_mini_term = true

vim.api.nvim_create_user_command("MiniTerm", function(args)
  local cmd = args.args ~= "" and args.args or nil
  -- 引数もカウントも無ければ nil を渡し、ターミナル内からなら自身を隠せるようにする
  local opts = args.count > 0 and { count = args.count } or (cmd and { count = 1 } or nil)
  require("mini-term").toggle(cmd, opts)
end, {
  nargs = "*",
  count = 0,
  complete = "shellcmd",
  desc = "Toggle a floating terminal (:[N]MiniTerm [cmd])",
})

vim.api.nvim_create_user_command("MiniTermLazygit", function(args)
  require("mini-term").lazygit(#args.fargs > 0 and { args = args.fargs } or nil)
end, {
  nargs = "*",
  desc = "Toggle lazygit (:MiniTermLazygit [args])",
})
