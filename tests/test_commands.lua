local helpers = dofile("tests/helpers.lua")
local eq = MiniTest.expect.equality

local child = helpers.new_child()
local vault

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child.setup()
      vault = helpers.use_real_nob(child)
    end,
    post_once = child.stop,
  },
})

local levels = { WARN = vim.log.levels.WARN, ERROR = vim.log.levels.ERROR }

local function buffer_name()
  return child.api.nvim_buf_get_name(0)
end

local function messages_at(level)
  return vim.tbl_map(
    function(n)
      return n.msg
    end,
    vim.tbl_filter(function(n)
      return n.level == level
    end, child.notifications())
  )
end

T[":NobDaily"] = MiniTest.new_set()

T[":NobDaily"]["creates today's daily note and opens it"] = function()
  child.cmd("NobDaily")

  local path = vault .. "/daily/" .. os.date("%Y-%m-%d") .. ".md"
  eq(buffer_name(), path)
  eq(vim.fn.filereadable(path), 1)
  -- テンプレートがないときの Warning は通知して、ノートは開く
  eq(#messages_at(levels.WARN), 1)
end

T[":NobDaily"]["opens the daily note that already exists"] = function()
  local path = vault .. "/daily/" .. os.date("%Y-%m-%d") .. ".md"
  vim.fn.mkdir(vault .. "/daily", "p")
  vim.fn.writefile({ "today" }, path)

  child.cmd("NobDaily")

  eq(buffer_name(), path)
  eq(child.api.nvim_buf_get_lines(0, 0, -1, false), { "today" })
end

T[":NobCreate"] = MiniTest.new_set()

T[":NobCreate"]["creates the note at the vault root and opens it, taking the whole argument as the title"] = function()
  child.cmd("NobCreate 会議 メモ")

  eq(buffer_name(), vault .. "/会議 メモ.md")
  eq(child.api.nvim_buf_get_lines(0, 0, 2, false)[2], "title: 会議 メモ")
end

T[":NobCreate"]["takes a title that looks like an option as the title"] = function()
  for _, title in ipairs({ "--force", "-t memo", "--dir=x" }) do
    child.cmd("NobCreate " .. title)

    eq(messages_at(levels.ERROR), {})
    eq(buffer_name(), vault .. "/" .. title .. ".md")
  end
end

T[":NobCreate"]["notifies the error and stays in the buffer when the note already exists"] = function()
  vim.fn.writefile({ "old" }, vault .. "/Dup.md")

  child.cmd("NobCreate Dup")

  eq(buffer_name(), "")
  eq(messages_at(levels.ERROR), { "Error: Note already exists: " .. vault .. "/Dup.md" })
  eq(vim.fn.readfile(vault .. "/Dup.md"), { "old" })
end

T[":NobCreate"]["requires a title"] = function()
  MiniTest.expect.error(function()
    child.cmd("NobCreate")
  end, "E471")

  child.lua("require('nob').create('  ')")
  eq(messages_at(levels.ERROR), { "nob: a title is required" })
end

return T
