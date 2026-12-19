-- Neovim から nob を使うためのプラグイン。nob はサブプロセスとして呼ぶ
local M = {}

-- setup では nob を呼ばない（起動時間を増やさない）
function M.setup(opts)
  require("nob.config").set(opts)
  require("nob.cli").reset()
end

return M
