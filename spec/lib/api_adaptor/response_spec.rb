# frozen_string_literal: true

require "api_adaptor/response"

RSpec.describe ApiAdaptor::Response do
  describe "accessing HTTP response details" do
    before do
      @mock_http_response = double(body: "A Response body", code: 200, headers: { cache_control: "public" })
      @response = described_class.new(@mock_http_response)
    end

    it "returns the raw response body" do
      expect(@response.raw_response_body).to eq("A Response body")
    end

    it "returns the status code" do
      expect(@response.code).to eq(200)
    end

    it "pass-ons the response headers" do
      expect(@response.headers).to eq({ cache_control: "public" })
    end
  end

  it "leaves web_url values alone when web_urls_relative_to is nil" do
    body = { "web_url" => "http://example.com/a" }.to_json
    response = described_class.new(double(body:, code: 200, headers: {}), web_urls_relative_to: nil)
    expect(response["web_url"]).to eq("http://example.com/a")
  end

  it "is always present and never blank", :aggregate_failures do
    response = described_class.new(double(body: "{}", code: 200, headers: {}))
    expect(response.present?).to be(true)
    expect(response.blank?).to be(false)
  end

  describe ".expires_at" do
    it "is calculated from cache-control max-age" do
      Timecop.freeze(Time.parse("15:00")) do
        cache_control_headers = { cache_control: "public, max-age=900" }
        headers = cache_control_headers.merge(date: Time.now.httpdate)

        mock_http_response = double(body: "A Response body", code: 200, headers:)
        response = described_class.new(mock_http_response)

        expect(response.expires_at).to eq(Time.parse("15:15"))
      end
    end

    it "is same as the value of Expires header in absence of max-age" do
      Timecop.freeze(Time.parse("15:00")) do
        cache_headers = { cache_control: "public", expires: (Time.now + 900).httpdate }
        headers = cache_headers.merge(date: Time.now.httpdate)

        mock_http_response = double(body: "A Response body", code: 200, headers:)
        response = described_class.new(mock_http_response)

        expect(response.expires_at).to eq(Time.parse("15:15"))
      end
    end

    it "is nil in absence of Expires header and max-age" do
      mock_http_response = double(body: "A Response body", code: 200, headers: { date: Time.now.httpdate })
      response = described_class.new(mock_http_response)

      expect(response.expires_at).to be_nil
    end

    it "is nil in absence of Date header and max-age" do
      mock_http_response = double(body: "A Response body", code: 200, headers: {})
      response = described_class.new(mock_http_response)

      expect(response.expires_at).to be_nil
    end
  end

  describe "expiry with headers that do not parse" do
    it "gives nil for expires_at and expires_in when Date is malformed" do
      headers = { date: "garbage", cache_control: "max-age=900" }
      response = described_class.new(double(body: "{}", code: 200, headers:))
      expect(response.expires_at).to be_nil
      expect(response.expires_in).to be_nil
    end

    it "gives nil for expires_at and expires_in when Expires is malformed" do
      headers = { date: Time.now.httpdate, expires: "garbage" }
      response = described_class.new(double(body: "{}", code: 200, headers:))
      expect(response.expires_at).to be_nil
      expect(response.expires_in).to be_nil
    end
  end

  describe ".expires_at without a Date header" do
    it "is nil even when max-age is set" do
      mock_http_response = double(body: "A Response body", code: 200, headers: { cache_control: "max-age=900" })
      expect(described_class.new(mock_http_response).expires_at).to be_nil
    end
  end

  describe ".expires_in" do
    it "is seconds remaining from expiration time inferred from max-age" do
      cache_control_headers = { cache_control: "public, max-age=900" }
      headers = cache_control_headers.merge(date: Time.now.httpdate)
      mock_http_response = double(body: "A Response body", code: 200, headers:)

      Timecop.travel(12 * 60) do
        response = described_class.new(mock_http_response)
        expect(response.expires_in).to eq(180)
      end
    end

    context "when part-way through a second" do
      let(:date) { Time.utc(2026, 1, 1, 12, 0, 0) }

      around { |example| Timecop.freeze(date + 60.5) { example.run } }

      def expires_in(headers)
        ApiAdaptor::Response.new(double(body: "{}", code: 200, headers: headers.merge(date: date.httpdate))).expires_in
      end

      it "counts a max-age with no value as already expired" do
        expect(expires_in(cache_control: "max-age")).to be(-60)
      end

      it "counts whole seconds elapsed for max-age" do
        expect(expires_in(cache_control: "max-age=900")).to be(840)
      end

      it "counts whole seconds remaining for Expires" do
        expect(expires_in(expires: (date + 900).httpdate)).to be(840)
      end
    end

    it "is seconds remaining from expiration time inferred from Expires header" do
      cache_headers = { cache_control: "public", expires: (Time.now + 900).httpdate }
      headers = cache_headers.merge(date: Time.now.httpdate)
      mock_http_response = double(body: "A Response body", code: 200, headers:)

      Timecop.travel(12 * 60) do
        response = described_class.new(mock_http_response)
        expect(response.expires_in).to eq(180)
      end
    end

    it "is nil in absence of Expires header and max-age" do
      mock_http_response = double(body: "A Response body", code: 200, headers: { date: Time.now.httpdate })
      response = described_class.new(mock_http_response)

      expect(response.expires_in).to be_nil
    end

    it "is nil in absence of Date header" do
      cache_control_headers = { cache_control: "public, max-age=900" }
      mock_http_response = double(body: "A Response body", code: 200, headers: cache_control_headers)
      response = described_class.new(mock_http_response)

      expect(response.expires_in).to be_nil
    end
  end

  describe "processing web_urls" do
    def build_response(body_string, relative_to = "https://www.web.site")
      ApiAdaptor::Response.new(double(body: body_string), web_urls_relative_to: relative_to)
    end

    it "maps web URLs" do
      body = {
        "web_url" => "https://www.web.site/test"
      }.to_json
      expect(build_response(body)["web_url"]).to eq("/test")
    end

    it "leaves other properties alone" do
      body = {
        "title" => "Title",
        "description" => "Description"
      }.to_json
      response = build_response(body)
      expect(response["title"]).to eq("Title")
      expect(response["description"]).to eq("Description")
    end

    it "traverses into hashes" do
      body = {
        "details" => {
          "chirality" => "widdershins",
          "web_url" => "https://www.web.site/left"
        }
      }.to_json

      response = build_response(body)
      expect(response["details"]["web_url"]).to eq("/left")
    end

    it "traverses into arrays" do
      body = {
        "other_urls" => [
          { "title" => "Pies", "web_url" => "https://www.web.site/pies" },
          { "title" => "Cheese", "web_url" => "https://www.web.site/cheese" }
        ]
      }.to_json

      response = build_response(body)
      expect(response["other_urls"][0]["web_url"]).to eq("/pies")
      expect(response["other_urls"][1]["web_url"]).to eq("/cheese")
    end

    it "handles nil values" do
      body = { "web_url" => nil }.to_json

      response = build_response(body)
      expect(response["web_url"]).to be_nil
    end

    it "handles query parameters" do
      body = {
        "web_url" => "https://www.web.site/thing?does=stuff"
      }.to_json

      response = build_response(body)
      expect(response["web_url"]).to eq("/thing?does=stuff")
    end

    it "handles fragments" do
      body = {
        "web_url" => "https://www.web.site/thing#part-2"
      }.to_json

      response = build_response(body)
      expect(response["web_url"]).to eq("/thing#part-2")
    end

    it "keeps URLs from other domains absolute" do
      body = {
        "web_url" => "https://www.example.com/example"
      }.to_json

      response = build_response(body)
      expect(response["web_url"]).to eq("https://www.example.com/example")
    end

    it "keeps URLs with other schemes absolute" do
      body = {
        "web_url" => "http://www.example.com/example"
      }.to_json

      response = build_response(body)
      expect(response["web_url"]).to eq("http://www.example.com/example")
    end
  end

  describe "hash and openstruct access" do
    before do
      @response_data = {
        "_response_info" => {
          "status" => "ok"
        },
        "id" => "https://www.web.site/api/vat-rates.json",
        "web_url" => "https://www.web.site/vat-rates",
        "title" => "VAT rates",
        "format" => "answer",
        "updated_at" => "2013-04-04T15:51:54+01:00",
        "details" => {
          "need_id" => "1870",
          "business_proposition" => false,
          "description" => "Current VAT rates - standard 20% and rates for reduced rate and zero-rated items",
          "language" => "en"
        },
        "tags" => [
          { "slug" => "foo" },
          { "slug" => "bar" },
          { "slug" => "baz" }
        ]
      }
      @response = described_class.new(double(body: @response_data.to_json))
    end

    describe "behaving like a read-only hash" do
      before do
        @response["id"]
        allow(JSON).to receive(:parse).and_call_original
      end

      it "allows accessing members by key" do
        expect(@response["title"]).to eq("VAT rates")
      end

      it "allows accessing nested keys" do
        expect(@response["details"]["need_id"]).to eq("1870")
      end

      it "returns nil for a non-existent key" do
        expect(@response["foo"]).to be_nil
      end

      it "memoizes the parsed hash" do
        expect(JSON).not_to receive(:parse)
        expect(@response["title"]).to eq("VAT rates")
      end

      it "allows using dig to access nested keys" do
        skip unless RUBY_VERSION > "2.3"
        expect(@response.dig("details", "need_id")).to eq("1870")
      end
    end
  end

  describe ApiAdaptor::Response::CacheControl do
    subject(:cache_control) { described_class.new(header) }

    let(:header) { "public, Must-Revalidate, max-age=900, s-maxage = 60, r-maxage=30, no-cache" }

    it "parses directives, lower-casing their names" do
      expect(cache_control).to eq(
        "public" => true, "must-revalidate" => true, "no-cache" => true,
        "max-age" => "900", "s-maxage" => "60", "r-maxage" => "30"
      )
    end

    it "reports the directives that are present" do
      expect(cache_control.public?).to be(true)
      expect(cache_control.must_revalidate?).to be(true)
      expect(cache_control.no_cache?).to be(true)
    end

    it "reports nil for directives that are absent" do
      expect(cache_control.private?).to be_nil
      expect(cache_control.no_store?).to be_nil
      expect(cache_control.proxy_revalidate?).to be_nil
    end

    context "with the other flags" do
      let(:header) { "private, no-store, proxy-revalidate" }

      it "reports them" do
        expect(cache_control.private?).to be(true)
        expect(cache_control.no_store?).to be(true)
        expect(cache_control.proxy_revalidate?).to be(true)
        expect(cache_control.public?).to be_nil
        expect(cache_control.no_cache?).to be_nil
        expect(cache_control.must_revalidate?).to be_nil
      end
    end

    it "returns the ages as integers, under both names" do
      expect(cache_control.max_age).to eq(900)
      expect(cache_control.shared_max_age).to eq(60)
      expect(cache_control.s_maxage).to eq(60)
      expect(cache_control.reverse_max_age).to eq(30)
      expect(cache_control.r_maxage).to eq(30)
    end

    context "with a max-age that is not a number" do
      let(:header) { "max-age=abc, s-maxage=abc, r-maxage=abc" }

      it "reads it as 0, so the response counts as already expired", :aggregate_failures do
        expect(cache_control.max_age).to eq(0)
        expect(cache_control.shared_max_age).to eq(0)
        expect(cache_control.reverse_max_age).to eq(0)
      end
    end

    context "with ages that have no value" do
      let(:header) { "public, max-age, s-maxage, r-maxage" }

      it "reads them as 0, like a value that is not a number", :aggregate_failures do
        expect(cache_control.max_age).to eq(0)
        expect(cache_control.shared_max_age).to eq(0)
        expect(cache_control.reverse_max_age).to eq(0)
      end
    end

    it "formats flags, then values, each sorted" do
      expect(cache_control.to_s).to eq("must-revalidate, no-cache, public, max-age=900, r-maxage=30, s-maxage=60")
    end

    it "leaves out directives whose value is false or nil" do
      cache_control["no-store"] = false
      cache_control["private"] = nil
      expect(cache_control.to_s).to eq("must-revalidate, no-cache, public, max-age=900, r-maxage=30, s-maxage=60")
    end

    it "can be built with no header" do
      expect(described_class.new).to be_empty
    end

    [nil, ""].each do |empty|
      context "with #{empty.inspect}" do
        let(:header) { empty }

        it "is empty, with no ages" do
          expect(cache_control).to be_empty
          expect(cache_control.to_s).to eq("")
          expect(cache_control.max_age).to be_nil
          expect(cache_control.shared_max_age).to be_nil
          expect(cache_control.reverse_max_age).to be_nil
        end
      end
    end
  end
end
