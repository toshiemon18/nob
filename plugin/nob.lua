-- ユーザーコマンドだけを定義する。nob.lua の中身は、コマンドを使うまで読み込まない
if vim.g.loaded_nob then
  return
end
vim.g.loaded_nob = true

vim.api.nvim_create_user_command("NobDaily", function()
  require("nob").daily()
end, { nargs = 0, desc = "Open today's daily note, creating it with nob daily" })

-- nargs = 1 は空白を含む引数全体を 1 つとして受け取る（:NobCreate 会議 メモ）
vim.api.nvim_create_user_command("NobCreate", function(opts)
  require("nob").create(opts.args)
end, { nargs = 1, desc = "Create a note at the vault root with nob create and open it" })

vim.api.nvim_create_user_command("NobFollow", function()
  require("nob").follow()
end, { nargs = 0, desc = "Follow the [[link]] under the cursor, creating the note if it does not exist" })
