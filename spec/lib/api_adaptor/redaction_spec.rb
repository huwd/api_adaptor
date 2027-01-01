# frozen_string_literal: true

require "api_adaptor/redaction"

RSpec.describe ApiAdaptor::Redaction do
  describe ".redact" do
    {
      "https://api.example.com/x?api_key=abc&page=2" => "https://api.example.com/x?api_key=[REDACTED]&page=2",
      "https://api.example.com/x?access_token=abc" => "https://api.example.com/x?access_token=[REDACTED]",
      "https://api.example.com/x?X-Amz-Signature=abc&X-Amz-Credential=def" =>
        "https://api.example.com/x?X-Amz-Signature=[REDACTED]&X-Amz-Credential=[REDACTED]",
      "https://api.example.com/x?client_secret=abc" => "https://api.example.com/x?client_secret=[REDACTED]",
      "https://api.example.com/x?password=abc" => "https://api.example.com/x?password=[REDACTED]",
      "https://api.example.com/x?key=abc&sig=def&code=ghi" =>
        "https://api.example.com/x?key=[REDACTED]&sig=[REDACTED]&code=[REDACTED]",
      "https://api.example.com/x?Auth=abc" => "https://api.example.com/x?Auth=[REDACTED]",
      "https://api.example.com/x?%6Bey=abc" => "https://api.example.com/x?%6Bey=[REDACTED]",
      "https://bob:hunter2@api.example.com/x" => "https://[REDACTED]@api.example.com/x",
      "https://api.example.com/x?page=2&q=monkey" => "https://api.example.com/x?page=2&q=monkey",
      "https://api.example.com/x?design=1&postcode=AB1" => "https://api.example.com/x?design=1&postcode=AB1",
      "https://api.example.com/x?token=" => "https://api.example.com/x?token=[REDACTED]",
      "https://api.example.com/x#token=abc" => "https://api.example.com/x#token=abc"
    }.each do |input, expected|
      it "turns #{input.inspect} into #{expected.inspect}" do
        expect(described_class.redact(input)).to eq(expected)
      end
    end

    it "redacts URLs inside a longer message" do
      message = 'bad URI (is not URI?): "http://api.example.com/x y?token=abc"'
      expect(described_class.redact(message)).to eq('bad URI (is not URI?): "http://api.example.com/x y?token=[REDACTED]"')
    end

    it "redacts every URL in a message" do
      message = "from https://a:b@one.example/?token=1 to https://c:d@two.example/?token=2"
      expect(described_class.redact(message))
        .to eq("from https://[REDACTED]@one.example/?token=[REDACTED] to https://[REDACTED]@two.example/?token=[REDACTED]")
    end

    it "accepts extra parameter names as symbols" do
      expect(described_class.redact("https://api.example.com/x?tenant=acme", [:tenant]))
        .to eq("https://api.example.com/x?tenant=[REDACTED]")
    end

    it "redacts extra parameter names exactly, ignoring case" do
      url = "https://api.example.com/x?tenant=acme&tenancy=1"
      expect(described_class.redact(url, ["Tenant"])).to eq("https://api.example.com/x?tenant=[REDACTED]&tenancy=1")
    end

    it "handles a long string of separators with no value in linear time", :aggregate_failures do
      hostile = "&#{"?!" * 50_000}"
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      expect(described_class.redact(hostile)).to eq(hostile)
      expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 0.5
    end

    it "treats a second ? as the start of a new parameter" do
      expect(described_class.redact("https://api.example.com/x?a?token=abc"))
        .to eq("https://api.example.com/x?a?token=[REDACTED]")
    end

    it "leaves nil alone" do
      expect(described_class.redact(nil)).to be_nil
    end
  end

  describe ".truncate_body" do
    it "keeps a body within the limit", :aggregate_failures do
      expect(described_class.truncate_body("abc", 3)).to eq("abc")
      expect(described_class.truncate_body("ab", 3)).to eq("ab")
    end

    it "shortens a longer body and says how long it was" do
      expect(described_class.truncate_body("abcdef", 3)).to eq("abc... (6 bytes in total)")
    end

    it "does not split a multibyte character" do
      expect(described_class.truncate_body("aé", 2)).to eq("a... (3 bytes in total)")
    end

    it "drops the body when the limit is 0" do
      expect(described_class.truncate_body("abc", 0)).to be_nil
    end

    it "drops the body when the limit is negative" do
      expect(described_class.truncate_body("abc", -1)).to be_nil
    end

    it "keeps the whole body when the limit is nil" do
      expect(described_class.truncate_body("abc" * 1000, nil)).to eq("abc" * 1000)
    end

    it "leaves nil alone" do
      expect(described_class.truncate_body(nil, 3)).to be_nil
    end
  end
end
