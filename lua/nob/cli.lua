-- nob をサブプロセスとして同期で呼ぶ層。人間向けの文言には依存せず、
-- stdout は行で返し、stderr の Error: / Warning: は vim.notify に流す
local config = require("nob.config")

local M = {}

local vault

local function notify(message, level)
  vim.notify(message, level, { title = "nob" })
end

-- stderr の Warning: を WARN で出し、Error: の行を返す
local function report_stderr(stderr)
  local errors = {}
  for _, line in ipairs(vim.split(stderr, "\n", { trimempty = true })) do
    if vim.startswith(line, "Warning: ") then
      notify(line, vim.log.levels.WARN)
    elseif vim.startswith(line, "Error: ") then
      table.insert(errors, line)
    end
  end
  return errors
end

-- nob に args を渡して呼ぶ。成功すれば stdout の行（末尾の空行は除く）を返す。
-- 起動できない、時間内に終わらない、または終了コードが 0 以外なら ERROR を通知して nil を返す
function M.run(args)
  local cmd = vim.list_extend(vim.deepcopy(config.options.cmd), args)
  local timeout = config.options.timeout
  local ok, result = pcall(function()
    return vim.system(cmd, { text = true }):wait(timeout)
  end)
  if not ok then
    notify("failed to run " .. cmd[1] .. ": " .. tostring(result), vim.log.levels.ERROR)
    return nil
  end

  -- wait は時間切れで nob を SIGKILL し、code を 124 にする。それでも終わらなければ nil を返す
  if result == nil or result.code == 124 then
    notify(cmd[1] .. " did not finish within " .. timeout .. " ms", vim.log.levels.ERROR)
    return nil
  end

  local stderr = result.stderr or ""
  local errors = report_stderr(stderr)
  if result.code ~= 0 then
    local message = #errors > 0 and table.concat(errors, "\n") or vim.trim(stderr)
    if message == "" then
      message = cmd[1] .. " exited with code " .. result.code
    end
    notify(message, vim.log.levels.ERROR)
    return nil
  end

  return vim.split(result.stdout or "", "\n", { trimempty = true })
end

-- vault のルートの絶対パス。最初の呼び出しで nob config --vault に問い合わせ、セッションの間キャッシュする
function M.vault()
  if vault == nil then
    local lines = M.run({ "config", "--vault" })
    if lines == nil then
      return nil
    end
    vault = lines[1]
  end
  return vault
end

-- vault のキャッシュを捨てる。setup で起動コマンドが変わったときに呼ぶ
function M.reset()
  vault = nil
end

return M
