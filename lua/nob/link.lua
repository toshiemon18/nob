-- 行の中のリンクを探す。リンクの解釈（ターゲットの取り出し、解決、作る場所）は nob が持つ
local M = {}

-- nob の Nob::Links::PATTERN と同じ形。! は埋め込み
local PATTERN = "!?%[%[[^%[%]\n]+%]%]"

-- line の中で、col（1 始まりのバイト位置）を含む [[...]] か ![[...]] を、書いたとおりの文字列で返す。なければ nil
function M.at(line, col)
  local init = 1
  while true do
    local first, last = line:find(PATTERN, init)
    if first == nil or first > col then
      return nil
    end
    if col <= last then
      return line:sub(first, last)
    end
    init = last + 1
  end
end

return M
