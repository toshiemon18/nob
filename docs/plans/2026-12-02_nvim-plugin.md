---
title: Neovim プラグイン（フェーズ 1）
slug: nvim-plugin
status: reviewing
created: 2026-12-02
updated: 2026-12-20
---

## 目的・背景

Neovim から nob を使えるようにする。dotfiles の自作プラグイン `daily_notes` を置き換え、vault のノートの作成とリンクの行き来を Neovim の中で済ませる。

これまでの計画書は「2026-10-26 の grilling（Q1〜Q25）」を参照しているが、その記録は残っていない。この計画書を、プラグインの仕様の一次資料にする。2026-12-02 と 2026-12-20 に改めて合意した内容と、計画書から読み取れる過去の決定（括弧内に出典）をまとめる。

前提（すでに main にあるもの）:
- `create` / `daily` の `--porcelain`、`config --vault`（2026-10-27_cli-for-nvim、Q4・Q10・Q15）。`--porcelain` はこの計画の中で `--print-path`（`-P`）に改めた（下の「オプション名」）
- moment 形式のテンプレートとファイル名（2026-10-27_moment、ADR 0004）
- `nob resolve`（2026-10-25_resolve）
- `/mnt/c` 越しでも `list` / `resolve` / `show` が約 0.5 秒（2026-10-26_perf）

スコープ外:
- フェーズ 2 以降（Telescope でのノート検索、プラグインとしてのパッケージ化、help）
- 既定のキーマップ
- 見出しとブロック参照へのジャンプ（resolve と同じく `#` 以降は捨てる）

## 方針

- プラグインはこのリポジトリの `lua/` に置く。CLI と同じ PR で変えられ、バージョンもずれない
- nob はサブプロセスとして呼ぶ（design.md「Neovim連携」）。呼び出しは同期（`vim.system():wait()`）
- vault の設定はプラグインに持たせない。`nob config --vault` に問い合わせる（Q6）
- リンクの解釈（ターゲットの取り出し、解決、作る場所）は CLI が持つ。プラグインの責務は、カーソル下のリンク文字列を取り出して渡すことと、結果を開くことだけ（2026-10-25_resolve のスコープ外）
- 人間向けの文言には依存しない。stdout は `--print-path` か `resolve` の行数で読み、stderr の `Error: ` / `Warning: ` は `vim.notify` に流す

## 仕様

### CLI: `nob create --link`

未解決のリンクからノートを作る口。

```
nob create --link '[[New#見出し|別名]]' [--from <path>] [--print-path]
```

- `--link` はリンク 1 つ。受け付ける形は `resolve` の `<link>` と同じ（`Links.parse`）。不正なら `Error: expected a single [[link]]: <link>` / exit 1
- タイトルはリンクのターゲット（`#` 以降と別名を除いたもの）の最後の要素。末尾の `.md` は除く（`[[New.md]]` から `New.md` を作る）
- ターゲットが既知の添付の拡張子（png、jpg、svg、pdf、mp4、canvas など、Obsidian が添付として扱うもの）で終わるときは `Error: not a note link: <link>` / exit 1。一覧は定数で明示的に持つ。それ以外の `.` は名前の一部とみなす（`[[v1.2]]` から `v1.2.md` を作る）（2026-12-20）
- 作る場所:
  - ターゲットが `/` を含む（`[[projects/New]]`）: vault 直下からのパス（`projects/New.md`）。Obsidian と同じ
  - 含まない: `--from` のノートと同じディレクトリ（design.md「新規ノート作成時の配置」）。`--from` の解釈は `resolve --from` と同じ。省けば vault 直下
- `TITLE` と `--link` はどちらか一方。`--dir` と `--link` は併用できない
- テンプレート、`--template`、`--force`、`--print-path`、すでにあるときのエラーは、`TITLE` を渡したときと同じ

### プラグイン

Neovim 0.10 以上（`vim.system` を使う）。

```lua
require("nob").setup({
  cmd = { "nob" }, -- nob の起動コマンド。bundle exec などに変えられる
})
```

