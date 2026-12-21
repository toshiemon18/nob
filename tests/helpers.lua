local Helpers = {}

Helpers.root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")

-- プラグインを読み込める子の Neovim。vim.notify の呼び出しを _G.notifications に貯める
function Helpers.new_child()
  local child = MiniTest.new_child_neovim()

  function child.setup()
    child.restart({ "-u", Helpers.root .. "/tests/minimal_init.lua" })
    child.lua([[
      _G.notifications = {}
      vim.notify = function(msg, level)
        table.insert(_G.notifications, { msg = msg, level = level })
      end
    ]])
  end

  function child.notifications()
    return child.lua_get("_G.notifications")
  end

  return child
end

-- sh で書いた偽の nob。nob に渡す引数は script の中で "$@" として読める
function Helpers.fake_nob(script)
  return { "sh", "-c", script, "nob" }
end

-- このリポジトリの nob を、一時ディレクトリの vault で動かす。子の環境変数を書き換え、vault の絶対パスを返す
function Helpers.use_real_nob(child)
  local vault = vim.fn.tempname()
  local config_home = vim.fn.tempname()
  vim.fn.mkdir(vault, "p")
  -- macOS の一時ディレクトリは symlink（/var → /private/var）。Neovim はバッファ名で symlink をたどるので、実体のパスにそろえる
  vault = vim.uv.fs_realpath(vault)
  vim.fn.mkdir(config_home .. "/nob", "p")
  vim.fn.writefile({ string.format("vault = %q", vault) }, config_home .. "/nob/config.toml")

  child.lua(
    [[
      local root, config_home = ...
      vim.env.XDG_CONFIG_HOME = config_home
      vim.env.BUNDLE_GEMFILE = root .. "/cli/Gemfile"
      require("nob").setup({ cmd = { "bundle", "exec", root .. "/cli/exe/nob" } })
    ]],
    { Helpers.root, config_home }
  )
  return vault
end

return Helpers
