require "spec_helper"

RSpec.describe Nob::Links do
  describe ".extract" do
    def link(raw, target, line)
      Nob::Links::Link.new(raw: raw, target: target, line: line)
    end

    it "extracts a [[name]] link with its line number" do
      expect(described_class.extract("see [[Plan]]\n")).to(eq([link("[[Plan]]", "Plan", 1)]))
    end

    it "extracts every link in order, numbering lines from 1" do
      text = "[[a]] and [[b]]\nnone\n[[c]]\n"

      expect(described_class.extract(text)).to(
        eq([link("[[a]]", "a", 1), link("[[b]]", "b", 1), link("[[c]]", "c", 3)])
      )
    end

    it "takes the target before an alias, a heading, or a block reference" do
      text = "[[Plan|計画]] [[Plan#Goals]] [[Plan#^abc123]] [[Plan#Goals|目標]]\n"

      expect(described_class.extract(text).map(&:target)).to(eq(["Plan", "Plan", "Plan", "Plan"]))
      expect(described_class.extract(text).map(&:raw).first).to(eq("[[Plan|計画]]"))
    end

    it "keeps the leading ! of an embed in the raw text" do
      expect(described_class.extract("![[diagram.png]]\n")).to(eq([link("![[diagram.png]]", "diagram.png", 1)]))
    end

    it "skips links without a name, such as a heading in the same note" do
      expect(described_class.extract("[[#Goals]] [[|alias]] [[ ]]\n")).to(eq([]))
    end

    it "treats \\| as the alias separator, as Obsidian writes links in tables" do
      expect(described_class.extract("| [[Plan\\|計画]] |\n").map(&:target)).to(eq(["Plan"]))
    end

    it "strips spaces around the target" do
      expect(described_class.extract("[[ Plan | 計画 ]]\n").map(&:target)).to(eq(["Plan"]))
    end

    context("with frontmatter") do
      it "skips links in the frontmatter but keeps counting its lines" do
        text = "---\nrelated: \"[[A]]\"\n---\n[[B]]\n"

        expect(described_class.extract(text)).to(eq([link("[[B]]", "B", 4)]))
      end

      it "treats the whole text as body when the frontmatter is not closed" do
        expect(described_class.extract("---\n[[A]]\n")).to(eq([link("[[A]]", "A", 2)]))
      end

      it "finds the frontmatter the same way as nob show: after blank lines, with spaces after ---" do
        text = "\n---  \nrelated: \"[[A]]\"\n---\n[[B]]\n"

        expect(described_class.extract(text)).to(eq([link("[[B]]", "B", 5)]))
      end

      it "treats a closing --- without a newline after it as body, as nob show does" do
        expect(described_class.extract("---\n[[A]]\n---").map(&:target)).to(eq(["A"]))
      end

      it "only treats a --- on the first line as frontmatter" do
        expect(described_class.extract("intro\n---\n[[A]]\n---\n").map(&:target)).to(eq(["A"]))
      end
    end

    context("with code") do
      it "skips links inside fenced code blocks" do
        text = "```\n[[A]]\n```\n~~~ruby\n[[B]]\n~~~\n[[C]]\n"

        expect(described_class.extract(text)).to(eq([link("[[C]]", "C", 7)]))
      end

      it "closes a fence only with the same character and at least the same length" do
        text = "````\n```\n[[A]]\n~~~~\n````\n[[B]]\n"

        expect(described_class.extract(text).map(&:target)).to(eq(["B"]))
      end

      it "does not open a fence on a line whose backticks close inline" do
        text = "```foo``` [[A]]\n[[B]]\n~~~ a`b\n[[C]]\n~~~\n"

        expect(described_class.extract(text).map(&:target)).to(eq(["A", "B"]))
      end

      it "treats an unclosed fence as code to the end" do
        expect(described_class.extract("```\n[[A]]\n")).to(eq([]))
      end

      it "skips links inside inline code" do
        text = "`[[A]]` [[B]] ``x ` [[C]]`` [[D]]\n"

        expect(described_class.extract(text).map(&:target)).to(eq(["B", "D"]))
      end
    end
  end

  describe ".parse" do
    it "returns the link when the text is exactly one link" do
      expect(described_class.parse("[[Plan|計画]]")).to(
        eq(Nob::Links::Link.new(raw: "[[Plan|計画]]", target: "Plan", line: 1))
      )
    end

    it "accepts an embed and spaces around the link" do
      expect(described_class.parse("  ![[diagram.png]]\n").target).to(eq("diagram.png"))
    end

    it "returns nil for text that is not exactly one link" do
      ["Plan", "see [[Plan]] here", "[[a]] [[b]]", "[[#Goals]]", "[[ ]]", "`[[Plan]]`", ""].each do |text|
        expect(described_class.parse(text)).to(be_nil, "expected nil for #{text.inspect}")
      end
    end
  end

  describe ".attachment?" do
    it "is true for an extension Obsidian treats as an attachment, ignoring case" do
      ["diagram.png", "photo.JPG", "paper.pdf", "board.canvas", "assets/clip.mp4"].each do |target|
        expect(described_class.attachment?(target)).to(be(true), "expected true for #{target.inspect}")
      end
    end

    it "is false for a note name, with or without .md or another dot" do
      ["Plan", "Plan.md", "v1.2", "Mr. Smith", "projects/2026.12"].each do |target|
        expect(described_class.attachment?(target)).to(be(false), "expected false for #{target.inspect}")
      end
    end
  end

  describe ".note_path" do
    it "places a link without / next to the note it is written in" do
      expect(described_class.note_path("New", from: "daily/2026-12-20.md")).to(eq("daily/New.md"))
    end

    it "places it at the vault root when written in a note at the root" do
      expect(described_class.note_path("New", from: ".")).to(eq("New.md"))
      expect(described_class.note_path("New", from: "Hub.md")).to(eq("New.md"))
    end

    it "takes a link with / as a path from the vault root" do
      expect(described_class.note_path("projects/New", from: "daily/2026-12-20.md")).to(eq("projects/New.md"))
    end

    it "does not double a trailing .md" do
      expect(described_class.note_path("New.md", from: ".")).to(eq("New.md"))
      expect(described_class.note_path("projects/New.md", from: ".")).to(eq("projects/New.md"))
    end
  end
end
