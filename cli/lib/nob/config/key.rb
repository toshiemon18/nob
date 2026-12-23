module Nob
  class Config
    # 設定ファイルの 1 つのキー。キー名、既定値、表示名を 1 か所で定義する
    Key = Data.define(:section, :name, :default) do
      def to_s
        section.nil? ? name : "[#{section}].#{name}"
      end

      # 設定ファイルを parse した Hash からこのキーの値を読む。
      # キーかセクションがなければ default を返す（空文字列はそのまま返す）。
      # 設定の値はどれも文字列なので、それ以外は InvalidValue にする
      def read(data)
        table = section.nil? ? data : data.fetch(section, {})
        raise InvalidValue, "[#{section}] must be a table in the config file" unless table.is_a?(Hash)

        value = table.fetch(name, default)
        raise InvalidValue, "#{self} must be a string in the config file" unless value.nil? || value.is_a?(String)

        value
      end
    end
  end
end
