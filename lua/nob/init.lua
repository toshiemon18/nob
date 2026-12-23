-- Neovim から nob を使うためのプラグイン。nob はサブプロセスとして呼ぶ
local cli = require("nob.cli")
local link = require("nob.link")

local M = {}

local function notify(message, level)
  vim.notify(message, level, { title = "nob" })
end

local function edit(path)
  vim.cmd.edit(vim.fn.fnameescape(path))
end

-- --print-path の出力（ノートの絶対パス 1 行）を開く
local function edit_printed_path(lines)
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
  edit_printed_path(cli.run({ "daily", "--print-path" }))
end

-- vault 直下に title のノートを作って開く
function M.create(title)
  if title == nil or vim.trim(title) == "" then
    notify("nob: a title is required", vim.log.levels.ERROR)
    return
  end
  -- "--" より後ろは、"-" で始まってもオプションではなくタイトルとして読まれる
  edit_printed_path(cli.run({ "create", "--print-path", "--", title }))
end

-- 候補を vault 相対パスで見せる
local function relative_to_vault(path)
  local vault = cli.vault()
  if vault and vim.startswith(path, vault .. "/") then
    return path:sub(#vault + 2)
  end
  return path
end

-- 曖昧なリンク: 候補から選んだノートを開く
local function choose(paths)
  vim.ui.select(paths, { prompt = "Open which note?", format_item = relative_to_vault }, function(choice)
    if choice then
      edit(choice)
    end
  end)
end

-- 未解決のリンク: 確かめてから nob create --link で作って開く。既定（最初の項目、取り消し）は作らない
local function offer_create(raw, from)
  local answers = { "No", "Yes" }
  vim.ui.select(answers, { prompt = "Create a note for " .. raw .. "?" }, function(choice)
    if choice ~= "Yes" then
      return
    end
    local args = { "create", "--link", raw, "--print-path" }
    if from ~= "" then
      vim.list_extend(args, { "--from", from })
    end
    edit_printed_path(cli.run(args))
  end)
end

-- カーソル下のリンクへジャンプする。曖昧なら選ばせ、未解決なら確かめてから作る
function M.follow()
  local col = vim.api.nvim_win_get_cursor(0)[2] + 1
  local raw = link.at(vim.api.nvim_get_current_line(), col)
  if raw == nil then
    notify("nob: the cursor is not on a [[link]]", vim.log.levels.WARN)
    return
  end

  local from = vim.api.nvim_buf_get_name(0)
  local args = { "resolve", raw }
  if from ~= "" then
    vim.list_extend(args, { "--from", from })
  end

  local paths = cli.run(args)
  if paths == nil then
    return
  elseif #paths == 1 then
    edit(paths[1])
  elseif #paths > 1 then
    choose(paths)
  else
    offer_create(raw, from)
  end
end

return M