| コマンド | Lua API | 振る舞い |
|---|---|---|
| `:NobDaily` | `require("nob").daily()` | `nob daily --print-path` の出力を `:edit` |
| `:NobCreate {title}` | `require("nob").create(title)` | `nob create {title} --print-path` の出力を `:edit`。vault 直下に作る |
| `:NobFollow` | `require("nob").follow()` | カーソル下のリンクへジャンプする（下） |

- 既定のキーマップは張らない。利用者が Lua API を割り当てる
- vault のルートは、要るとき（`:NobFollow` の候補を vault 相対で見せるとき）に初めて `nob config --vault` で問い合わせ、セッションの間キャッシュする。`:NobDaily` / `:NobCreate` は vault を使わないので問い合わせない（2026-12-20）。`setup` では nob を呼ばない（起動時間を増やさない）
- nob が見つからない、終了コードが 0 以外: stderr の `Error: ` の行（なければ stderr 全体）を `vim.notify` の ERROR で出す
- `Warning: ` の行は WARN で出し、処理は続ける

### `:NobFollow`

1. カーソルのある行で、カーソル位置を含む `[[...]]` か `![[...]]` を取り出す。なければ「リンクの上にカーソルがない」と通知して終わる
2. `nob resolve <link> --from <バッファのパス>` を呼ぶ。バッファに名前がなければ `--from` を省く
3. 出力の行数で分ける

| 出力 | 振る舞い |
|---|---|
| 1 行（解決） | そのパスを `:edit` |
| 2 行以上（曖昧） | `vim.ui.select` で選ばせて `:edit`。候補は vault 相対パスで見せる |
| 空（未解決） | 確認してから `nob create --link <link> --from <バッファのパス> --print-path` を呼び、出力を `:edit` |

- 確認は `vim.ui.select`（または `vim.fn.confirm`）で、既定は「作らない」
- 作るパスは見せず、「`[[New]]` のノートを作りますか」とリンクで尋ねる。作る場所は「`nob create --link`」の規則で決まり、予想できるため。CLI に `--dry-run` は足さない（2026-12-20）

### テストと CI

- テストは mini.test。子プロセスの Neovim で動かし、`:edit` や `vim.ui.select` の振る舞いを確かめる（2026-12-20）
- `mise run test:nvim` が mini.nvim を版を固定して `deps/` に git clone し（`.gitignore` に入れる）、`nvim --headless` で走らせる
- CI に Neovim のジョブを足す。Neovim を入れるアクションで stable と 0.10 の matrix を組み、`mise run test:nvim` を呼ぶ

### オプション名

- `create` / `daily` の `--porcelain` を `--print-path`（`-P`）に改める（2026-12-21）。数カ月後に CLI を見たとき、`--porcelain` では何のためのオプションか読めないため
- 他の CLI を調べた。目的で付ける（git `--porcelain`、npm `--parseable`、nmcli `--terse`）、出すものを絞る（docker `-q`、terraform `-raw`）、形式を選ぶ（`--json`、kubectl `-o name`）の三つの型があった
- `--parseable` は人間向けの出力との違いが名前に出ない。`--path-only` は「パスを出すだけで作らない」とも読める。`--output path` は出力先のファイルと読める。tmux `new-window -P` にならい、作ったうえでパスを出すと読める `--print-path` にした
- 別名として `--porcelain` は残さない。使っているのはこのプラグインだけで、バージョンも 0.0.1 のため

### バージョン

- `0.0.1` のまま。プラグインと CLI は同じリポジトリにあってずれないので、`nob version` での確認はしない。上げるのはリリースのとき（2026-12-20）

## 未決

なし

## TODO（PR の単位）

- [x] **P1**: `nob create --link`（CLI、spec、design.md、README、`generate:typesig`）
- [x] **P2**: プラグインの骨格（`lua/nob/`、`setup`、nob を呼ぶ層、vault のキャッシュ、エラーの通知）とテストの土台（mini.test、`mise run test:nvim`）、CI の Neovim ジョブ
- [x] **P3**: `:NobDaily` / `:NobCreate`
- [x] **P4**: `:NobFollow`（解決・曖昧・未解決からの作成）
- [x] **P5**: README と design.md の「Neovim連携」を、この計画の内容に合わせる
