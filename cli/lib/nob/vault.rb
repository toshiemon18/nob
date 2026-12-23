require "date"
require "fileutils"
require "front_matter_parser"
require "securerandom"

module Nob
  module Vault
    class InvalidPrefix < Nob::Error
    end

    class PrefixNotFound < Nob::Error
    end

    class InvalidFrontmatter < Nob::Error
    end

    class InvalidPath < Nob::Error
    end

    class InvalidEncoding < Nob::Error
    end

    class BrokenSymlink < Nob::Error
    end

    YAML_LOADER = FrontMatterParser::Loader::Yaml.new(
      allowlist_classes: [Date, Time]
    )

    # label はエラーメッセージの主語（"prefix" など）
    def self.path_for(vault, *segments, label: "path")
      relatives = segments.map(&:to_s).reject(&:empty?)
      absolute = relatives.find { |seg| File.absolute_path?(seg) }
      raise InvalidPath, "#{label} must be relative to the vault: #{absolute}" if absolute

      path = File.join(vault, *relatives)
      unless within?(File.expand_path(vault), File.expand_path(path))
        raise InvalidPath, "#{label} escapes the vault: #{File.join(*relatives)}"
      end

      path
    end

    def self.exists?(path) = File.exist?(path)

    def self.size(path) = File.size(path)

    # 書き込みの結果
    # @!attribute status      :created / :recreated
    # @!attribute path        書き込んだファイルの絶対パス
    # @!attribute backup_path 元のファイルの移動先。バックアップしなければ nil
    WriteResult = Data.define(:status, :path, :backup_path)

    # ノートを書き込む。ディレクトリがなければ作る
    # @param on_existing [Symbol] すでにファイルがあるとき
    #   :error   エラーにする
    #   :backup  元のファイルをバックアップに移してから置き換える
    #   :replace バックアップせずに上書きする
    # (String, String, on_existing: Symbol, now: Time) -> WriteResult
    def self.write(path, content, on_existing:, now:)
      unless exists?(path)
        write_file(path, content)
        return WriteResult.new(status: :created, path: path, backup_path: nil)
      end

      backup_path = nil
      case on_existing
      when :error
        raise Nob::Error, "Note already exists: #{path}"
      when :backup
        backup_path = replace_with_backup(path, content, now: now)
      when :replace
        write_file(path, content)
      else
        raise ArgumentError, "unknown on_existing: #{on_existing.inspect}"
      end

      WriteResult.new(status: :recreated, path: path, backup_path: backup_path)
    end

    def self.write_file(path, content)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, content)
    end

    # 新しい内容を書き終えてから元のファイルを動かす。書き込みに失敗しても、元のファイルは元のパスに残る
    # 一時ファイルは、rename で済むように同じディレクトリに置き、vault の走査に入らないように隠しファイルにする
    def self.replace_with_backup(path, content, now:)
      temp = File.join(File.dirname(path), ".nob-#{SecureRandom.hex(8)}.tmp")
      write_file(temp, content)
      backup_path = backup(path, now: now)
      File.rename(temp, path)
      backup_path
    ensure
      FileUtils.rm_f(temp) if temp
    end

    def self.backup(path, now:)
      timestamp = now.strftime("%Y%m%d-%H%M%S")
      ext = File.extname(path)
      base = File.basename(path, ext)
      backup_path = File.join(File.dirname(path), "#{base}.backup-#{timestamp}#{ext}")
      if File.exist?(backup_path)
        raise Nob::Error, "backup target already exists: #{backup_path}"
      end

      FileUtils.mv(path, backup_path)
      backup_path
    end

    def self.list(vault, prefix: nil)
      normalized = normalize_prefix(prefix, vault: vault)
      base = normalized ? File.join(vault, normalized) : vault
      validate_base!(base, normalized)

      relatives = glob_files("**/*.md", base: base)
      return relatives if normalized.nil?

      relatives.map { |rel| File.join(normalized, rel) }
    end

    # vault 内の全ファイル（拡張子を問わない）の vault 相対パス。隠しディレクトリは含まない
    def self.files(vault)
      glob_files("**/*", base: vault)
    end

    # pattern に当たるエントリからディレクトリを除いて並べる
    # ファイルごとに File.file? で stat すると、WSL から Windows ドライブ（9P）の vault で数秒かかる。
    # 末尾が / のパターンは readdir の d_type でディレクトリを見分けるので、その差を取る
    def self.glob_files(pattern, base:)
      dirs = Dir.glob("#{pattern}/", base: base).map { |dir| dir.chomp("/") }
      (Dir.glob(pattern, base: base) - dirs).sort
    end

    # path を vault 相対パスにする。相対パスは vault を基準にする。path は存在しなくてよい
    # 字句的に vault の外なら、vault と path の両方を realpath にしてもう一度判定する（symlink 経由の vault）
    # (String, String) -> String
    def self.relative_path(vault, path, label: "path")
      root = File.expand_path(vault)
      # 相対パスは vault と連結してから正規化する（File.expand_path(path, root) だと先頭の ~ を展開してしまう）
      absolute = File.expand_path(File.absolute_path?(path) ? path : File.join(root, path))
      return absolute.delete_prefix(root).delete_prefix(File::SEPARATOR) if within?(root, absolute)

      real_root = File.realpath(root) if File.exist?(root)
      real = realpath_existing(absolute)
      raise InvalidPath, "#{label} is outside the vault: #{path}" unless real_root && within?(real_root, real)

      real.delete_prefix(real_root).delete_prefix(File::SEPARATOR)
    end

    # path のうち実在する一番深い祖先までを realpath にし、残り（まだないファイルなど）を足す
    def self.realpath_existing(path)
      existing = path
      rest = []
      until File.exist?(existing)
        rest.unshift(File.basename(existing))
        existing = File.dirname(existing)
      end

      File.join(File.realpath(existing), *rest)
    end

    # ノート名やリンク先を照合するための鍵。NFC に正規化し、大文字と小文字を区別しない
    # LANG=C の ARGV（ASCII-8BIT）も UTF-8 として扱い直し、不正なバイトは置き換えてから正規化する
    def self.name_key(name)
      name.dup.force_encoding(Encoding::UTF_8).scrub.unicode_normalize(:nfc).downcase(:fold)
    end

    # ファイル名（拡張子を除く）が title と一致するノートの vault 相対パス
    # files（Vault.files の結果）を渡せば、vault を走査し直さずにそれを使う
    def self.find_notes(vault, title, files: nil)
      key = name_key(title)
      notes = files ? files.select { |rel| rel.end_with?(".md") } : list(vault)
      notes.select { |rel| name_key(File.basename(rel, ".md")) == key }
    end

    # ファイルを UTF-8 として読む。既定の外部エンコーディング（LANG）には左右されない。先頭の BOM は除く
    def self.read(path)
      text = File.read(path, encoding: "BOM|UTF-8")
      raise InvalidEncoding, "invalid UTF-8 in #{path}" unless text.valid_encoding?

      text
    rescue Errno::ENOENT
      # リンク切れの symlink は利用者が直すまで続く状態なので知らせる。読む前に消えたファイルは素通しする
      raise unless File.symlink?(path)

      raise BrokenSymlink, "broken symlink: #{path}"
    end

    # text を渡せば、ファイルを読み直さずにそれを解析する。path はエラーメッセージに使う
    def self.frontmatter(path, text = read(path))
      parsed = FrontMatterParser::Parser.new(:md, loader: YAML_LOADER).call(text)
      frontmatter = parsed.front_matter || {}
      unless frontmatter.is_a?(Hash)
        raise InvalidFrontmatter, "invalid YAML frontmatter in #{path}: expected key: value pairs"
      end

      {frontmatter: frontmatter, body: parsed.content}
    rescue Psych::Exception => e
      raise InvalidFrontmatter, "invalid YAML frontmatter in #{path}: #{e.message}"
    end

    def self.normalize_prefix(prefix, vault:)
      return nil if prefix.nil? || prefix.empty?

      path_for(vault, prefix, label: "prefix")
      prefix.chomp("/")
    rescue InvalidPath => e
      raise InvalidPrefix, e.message
    end

    def self.within?(root, candidate)
      return true if candidate == root

      candidate.start_with?("#{root.chomp(File::SEPARATOR)}#{File::SEPARATOR}")
    end

    def self.validate_base!(base, normalized_prefix)
      return if normalized_prefix.nil?

      unless File.exist?(base)
        raise PrefixNotFound, "prefix directory not found: #{normalized_prefix}"
      end

      unless File.directory?(base)
        raise InvalidPrefix, "prefix must be a directory: #{normalized_prefix}"
      end
    end

    private_class_method(
      :normalize_prefix,
      :validate_base!,
      :within?,
      :realpath_existing,
      :glob_files,
      :write_file,
      :replace_with_backup,
      :backup
    )
  end
end
