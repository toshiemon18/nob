local helpers = dofile("tests/helpers.lua")
local fake_nob = helpers.fake_nob
local eq = MiniTest.expect.equality

local child = helpers.new_child()

local T = MiniTest.new_set({
  hooks = {
    pre_case = child.setup,
    post_once = child.stop,
  },
})

local function setup_cmd(cmd)
  child.lua("require('nob').setup({ cmd = ... })", { cmd })
end

local function run(args)
  return child.lua_get("require('nob.cli').run(...)", { args })
end

local levels = { WARN = vim.log.levels.WARN, ERROR = vim.log.levels.ERROR }

T["setup"] = MiniTest.new_set()

T["setup"]["does not run nob"] = function()
  local marker = vim.fn.tempname()
  setup_cmd(fake_nob("touch " .. marker))

  eq(vim.fn.filereadable(marker), 0)
end

T["setup"]["rejects a cmd that is not a non-empty list"] = function()
  for _, cmd in ipairs({ "nob", {} }) do
    local ok = child.lua_get("pcall(require('nob').setup, { cmd = ... })", { cmd })
    eq(ok, false)
  end
end

T["setup"]["rejects a timeout that is not a positive number"] = function()
  for _, timeout in ipairs({ "1000", 0, -1 }) do
    local ok = child.lua_get("pcall(require('nob').setup, { timeout = ... })", { timeout })
    eq(ok, false)
  end
end

T["run"] = MiniTest.new_set()

T["run"]["passes the arguments and returns the lines of stdout"] = function()
  setup_cmd(fake_nob([[printf '%s\n' "$@"]]))

  eq(run({ "create", "New", "--print-path" }), { "create", "New", "--print-path" })
  eq(child.notifications(), {})
end

T["run"]["notifies Warning: lines as WARN and still returns stdout"] = function()
  setup_cmd(fake_nob([[echo 'Warning: unknown config key x' >&2; echo /vault/New.md]]))

  eq(run({ "daily" }), { "/vault/New.md" })
  eq(child.notifications(), { { msg = "Warning: unknown config key x", level = levels.WARN } })
end

T["run"]["notifies only the Error: lines as ERROR and returns nil when nob fails"] = function()
  setup_cmd(fake_nob([[echo 'Warning: w' >&2; echo 'Error: Note already exists: /vault/New.md' >&2; echo noise >&2; exit 1]]))

  eq(run({ "create", "New" }), vim.NIL)
  eq(child.notifications(), {
    { msg = "Warning: w", level = levels.WARN },
    { msg = "Error: Note already exists: /vault/New.md", level = levels.ERROR },
  })
end

T["run"]["notifies the whole stderr when nob fails without an Error: line"] = function()
  setup_cmd(fake_nob([[echo 'something broke' >&2; echo 'at line 1' >&2; exit 2]]))

  eq(run({ "daily" }), vim.NIL)
  eq(child.notifications(), { { msg = "something broke\nat line 1", level = levels.ERROR } })
end

T["run"]["notifies the exit code when nob fails silently"] = function()
  setup_cmd(fake_nob("exit 3"))

  eq(run({ "daily" }), vim.NIL)
  eq(child.notifications(), { { msg = "sh exited with code 3", level = levels.ERROR } })
end

T["run"]["stops nob and notifies an ERROR when it does not finish within the timeout"] = function()
  child.lua("require('nob').setup({ cmd = ..., timeout = 100 })", { fake_nob("exec sleep 30") })

  local start = vim.uv.hrtime()
  eq(run({ "daily" }), vim.NIL)
  eq((vim.uv.hrtime() - start) / 1e9 < 10, true)
  eq(child.notifications(), { { msg = "sh did not finish within 100 ms", level = levels.ERROR } })
end

T["run"]["notifies an ERROR when nob cannot be started"] = function()
  setup_cmd({ "nob-command-that-does-not-exist" })

  eq(run({ "daily" }), vim.NIL)
  local notifications = child.notifications()
  eq(#notifications, 1)
  eq(notifications[1].level, levels.ERROR)
  MiniTest.expect.no_equality(notifications[1].msg:find("nob-command-that-does-not-exist", 1, true), nil)
end

T["vault"] = MiniTest.new_set()

T["vault"]["asks nob config --vault once and caches the answer"] = function()
  local count = vim.fn.tempname()
  setup_cmd(fake_nob(string.format([[echo "$*" >> %s; echo /vault]], count)))

  eq(child.lua_get("require('nob.cli').vault()"), "/vault")
  eq(child.lua_get("require('nob.cli').vault()"), "/vault")
  eq(vim.fn.readfile(count), { "config --vault" })
end

T["vault"]["asks again after setup"] = function()
  setup_cmd(fake_nob("echo /first"))
  eq(child.lua_get("require('nob.cli').vault()"), "/first")

  setup_cmd(fake_nob("echo /second"))
  eq(child.lua_get("require('nob.cli').vault()"), "/second")
end

T["vault"]["does not cache a failure"] = function()
  local flag = vim.fn.tempname()
  setup_cmd(fake_nob(string.format([[[ -e %s ] || { touch %s; echo 'Error: vault is not set' >&2; exit 1; }; echo /vault]], flag, flag)))

  eq(child.lua_get("require('nob.cli').vault()"), vim.NIL)
  eq(child.lua_get("require('nob.cli').vault()"), "/vault")
end

T["vault"]["returns the vault of the real nob"] = function()
  local vault = helpers.use_real_nob(child)

  -- 失敗したときに nob のエラーが見えるよう、通知もいっしょに比べる
  local got = child.lua_get("require('nob.cli').vault()")
  eq({ vault = got, notifications = child.notifications() }, { vault = vault, notifications = {} })
end

return T
