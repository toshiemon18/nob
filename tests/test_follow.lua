local helpers = dofile("tests/helpers.lua")
local eq = MiniTest.expect.equality

local child = helpers.new_child()
local vault

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      child.setup()
      vault = helpers.use_real_nob(child)
      -- vim.ui.select の呼び出しを _G.selections に貯め、_G.answer 番目の項目を選ぶ（nil なら取り消し）
      child.lua([[
        _G.selections = {}
        vim.ui.select = function(items, opts, on_choice)
          local format = opts.format_item or tostring
          table.insert(_G.selections, { prompt = opts.prompt, items = vim.tbl_map(format, items) })
          on_choice(items[_G.answer], _G.answer)
        end
      ]])
    end,
    post_once = child.stop,
  },
})

local levels = { WARN = vim.log.levels.WARN, ERROR = vim.log.levels.ERROR }

local function write(relative, lines)
  local path = vault .. "/" .. relative
  vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
  vim.fn.writefile(lines or {}, path)
  return path
end

-- relative のノートを開き、行 row（1 始まり）の text の位置にカーソルを置いて :NobFollow する
local function follow_from(relative, lines, row, text)
  child.cmd("edit " .. vim.fn.fnameescape(write(relative, lines)))
  local col = lines[row]:find(text, 1, true)
  child.api.nvim_win_set_cursor(0, { row, col - 1 })
  child.cmd("NobFollow")
end

local function answer(index)
  child.lua("_G.answer = ...", { index })
end

local function buffer_name()
  return child.api.nvim_buf_get_name(0)
end

local function selections()
  return child.lua_get("_G.selections")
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

T["resolved"] = MiniTest.new_set()

T["resolved"]["opens the note the link under the cursor resolves to"] = function()
  local plan = write("projects/Plan.md")

  follow_from("daily/d.md", { "see [[Plan#Goals|計画]] today" }, 1, "計画")

  eq(buffer_name(), plan)
  eq(selections(), {})
end

T["resolved"]["picks the link under the cursor, counting from ! to ]]"] = function()
  local a = write("a.md")
  local b = write("b.md")
  local line = { "[[a]] and ![[b]]" }

  follow_from("Hub.md", line, 1, "!")
  eq(buffer_name(), b)

  follow_from("Hub.md", line, 1, "]] and")
  eq(buffer_name(), a)
end

T["resolved"]["measures from the buffer, preferring the nearer note"] = function()
  write("a/Note.md")
  local near = write("b/Note.md")

  follow_from("b/Hub.md", { "[[Note]]" }, 1, "Note")

  eq(buffer_name(), near)
end

T["not on a link"] = function()
  write("a.md")
  write("b.md")

  follow_from("Hub.md", { "[[a]] between [[b]]" }, 1, "between")

  eq(buffer_name(), vault .. "/Hub.md")
  eq(messages_at(levels.WARN), { "nob: the cursor is not on a [[link]]" })
end

T["ambiguous"] = MiniTest.new_set()

T["ambiguous"]["lets the user choose among vault-relative candidates and opens the choice"] = function()
  write("a/Note.md")
  local b = write("b/Note.md")
  answer(2)

  follow_from("Hub.md", { "[[Note]]" }, 1, "Note")

  eq(selections()[1].items, { "a/Note.md", "b/Note.md" })
  eq(buffer_name(), b)
end

T["ambiguous"]["stays in the buffer when the choice is cancelled"] = function()
  write("a/Note.md")
  write("b/Note.md")

  follow_from("Hub.md", { "[[Note]]" }, 1, "Note")

  eq(buffer_name(), vault .. "/Hub.md")
end

T["unresolved"] = MiniTest.new_set()

T["unresolved"]["asks with the link, defaulting to no, and creates the note next to the buffer on yes"] = function()
  answer(2)

  follow_from("daily/d.md", { "todo [[New#見出し|別名]]" }, 1, "New")

  eq(selections(), { { prompt = "Create a note for [[New#見出し|別名]]?", items = { "No", "Yes" } } })
  local path = vault .. "/daily/New.md"
  eq(buffer_name(), path)
  eq(vim.fn.filereadable(path), 1)
end

T["unresolved"]["does not create the note on no or cancel"] = function()
  for _, index in ipairs({ 1, vim.NIL }) do
    answer(index)

    follow_from("daily/d.md", { "[[New]]" }, 1, "New")

    eq(buffer_name(), vault .. "/daily/d.md")
    eq(vim.fn.filereadable(vault .. "/daily/New.md"), 0)
  end
end

T["unresolved"]["notifies the error from nob for a link to an attachment"] = function()
  answer(2)

  follow_from("Hub.md", { "![[diagram.png]]" }, 1, "diagram")

  eq(buffer_name(), vault .. "/Hub.md")
  eq(messages_at(levels.ERROR), { "Error: not a note link: ![[diagram.png]]" })
end

T["unnamed buffer"] = MiniTest.new_set()

T["unnamed buffer"]["resolves and creates from the vault root"] = function()
  local plan = write("projects/Plan.md")
  child.api.nvim_buf_set_lines(0, 0, -1, false, { "[[Plan]] [[New]]" })

  child.api.nvim_win_set_cursor(0, { 1, 2 })
  child.cmd("NobFollow")
  eq(buffer_name(), plan)

  child.cmd("enew")
  child.api.nvim_buf_set_lines(0, 0, -1, false, { "[[New]]" })
  answer(2)
  child.cmd("NobFollow")
  eq(buffer_name(), vault .. "/New.md")
end

return T
