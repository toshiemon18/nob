-- Neovim から nob を使うためのプラグイン。nob はサブプロセスとして呼ぶ
local cli = require("nob.cli")

local M = {}

local function edit(path)
  vim.cmd.edit(vim.fn.fnameescape(path))
end

-- --porcelain の出力（ノートの絶対パス 1 行）を開く
local function edit_porcelain(lines)
  if lines and lines[1] then
    edit(lines[1])
  end
end

-- setup では nob を呼ばない（起動時間を増やさない）
function M.setup(opts)
  require("nob.config").set(opts)
  cli.reset()
end

-- 今日のデイリーノートを開く。なければ nob daily が作る
function M.daily()
  edit_porcelain(cli.run({ "daily", "--porcelain" }))
end

-- vault 直下に title のノートを作って開く
function M.create(title)
  if title == nil or vim.trim(title) == "" then
    vim.notify("nob: a title is required", vim.log.levels.ERROR, { title = "nob" })
    return
  end
  edit_porcelain(cli.run({ "create", title, "--porcelain" }))
end

return M
