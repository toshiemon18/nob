-- setup で受け取った設定。vault はここに持たず、nob に問い合わせる
local M = {}

local defaults = {
  -- nob の起動コマンド。bundle exec などに変えられる
  cmd = { "nob" },
  -- nob の終了を待つ上限（ミリ秒）。待つ間は Neovim も止まる
  timeout = 10000,
}

M.options = vim.deepcopy(defaults)

function M.set(opts)
  opts = opts or {}
  if opts.cmd ~= nil and (type(opts.cmd) ~= "table" or #opts.cmd == 0) then
    error("nob: cmd must be a non-empty list, e.g. { \"nob\" }")
  end

  if opts.timeout ~= nil and (type(opts.timeout) ~= "number" or opts.timeout <= 0) then
    error("nob: timeout must be a positive number of milliseconds")
  end

  M.options = vim.tbl_extend("force", vim.deepcopy(defaults), opts)
end

return M
