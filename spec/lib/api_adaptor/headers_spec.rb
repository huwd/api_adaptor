# frozen_string_literal: true

require "api_adaptor/headers"

RSpec.describe ApiAdaptor::Headers do
  before do
    Thread.current[:headers] = nil if Thread.current[:headers]
  end

  after do
    described_class.clear_headers
  end

  it "supports read/write of headers" do
    described_class.set_header("Accept-Language", "en-US,en;q=0.5")
    described_class.set_header("Content-Type", "application/pdf")

    expect(described_class.headers).to eq(
      {
        "Accept-Language" => "en-US,en;q=0.5",
        "Content-Type" => "application/pdf"
      }
    )
  end

  it "leaves out headers set to nil or an empty string" do
    described_class.set_header("X-Empty", "")
    described_class.set_header("X-Nil", nil)
    described_class.set_header("X-Request-Id", "abc")

    expect(described_class.headers).to eq({ "X-Request-Id" => "abc" })
  end

  it "supports clearing of headers" do
    described_class.set_header("Accept-Language", "en-US,en;q=0.5")
    described_class.clear_headers

    expect(described_class.headers).to eq({})
  end
end
