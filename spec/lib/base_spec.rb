# frozen_string_literal: true

require "api_adaptor/base"
require "uri"

class ConcreteApi < ApiAdaptor::Base
  def base_url
    endpoint
  end
end

RSpec.describe ApiAdaptor::Base do
  after do
    described_class.default_options = nil
  end

  it "allows initialization without parameters" do
    expect { ConcreteApi.new }.not_to raise_error
  end

  it "constructs escaped query string" do
    api = ConcreteApi.new("http://foo")
    url = api.url_for_slug("slug", "a" => " ", "b" => "/")
    u = URI.parse(url)
    expect(u.query).to eq "a=+&b=%2F"
  end

  it "constructs escaped query string for rails" do
    api = ConcreteApi.new("http://foo")

    url = api.url_for_slug("slug", "b" => %w[123])
    u = URI.parse(url)
    expect(u.query).to eq "b%5B%5D=123"

    url = api.url_for_slug("slug", "b" => %w[123 456])
    u = URI.parse(url)
    expect(u.query).to eq "b%5B%5D=123&b%5B%5D=456"
  end

  it "does not add a question mark if there are no parameters" do
    api = ConcreteApi.new("http://foo")
    url = api.url_for_slug("slug")
    expect(url).not_to match(/\?/)
  end

  it "uses endpoint in url" do
    api = ConcreteApi.new("http://foobarbaz")
    url = api.url_for_slug("slug")
    u = URI.parse(url)
    expect(u.host).to match(/foobarbaz$/)
  end

  it "accepts options as second arg" do
    api = ConcreteApi.new("http://foo", foo: "bar")
    expect(api.options[:foo]).to eq "bar"
  end

  it "does not change the options hash it is given" do
    options = { timeout: 5 }
    ConcreteApi.new("http://foo", options)
    expect(options).to eq(timeout: 5)
  end

  it "barfs if not given valid url" do
    expect { ConcreteApi.new("invalid-url") }.to raise_error(ApiAdaptor::Base::InvalidAPIURL)
  end

  ["javascript:alert(1)", "file:///etc/passwd", "ftp://example.com/", "http://", "http:example.com", "http://exa mple.com"].each do |url|
    it "rejects #{url.inspect} as an endpoint" do
      expect { ConcreteApi.new(url) }.to raise_error(ApiAdaptor::Base::InvalidAPIURL)
    end
  end

  it "accepts an https endpoint" do
    expect { ConcreteApi.new("https://api.example.com/v1") }.not_to raise_error
  end

  it "sets json client logger to own logger by default" do
    api = ConcreteApi.new("http://bar")
    expect(api.client.logger).to eq described_class.logger
  end

  it "sets json client logger to logger in default options" do
    custom_logger = double("custom-logger")
    described_class.default_options = { logger: custom_logger }
    api = ConcreteApi.new("http://bar")
    expect(api.client.logger).to eq custom_logger
  end

  it "sets json client logger to logger in options" do
    custom_logger = double("custom-logger")
    described_class.default_options = { logger: custom_logger }
    another_logger = double("another-logger")
    api = ConcreteApi.new("http://bar", logger: another_logger)
    expect(api.client.logger).to eq another_logger
  end

  it "sorts parameters by key and escapes keys and values of any type" do
    api = ConcreteApi.new("http://foo")
    expect(api.url_for_slug("slug", { z: 1, a: :b, "a key": "x&y", ids: [1, "a b"] }))
      .to eq("http://foo/slug.json?a=b&a+key=x%26y&ids%5B%5D=1&ids%5B%5D=a+b&z=1")
  end

  describe "#get_list after a redirect to another origin" do
    let(:api) { ConcreteApi.new("http://example.com") }

    it "keeps paging on the origin the list was first requested from" do
      stub_request(:get, "http://example.com/list").to_return(status: 302, headers: { "Location" => "http://other.example/list" })
      stub_request(:get, "http://other.example/list").to_return(
        body: { "results" => [1] }.to_json,
        headers: { "Content-Type" => "application/json", "Link" => '<http://other.example/list?page=2>; rel="next"' }
      )
      expect { api.get_list("http://example.com/list").next_page }.to raise_error(ApiAdaptor::CrossOriginLink)
    end
  end

  describe "#get_list" do
    let(:api) { ConcreteApi.new("http://example.com") }
    let(:page1) { "http://example.com/items?page=1" }
    let(:page2) { "http://example.com/items?page=2" }

    before do
      stub_request(:get, page1).to_return(
        body: { "results" => [1, 2] }.to_json,
        headers: { "Content-Type" => "application/json", "Link" => "<#{page2}>; rel=\"next\"" }
      )
      stub_request(:get, page2).to_return(
        body: { "results" => [3] }.to_json,
        headers: { "Content-Type" => "application/json" }
      )
    end

    it "returns a ListResponse of the page's results" do
      list = api.get_list(page1)
      expect(list).to be_a(ApiAdaptor::ListResponse)
      expect(list.results).to eq([1, 2])
    end

    it "fetches later pages through the same client" do
      list = api.get_list(page1)
      expect(list.next_page?).to be(true)
      expect(list.with_subsequent_pages.to_a).to eq([1, 2, 3])
      assert_requested(:get, page2, times: 1)
    end
  end

  describe ".user_agent_product" do
    it "adds name/version to the products the class declares, and returns them" do
      api = Class.new(ConcreteApi)
      api.user_agent_product "wikidata_adaptor", "2.0.1"
      expect(api.user_agent_product("extra", "1")).to eq(["wikidata_adaptor/2.0.1", "extra/1"])
    end
  end

  describe ".user_agent_products" do
    let(:adaptor) { Class.new(ConcreteApi) { user_agent_product "wikidata_adaptor", "2.0.1" } }

    it "has none for Base or a subclass that declares none", :aggregate_failures do
      expect(described_class.user_agent_products).to eq([])
      expect(ConcreteApi.user_agent_products).to eq([])
    end

    it "lists a subclass's own products before those it inherits" do
      app_client = Class.new(adaptor) { user_agent_product "mytool", "1.0" }
      expect(app_client.user_agent_products).to eq(["mytool/1.0", "wikidata_adaptor/2.0.1"])
    end

    it "leaves other classes, including its parent, unchanged", :aggregate_failures do
      Class.new(adaptor) { user_agent_product "mytool", "1.0" }
      expect(adaptor.user_agent_products).to eq(["wikidata_adaptor/2.0.1"])
      expect(ConcreteApi.user_agent_products).to eq([])
    end

    it "includes products declared on Base itself" do
      described_class.user_agent_product "everywhere", "1"
      expect(adaptor.user_agent_products).to eq(["wikidata_adaptor/2.0.1", "everywhere/1"])
    ensure
      described_class.instance_variable_set(:@user_agent_products, nil)
    end

    it "names them in the User-Agent of the client's requests" do
      stub = stub_request(:get, "http://example.com/thing")
             .with(headers: { "User-Agent" => "SpecApp/1.0 (specs@example.com) wikidata_adaptor/2.0.1 api_adaptor/#{ApiAdaptor::VERSION}" })
             .to_return(body: "{}")
      adaptor.new("http://example.com").get_json("http://example.com/thing")
      expect(stub).to have_been_requested
    end
  end
end
