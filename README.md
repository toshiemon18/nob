# nob

Obsidian の vault をそのまま管理対象にして、CLI と Neovim からノートを操作するためのツールです。ノートは素の Markdown ファイルで、メタデータは YAML frontmatter で持ちます。

設計の詳細は [docs/design.md](docs/design.md) を参照してください。

リポジトリは CLI（`cli/` の下の gem）と Neovim プラグイン（ルートの `lua/` と `plugin/`）に分かれています。プラグインは CLI をサブプロセスとして呼びます。

## 必要なもの

- Ruby 4.0 以上（バージョンは `.ruby-version` を参照）
- Bundler
- Neovim 0.10 以上（プラグインを使う場合）
- [mise](https://mise.jdx.dev/)（開発する場合）

## インストール

Neovim から使うなら、下の「Neovim」の lazy.nvim の設定だけで CLI もインストールされます。ここでは CLI だけを入れる手順を書きます。

```sh
git clone https://github.com/toshiemon18/nob.git
cd nob/cli
bundle install
bundle exec exe/nob version
```

普段使うときは gem としてインストールし、`bundle exec` を付けずに `nob` を起動してください。`bundle exec` は起動に 100 ms ほど上乗せします。Neovim から呼ぶときには、この差が効いてきます。

```sh
bundle exec rake install   # cli/ で実行する
nob version
```

ソースを更新したら、もう一度 `bundle exec rake install` を実行してください。lazy.nvim で入れた場合は、プラグインの更新のたびに `build` がこれを行います。

## 設定

設定ファイルは `$XDG_CONFIG_HOME/nob/config.toml` です（`XDG_CONFIG_HOME` が未設定なら `~/.config/nob/config.toml`）。初回実行時に雛形が作られるので、`nob config -e` で開いて `vault` を設定してください。

```toml
# vault のルート（必須）
vault = "~/Documents/MyVault"

[dailyNote]
basePath = "daily/"              # vault 相対。省略時は "daily/"
fileNameFormat = "%Y-%m-%d"      # strftime か moment（"YYYY/MM/YYYY-MM-DD" など）。省略時は "%Y-%m-%d"
template = "templates/daily.md"  # vault 相対。省略時は空ファイルを作る

[note]
template = "templates/note.md"   # nob create 用。vault 相対。省略時は title / date の frontmatter を書く
```

テンプレートのパスは vault 相対で書きます（`--template` も同じ）。絶対パスや vault の外を指すパスはエラーになります。テンプレートの変数はエスケープされないので、frontmatter の中では `title: "{{title}}"` のようにクォートしてください。

テンプレートでは `{{title}}` `{{date}}` `{{date:%Y/%m/%d}}` `{{time}}` `{{id}}` などの変数を使えます。一覧は [docs/design.md](docs/design.md) の「テンプレート」を参照してください。

日時の書式は strftime（`%Y-%m-%d`）と moment（`YYYY-MM-DD`）のどちらでも書けます。`%` を含めば strftime として読みます。Obsidian のデイリーノート機能と同じテンプレートや fileNameFormat をそのまま使えます。moment で使えるのは `YYYY` `YY` `MM` `M` `DD` `D` `HH` `H` `mm` `ss` と `[...]` だけで、それ以外のトークン（`dddd` など）はエラーになります。

## コマンド

| コマンド | 説明 |
|----------|------|
| `nob create TITLE [--dir DIR] [--force] [--template PATH] [--print-path]` | ノートを作る。`--force` は既存ファイルをバックアップしてから作り直す。`--template`（`-t`）はその回だけ使うテンプレート |
| `nob create --link LINK [--from PATH] [--print-path]` | 未解決のリンクの先にノートを作る。`/` を含まないリンクは `--from` のノートと同じディレクトリに、含むリンクは vault 直下からのパスに作る。画像などの添付を指すリンクはエラーになる |
| `nob list [--prefix PATH]` | vault 内のノートを vault 相対パスで 1 行ずつ出力する |
| `nob show TITLE` | ノートのパス、サイズ、文字数、frontmatter、リンクとその解決先を表示する。TITLE は大文字と小文字を区別しない |
| `nob links --unresolved` | vault 全体で、解決できないリンクと曖昧なリンクを `path:line: [[link]]` の形で出力する |
| `nob resolve LINK [--from PATH]` | リンク 1 つを解決先の絶対パスにして出力する。曖昧なら候補を 1 行に 1 件、未解決なら何も出さない（いずれも exit 0） |
| `nob daily [--force] [--print-path]` | 今日のデイリーノートを作る。中身のあるノートがすでにあれば、そのままにする |
| `nob config -e \| --path \| --show \| --vault` | 設定ファイルを編集・パス表示・内容表示する。`--vault` は vault の絶対パスを出力する |
| `nob version` | バージョンを表示する |

`create` と `daily` は、`--print-path`（`-P`）を付けると、いつもどおりノートを作ったうえで、`Created: ...` などの文言の代わりにノートの絶対パスだけを 1 行出力します。作ったノートを開くスクリプト（Neovim プラグインなど）から呼ぶときに使います。

書き込み先は vault 内に限られます。vault の外を指すパスや絶対パスを渡すと、`Error:` を出して終了コード 1 で終わります。

## Neovim

このリポジトリはそのまま Neovim のプラグインとして読み込めます（Neovim 0.10 以上）。nob はサブプロセスとして呼びます。vault は `nob config --vault` から読むので、プラグインの側では設定しません。

lazy.nvim の `build` で、プラグインと同じ checkout から CLI の gem をインストールします。プラグインを入れたり更新したりするたびに CLI も入れ直されるので、両者のバージョンがずれません。Neovim を起動したシェルで Ruby と Bundler が使え、gem の実行ファイルの置き場所が `PATH` に入っている必要があります。

```lua
-- lazy.nvim の例
{
  "toshiemon18/nob",
  build = "cd cli && bundle install && bundle exec rake install",
  cmd = { "NobDaily", "NobCreate", "NobFollow" },
  opts = {
    cmd = { "nob" }, -- nob の起動コマンド。gem にせず使うなら { "bundle", "exec", "/path/to/nob/cli/exe/nob" } など
    timeout = 10000, -- nob の終了を待つ上限（ミリ秒）
  },
}
```

| コマンド | Lua API | 説明 |
|---|---|---|
| `:NobDaily` | `require("nob").daily()` | 今日のデイリーノートを開く。なければ作る |
| `:NobCreate {title}` | `require("nob").create(title)` | vault 直下にノートを作って開く。空白を含むタイトルもそのまま渡せる |
| `:NobFollow` | `require("nob").follow()` | カーソル下の `[[link]]` へジャンプする。候補が複数なら選ばせ、未解決なら確かめてからリンクを書いたノートの隣に作る |

既定のキーマップは張りません。必要なら自分で割り当ててください。

```lua
vim.keymap.set("n", "<leader>nd", require("nob").daily, { desc = "nob: daily note" })
vim.keymap.set("n", "<leader>nf", require("nob").follow, { desc = "nob: follow link" })
```

nob のエラー（`Error: `）と警告（`Warning: `）は `vim.notify` で出します。

コマンドの引数、Lua API、キーマップの例は `:help nob` で読めます（[doc/nob.txt](doc/nob.txt)）。lazy.nvim はヘルプのタグを自動で作ります。ほかのプラグインマネージャーでは `:helptags ALL` を実行してください。

## 開発

タスクは [mise](https://mise.jdx.dev/) で定義しています。初回は `mise trust` でこのリポジトリの `mise.toml` を信頼してください。

```sh
mise run test              # RSpec
mise run lint              # rubyfmt --check
mise run fix               # rubyfmt で整形
mise run generate:typesig  # typeprof で cli/sig/ を再生成
mise run test:nvim         # Neovim プラグインのテスト（mini.test）
```

- CLI のタスク（`test` / `lint` / `fix` / `generate:typesig`）はルートから呼べて、`cli/` の中で動きます。
- フォーマッタは rubyfmt です。CI でも `rubyfmt --check` を実行します。
- `cli/sig/` の RBS は typeprof の生成物です。手で編集せず、`generate:typesig` で作り直してください。型検査（steep など）はまだ導入していません。
- `test:nvim` は初回に mini.nvim を `deps/` へ取ってきて、`nvim --headless` で `tests/` を走らせます。Neovim 0.10 以上と、`cli/` での `bundle install` が要ります（テストの一部はこのリポジトリの nob を動かします）。
- 機能単位の開発記録は `docs/plans/`、設計判断は `docs/adr/` にあります。

## ライセンス

[MIT License](LICENSE.txt)
