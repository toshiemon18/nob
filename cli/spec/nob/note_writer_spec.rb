require "spec_helper"
require "tmpdir"

RSpec.describe Nob::NoteWriter do
  let(:now) { Time.new(2026, 12, 23, 9, 5, 2) }

  around do |example|
    Dir.mktmpdir("nob-writer") do |dir|
      @dir = dir
      example.run
    end
  end

  def path = File.join(@dir, "daily", "note.md")

  def backup_path = File.join(@dir, "daily", "note.backup-20261223-090502.md")

  def write(content, on_existing:)
    described_class.write(path, content, on_existing: on_existing, now: now)
  end

  def existing(content)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end

  # 隠しファイルも含めた、ノートのディレクトリの中身
  def entries = Dir.children(File.dirname(path)).sort

  it "creates a missing note and its directories, whatever on_existing is" do
    %i[error backup replace].each do |on_existing|
      result = write("new", on_existing: on_existing)

      expect(result).to(eq(described_class::Result.new(status: :created, path: path, backup_path: nil)))
      expect(File.read(path)).to(eq("new"))
      expect(entries).to(eq(["note.md"]))
      File.delete(path)
    end
  end

  it "raises and keeps the note with on_existing: :error" do
    existing("old")

    expect { write("new", on_existing: :error) }.to(raise_error(Nob::Error, "Note already exists: #{path}"))
    expect(File.read(path)).to(eq("old"))
  end

  it "overwrites without a backup with on_existing: :replace" do
    existing("")

    result = write("new", on_existing: :replace)

    expect(result).to(eq(described_class::Result.new(status: :recreated, path: path, backup_path: nil)))
    expect(File.read(path)).to(eq("new"))
    expect(entries).to(eq(["note.md"]))
  end

  context("with on_existing: :backup") do
    it "moves the old note to a backup and leaves no temporary file" do
      existing("old")

      result = write("new", on_existing: :backup)

      expect(result).to(eq(described_class::Result.new(status: :recreated, path: path, backup_path: backup_path)))
      expect(File.read(path)).to(eq("new"))
      expect(File.read(backup_path)).to(eq("old"))
      expect(entries).to(eq(["note.backup-20261223-090502.md", "note.md"]))
    end

    it "keeps the old note in place when the new content cannot be written" do
      existing("old")
      # 途中まで書いたところでディスクがいっぱいになる
      allow(Nob::Vault).to(receive(:write)) do |target, _content|
        File.write(target, "ne")
        raise Errno::ENOSPC
      end

      expect { write("new", on_existing: :backup) }.to(raise_error(Errno::ENOSPC))
      expect(File.read(path)).to(eq("old"))
      expect(entries).to(eq(["note.md"]))
    end

    it "keeps the old note in place when the backup already exists" do
      existing("old")
      File.write(backup_path, "older")

      expect { write("new", on_existing: :backup) }.to(raise_error(Nob::Error, /backup target already exists/))
      expect(File.read(path)).to(eq("old"))
      expect(File.read(backup_path)).to(eq("older"))
      expect(entries).to(eq(["note.backup-20261223-090502.md", "note.md"]))
    end
  end

  it "rejects an unknown on_existing" do
    existing("old")

    expect { write("new", on_existing: :keep) }.to(raise_error(ArgumentError))
    expect(File.read(path)).to(eq("old"))
  end
end
