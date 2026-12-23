module Nob
  # ファイル名やリンク先が同じ名前かを比べるために、表記ゆれ（Unicode の合成、大文字と小文字）を揃える
  # 結果は照合専用。表示やファイルのパスには元の名前を使う
  module NameNormalizer
    # LANG=C の ARGV（ASCII-8BIT）も UTF-8 として扱い直し、不正なバイトは置き換えてから正規化する
    # (String) -> String
    def self.normalize(name)
      name.dup.force_encoding(Encoding::UTF_8).scrub.unicode_normalize(:nfc).downcase(:fold)
    end
  end
end
