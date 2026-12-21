require "front_matter_parser"

module Nob
  module Links
    # 本文中の 1 つのリンク
    # @!attribute raw    本文に書いたとおりの文字列（"![[Plan|計画]]"）
    # @!attribute target リンク先の名前（"|" と "#" より前）
    # @!attribute line   ファイル先頭からの行番号
    Link = Data.define(:raw, :target, :line)

    # リンク先の解決結果
    # @!attribute status :resolved / :unresolved / :ambiguous
    # @!attribute paths  解決したパス（:ambiguous なら候補すべて）。vault 相対
    Resolution = Data.define(:status, :paths)

    PATTERN = /!?\[\[([^\[\]\n]+)\]\]/
    FENCE = /\A {0,3}(`{3,}|~{3,})/
    FRONTMATTER = FrontMatterParser::SyntaxParser::Md.new
    INLINE_CODE = /(?<!`)(`+)(?!`).+?(?<!`)\1(?!`)/
    # Obsidian が添付として扱う拡張子。リンク先がこれで終われば、ノートではなく添付を指している
    ATTACHMENT_EXTENSIONS = %w[
      avif
      bmp
      gif
      jpeg
      jpg
      png
      svg
      webp
      flac
      m4a
      mp3
      ogg
      wav
      webm
      3gp
      mkv
      mov
      mp4
      ogv
      pdf
      canvas
      base
    ]
      .freeze

    # ノートの全文からリンクを取り出す。名前が空のリンク（[[#見出し]] など）は除く。
    # frontmatter、フェンスで囲んだコードブロック、インラインコードの中は無視する
    # (String) -> Array[Link]
    def self.extract(text)
      lines = text.lines
      fence = nil
      lines.each_with_index.drop(body_start(text)).flat_map do |line, index|
        if fence
          fence = nil if line.match?(/\A {0,3}#{Regexp.escape(fence[0])}{#{fence.length},}\s*\z/)
          next []
        end

        # バッククォートのフェンスは、後ろにバッククォートを書けない（書けば同じ行で閉じるインラインコード）
        if (opening = line[FENCE, 1]) && !(opening.start_with?("`") && line.sub(FENCE, "").include?("`"))
          fence = opening
          next []
        end

        links_in(line.gsub(INLINE_CODE, ""), index + 1)
      end
    end

    # text がちょうど 1 つのリンク（前後の空白は除く）なら、その Link を返す。それ以外は nil
    # (String) -> Link?
    def self.parse(text)
      stripped = text.strip
      links = extract(stripped)
      links.first if links.size == 1 && links.first.raw == stripped
    end

    # リンク先（Link#target）が添付を指しているか。拡張子の大文字と小文字は区別しない
    # (String) -> bool
    def self.attachment?(target)
      ATTACHMENT_EXTENSIONS.include?(File.extname(target).delete_prefix(".").downcase)
    end

    # リンク先にノートを作るときの vault 相対パス。末尾の .md は付け直す
    # / を含むリンクは vault 直下からのパス、含まないリンクは from のノートと同じディレクトリに置く
    # @param target [String] リンク先の名前（Link#target）
    # @param from [String] リンクを書いたノートの vault 相対パス（vault 直下なら "."）
    # (String, from: String) -> String
    def self.note_path(target, from:)
      name = "#{target.delete_suffix(".md")}.md"
      return name if target.include?("/")

      dir = File.dirname(from)
      dir == "." ? name : File.join(dir, name)
    end

    # 本文が始まる行の index。nob show と同じく front_matter_parser の判定で frontmatter を見つける
    def self.body_start(text)
      match = FRONTMATTER.call(text)
      match ? text[0...match.begin(:content)].count("\n") : 0
    end

    def self.links_in(line, number)
      line.to_enum(:scan, PATTERN).filter_map do
        match = Regexp.last_match
        # 表の中では Obsidian が別名の区切りを \| と書く
        target = match[1].split(/\\?\||#/, 2).first.to_s.strip
        Link.new(raw: match[0], target: target, line: number) unless target.empty?
      end
    end

    private_class_method :body_start, :links_in
  end
end
