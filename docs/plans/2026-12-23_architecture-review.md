---
title: アーキテクチャレビューと修正方針
slug: architecture-review
status: done
created: 2026-12-23
updated: 2026-12-23
---

## 目的・背景

フェーズ 2（Telescope 連携）に入る前に、CLI と Neovim プラグインの構造を見直した。この文書には、レビューの結果と、指摘ごとの修正方針を残す。修正は指摘ごとに別の PR にする。

- 対象: `ca41e00` の `cli/lib/`、`lua/`、`plugin/`、`docs/`。`origin/main`（`be945a1`）でも対象のコードは同じ
- 確かめ方: コードと ADR を読み、疑わしい箇所は一時 vault で動かして再現した。「再現」と書いたものは実際に確かめている
- レビュー時点のテスト: RSpec 328 件、mini.test 27 件がすべて成功

## 結論

骨格は健全で、作り直しは要らない。直すべき点は大きく 2 つある。

1. ファイルを読む境界の扱いが不揃いで、利用者が直せる誤りでもスタックトレースが出る
2. ノートを書き込む手順が `cli.rb` の `create` と `daily` に重複し、`--force` が途中の失敗に弱い

### 維持する設計

- リンクの解釈は CLI だけが持ち、プラグインは文字列を渡して結果を開くだけ。`--print-path` と行数による取り決めも保つ
- `Links::Resolver` はファイルの一覧だけを受け取り、ファイルシステムに触れない
- 設定キーは `Config::Keys`、日時の書式は `TimeFormat` にまとまっている
- テンプレートの展開に成功するまで、既存のファイルに触れない

## 指摘と修正方針

### R1. 読み込みの境界が不揃い（優先度: 高、再現）

ADR 0002 は「ユーザーが直せるエラーはラップする」と決めているが、次の入力ではスタックトレースが出る。

| 入力 | 今の結果 |
|---|---|
| `config.toml` の構文エラー、キーの重複 | `TomlRB::Error` の派生 |
| `note = 1`（セクションが表でない） | `TypeError` |
| frontmatter が配列や文字列 | `NoMethodError` |
| frontmatter に YAML のエイリアスや許可しないタグ | `Psych::AliasesNotEnabled` / `Psych::DisallowedClass` |
| リンク先のない `.md` の symlink がある vault で `links --unresolved` | `Errno::ENOENT` で全体が止まる |
| `LC_ALL=C` で日本語を含むテンプレート | `ArgumentError` |

方針:

- `Config.load` は `TomlRB::Error` をラップし、config のパスを付ける
- `Config::Key#read` は、セクションが表でない、値が文字列でないときにエラーにする。読むときに検査するので、そのコマンドが使わないキーの誤りでは止まらない
  - design.md の「値の型は検査しない」を改める。`basePath = 1` のような値は、今までは文字列に変換して使っていたが、エラーになる
- `Vault.frontmatter` は `Psych::Exception` をラップし、結果がマッピングでなければ `InvalidFrontmatter` にする。YAML のエイリアスは今までどおり受け付けない
- `Vault.read` は、リンク先のない symlink を `Vault::BrokenSymlink` にする。`links` は警告して飛ばし、`show` は `Error: ` で終わる
  - 2026-10-26_review-leftovers では「走査中に読めないノートは `Errno` のまま出す」とした。リンク切れの symlink は一時的な競合ではなく、利用者が直すまで続く状態なので、これだけを例外にする。権限不足と、走査中に消えたファイルは今までどおり素通しする
- テンプレートも `Vault.read` で読み、UTF-8 と BOM の扱いをノートと揃える

### R2. `:NobCreate` のタイトルがオプションとして解釈される（優先度: 中、再現）

`:NobCreate --force` は `nob create --force --print-path` になり、タイトルなしのエラーになる。

方針: Lua から `create --print-path -- {title}` の順で渡す。CLI は変えない。

### R3. 書き込みの手順が重複し、`--force` が失敗に弱い（優先度: 高、再現）

`create` と `daily` が、存在の確認、バックアップ、書き込み、結果の組み立てを別々に持つ。どちらも「バックアップへ移動 → 書き込み」の順なので、書き込みに失敗すると（`ENOSPC` で再現）元のパスからノートが消え、バックアップの場所も表示されない。内容はバックアップに残る。

方針: 書き込みの手順を `Nob::Vault.write` にまとめる。

```ruby
Nob::Vault.write(path, content, on_existing: :error | :backup | :replace, now:)
# => WriteResult(status: :created | :recreated, path:, backup_path:)
```

