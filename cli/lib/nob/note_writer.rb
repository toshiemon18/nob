require "fileutils"
require "securerandom"

module Nob
  # ノートをファイルに書き込む。すでにファイルがあるときの扱いと、バックアップの手順を持つ
  module NoteWriter
    # @!attribute status      :created / :recreated
    # @!attribute path        書き込んだノートの絶対パス
    # @!attribute backup_path 元のノートの移動先。バックアップしなければ nil
    Result = Data.define(:status, :path, :backup_path)

    # @param on_existing [Symbol] すでにファイルがあるとき
    #   :error   エラーにする
    #   :backup  元のノートをバックアップに移してから置き換える
    #   :replace バックアップせずに上書きする
    # (String, String, on_existing: Symbol, now: Time) -> Result
    def self.write(path, content, on_existing:, now:)
      unless Nob::Vault.exists?(path)
        Nob::Vault.write(path, content)
        return Result.new(status: :created, path: path, backup_path: nil)
      end

      backup_path = nil
      case on_existing
      when :error
        raise Nob::Error, "Note already exists: #{path}"
      when :backup
        backup_path = replace_with_backup(path, content, now: now)
      when :replace
        Nob::Vault.write(path, content)
      else
        raise ArgumentError, "unknown on_existing: #{on_existing.inspect}"
      end

      Result.new(status: :recreated, path: path, backup_path: backup_path)
    end

    # 新しい内容を書き終えてから元のノートを動かす。書き込みに失敗しても、元のノートは元のパスに残る
    # 一時ファイルは、rename で済むように同じディレクトリに置き、vault の走査に入らないように隠しファイルにする
    def self.replace_with_backup(path, content, now:)
      temp = File.join(File.dirname(path), ".nob-#{SecureRandom.hex(8)}.tmp")
      Nob::Vault.write(temp, content)
      backup_path = Nob::Vault.backup(path, now: now)
      File.rename(temp, path)
      backup_path
    ensure
      FileUtils.rm_f(temp) if temp
    end

    private_class_method :replace_with_backup
  end
end
