require "spec_helper"

RSpec.describe Nob::NameNormalizer do
  describe ".normalize" do
    it "folds case and normalizes to NFC" do
      expect(described_class.normalize("Plan")).to(eq(described_class.normalize("PLAN")))
      expect(described_class.normalize("\u30AB\u3099")).to(eq(described_class.normalize("\u30AC")))
    end

    it "matches a name given as bytes, as ARGV is under LANG=C" do
      expect(described_class.normalize("計画".b)).to(eq(described_class.normalize("計画")))
    end

    it "does not raise for a name that is not valid UTF-8" do
      expect { described_class.normalize("bad\xFF.md".b) }.not_to(raise_error)
      expect { described_class.normalize("bad\xFF.md".dup.force_encoding("UTF-8")) }.not_to(raise_error)
    end

    it "keeps different names apart" do
      expect(described_class.normalize("Plan")).not_to(eq(described_class.normalize("Plans")))
    end
  end
end