- `:backup` は、同じディレクトリの一時ファイルに書き終えてから、元のノートをバックアップに移し、一時ファイルを rename する。一時ファイルは隠しファイルにして、vault の走査に入らないようにする
- バックアップと rename の間に強制終了すると、元のパスにノートがない状態は残りうる。rename だけなので幅はごく短く、内容は両方のファイルに残る
- 「中身があれば触らない」（`daily`）とテンプレートの選び方は、コマンドごとに違うので CLI に残す
- `:replace`（0 バイトのデイリーノート）は失う内容がないので、今までどおり直接書く。symlink もそのまま保つ
- コマンドごとのクラスには分けない。今の規模では層が増えるだけになる
- 単純な書き込みと `backup` は private にし、書き込み口を `Vault.write` だけにする
- 置き場所の検討（#37 のレビュー）
  - 最初は `Nob::NoteWriter` に分けた。しかし `Vault.write` と `Vault.backup` が公開のまま残り、安全な手順を通らずに書き込めるので、`Vault` に統合した
  - `Vault::Writer` や `NoteReader` には分けない。書き込みは private メソッド数個に収まり、読み込みは数行しかない。入口が `Vault.write` なら、あとから切り出しても呼び出し側は変わらない
  - 分割を考え直す目安: 書き込みの方式が増える（追記、frontmatter の部分更新など）、または `Vault` の一部だけを直す変更のたびに無関係な箇所まで読む必要が出る

### R4. タイトルの決め方が入口で違う（優先度: 中、再現）

`create "projects/New"` の `{{title}}` は `projects/New` だが、`create --link '[[projects/New]]'` では `New` になる。`daily` もファイル名だけを使う。

方針: `create TITLE` でも最後の要素をタイトルにする。作る場所は変えない。生成される frontmatter が変わるので、design.md に書く。

### R5. `/` を含むリンクの解決が全件走査になる（優先度: 低、計測）

1 万ファイル、1,000 リンクの合成データで、`/` を含むリンクは 3.2 秒、含まないリンクは 0.006 秒。実際の vault（約 460 件）では問題になっていない。

方針: リンク先の最後の要素で既存の索引を引き、その候補だけをパスの末尾と照合する。解決の結果は変えない。旧実装と結果が一致することをランダムな入力で確かめる。

### R6. プラグインの呼び出しにタイムアウトがない（優先度: 低）

`vim.system():wait()` は無期限に待つ。Windows ドライブ（9P）が応答しなくなると、Neovim も固まる。

方針: `setup` に `timeout`（ミリ秒、既定 10000）を足し、超えたら nob を止めて ERROR を通知する。通常の呼び出しは約 0.5 秒なので、既定値は十分に長く取る。非同期化はしない。

### R7. design.md が実装とずれている（優先度: 低）

構成図に `links.rb` と `links/`、`doc/` がない。未実装の TUI が現行の仕様のように書かれている。

方針: 構成図を合わせ、TUI は未実装と明記する。

### RBS をやめる（2026-12-23 に決定）

`cli/sig/` は typeprof で生成していたが、`untyped` が多く、型検査にも使っていなかった。一方で、`lib/` を変えるたびに作り直す手間がかかり、typeprof が 0.31.1 から 0.33.2 に上がると出力の形式が変わって全ファイルに差分が出る。得るものが手間に見合わないので、型検査は導入せず、`cli/sig/`、`generate:typesig`、typeprof への依存を消す。

メソッドの型は、今までどおり必要なところにコメントで書く（`# (String) -> String`）。型検査を入れたくなったら、そのときに道具から選び直す。

## PR の単位

どれも `origin/main` から切り、独立してマージできるようにする。

| 指摘 | ブランチ | PR |
|---|---|---|
| R1 | `fix/read-boundary` | #35 |
| R2 | `fix/nvim-create-title` | #36 |
| R3 | `refactor/note-writer` | #37 |
| R4 | `fix/create-title-basename` | #38 |
| R5 | `perf/path-link-index` | #39 |
| R6 | `feature/nvim-timeout` | #40 |
| R7 | `docs/design-sync` | #41 |
| `Links` から `Vault` への依存をなくす（R3 の議論から） | `refactor/name-normalizer` | #43 |
| RBS をやめる | `chore/drop-rbs` | #44 |

R1〜R7 と #43 は 2026-12-23 にすべてマージした。

#43 では、名前の照合用の正規化（`Vault.name_key`）を `Nob::NameNormalizer` に切り出した。`Links::Resolver` はファイルシステムに触れない設計なのに、このためだけに `Vault` に依存していた。

## 確認したこと

- R1、R2、R4: 追加したテストが、変更前のコードで失敗する
- R3: 書き込みの失敗とバックアップの衝突で、元のノートが残り、一時ファイルが残らない
- R5: 約 87 万件のランダムな入力で旧実装と結果が一致する。1 万ファイル、1,000 リンクで 3.2 秒 → 0.011 秒
- R3 を `Vault.write` に統合する前の時点で、7 つのブランチをすべてマージした状態で競合がなく、RSpec 348 件と mini.test 30 件が成功する
