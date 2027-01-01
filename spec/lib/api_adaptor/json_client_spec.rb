# frozen_string_literal: true

require "api_adaptor/json_client"
require "logger"
require "stringio"

RSpec.describe ApiAdaptor::JsonClient do
  let(:client) { described_class.new }

  describe "default headers" do
    let(:library) { "api_adaptor/#{ApiAdaptor::VERSION}" }
    let(:defaults) { { "Accept" => "application/json", "User-Agent" => "SpecApp/1.0 (specs@example.com) #{library}" } }

    it "asks for JSON and names the app, its version and contact, then api_adaptor, in User-Agent" do
      expect(described_class.default_request_headers).to eq(defaults)
    end

    it "names the products it is given in User-Agent, before api_adaptor" do
      expect(described_class.default_request_headers(["wikidata_adaptor/2.0.1"]))
        .to include("User-Agent" => "SpecApp/1.0 (specs@example.com) wikidata_adaptor/2.0.1 #{library}")
    end

    it "sends the products in user_agent_products with each request" do
      client = described_class.new(user_agent_products: ["wikidata_adaptor/2.0.1"])
      stub = stub_request(:get, "http://some.endpoint/some.json")
             .with(headers: { "User-Agent" => "SpecApp/1.0 (specs@example.com) wikidata_adaptor/2.0.1 #{library}" })
             .to_return(body: "{}")
      client.get_json("http://some.endpoint/some.json")
      expect(stub).to have_been_requested
    end

    it "accepts a single product as a String" do
      client = described_class.new(user_agent_products: "wikidata_adaptor/2.0.1")
      stub = stub_request(:get, "http://some.endpoint/some.json")
             .with(headers: { "User-Agent" => "SpecApp/1.0 (specs@example.com) wikidata_adaptor/2.0.1 #{library}" })
             .to_return(body: "{}")
      client.get_json("http://some.endpoint/some.json")
      expect(stub).to have_been_requested
    end

    context "with strict_user_agent set and no application details" do
      include_context "with no application details"

      it "raises UserAgentIncomplete before sending anything", :aggregate_failures do
        ApiAdaptor.configure { |config| config.strict_user_agent = true }
        stub = stub_request(:get, "http://some.endpoint/some.json")
        expect { client.get_json("http://some.endpoint/some.json") }.to raise_error(ApiAdaptor::UserAgentIncomplete, /APP_NAME/)
        expect(stub).not_to have_been_requested
      end
    end

    it "adds a JSON Content-Type for requests with a body" do
      expect(described_class.default_request_with_json_body_headers).to eq(defaults.merge("Content-Type" => "application/json"))
    end
  end

  describe "client" do
    it "sends an empty password when basic_auth has only a user" do
      client = described_class.new(basic_auth: { user: "user" })
      stub_request(:get, "http://some.endpoint/some.json").with(basic_auth: ["user", ""]).to_return(body: "{}")
      expect(client.get_json("http://some.endpoint/some.json").to_hash).to eq({})
    end

    it "sends no credentials when basic_auth has no user" do
      client = described_class.new(basic_auth: { password: "password" })
      stub_request(:get, "http://some.endpoint/some.json").to_return(body: "{}")
      client.get_json("http://some.endpoint/some.json")
      assert_requested(:get, "http://some.endpoint/some.json") { |req| !req.headers.key?("Authorization") }
    end

    it "can use basic auth" do
      client = described_class.new(basic_auth: { user: "user", password: "password" })
      stub_request(:put, "http://some.endpoint/some.json").with(basic_auth: %w[user password]).to_return(
        body: "{\"a\":1}", status: 200
      )
      response = client.put_json("http://some.endpoint/some.json", {})
      expect(response["a"]).to(eq(1))
    end

    it "can use bearer token" do
      client = described_class.new(bearer_token: "SOME_BEARER_TOKEN")
      expected_headers = described_class.default_request_with_json_body_headers.merge(
        "Authorization" => "Bearer SOME_BEARER_TOKEN"
      )
      stub_request(:put, "http://some.other.endpoint/some.json").with(headers: expected_headers).to_return(
        body: "{\"a\":2}", status: 200
      )
      response = client.put_json("http://some.other.endpoint/some.json", {})
      expect(response["a"]).to(eq(2))
    end

    it "raises error if attempting to disable timeout" do
      message = "It is no longer possible to disable the timeout."
      expect { described_class.new(disable_timeout: true) }.to(raise_error(RuntimeError, message))
      expect { described_class.new(timeout: -1) }.to(raise_error(RuntimeError, message))
      expect { described_class.new(disable_timeout: false, timeout: 0) }.not_to raise_error
    end

    it "defaults to using null logger" do
      expect(client.logger).to be_an_instance_of(ApiAdaptor::NullLogger)
    end

    it "uses custom logger specified in options" do
      custom_logger = double("custom-logger")
      client = described_class.new(logger: custom_logger)
      expect(client.logger).to eq(custom_logger)
    end

    it "sends headers set through ApiAdaptor::Headers" do
      ApiAdaptor::Headers.set_header(:x_request_id, "12345")
      ApiAdaptor::Headers.set_header(:x_original_url, "http://example.com")
      stub_request(:get, "http://some.other.endpoint/some.json").to_return(status: 200)
      described_class.new.get_json("http://some.other.endpoint/some.json")
      assert_requested(:get, %r{/some.json}) do |request|
        (request.headers["X-Request-Id"] == "12345") and (request.headers["X-Original-Url"] == "http://example.com")
      end
    end

    it "does not send blank headers set through ApiAdaptor::Headers" do
      ApiAdaptor::Headers.set_header(:x_authenticated_user, "")
      stub_request(:get, "http://some.other.endpoint/some.json").to_return(status: 200)
      described_class.new.get_json("http://some.other.endpoint/some.json")
      assert_requested(:get, %r{/some.json}) do |request|
        !request.headers.key?("X-Authenticated-User")
      end
    end

    it "does not add Content-Type to the caller's headers when sending a body" do
      stub_request(:post, "http://some.other.endpoint/some.json").to_return(status: 200, body: "{}")
      headers = { "HEADER-A" => "A" }
      described_class.new.post_json("http://some.other.endpoint/some.json", { a: 1 }, headers)
      expect(headers).to(eq("HEADER-A" => "A"))
    end

    it "additional headers passed in do not get modified" do
      stub_request(:get, "http://some.other.endpoint/some.json").to_return(status: 200)
      headers = { "HEADER-A" => "A" }
      described_class.new.get_json("http://some.other.endpoint/some.json", headers)
      expect(headers).to(eq("HEADER-A" => "A"))
    end
  end

  describe "TLS certificate verification" do
    let(:url) { "https://some.endpoint/some.json" }

    it "leaves rest-client's VERIFY_PEER default in place for HTTPS requests" do
      expect(RestClient::Request).to receive(:execute)
        .with(hash_not_including(:verify_ssl))
        .and_return(double(body: "{}", code: 200, headers: {}))
      client.get_json(url)
    end

    it "never sends VERIFY_NONE by default" do
      expect(RestClient::Request).to receive(:execute) do |params|
        expect(params[:verify_ssl]).not_to eq(OpenSSL::SSL::VERIFY_NONE)
        double(body: "{}", code: 200, headers: {})
      end
      client.get_json(url)
    end

    context "with verify_ssl: false" do
      let(:log) { StringIO.new }
      let(:client) { described_class.new(verify_ssl: false, logger: Logger.new(log)) }

      it "turns verification off" do
        expect(RestClient::Request).to receive(:execute)
          .with(hash_including(verify_ssl: OpenSSL::SSL::VERIFY_NONE))
          .and_return(double(body: "{}", code: 200, headers: {}))
        client.get_json(url)
      end

      it "logs a warning once per client" do
        allow(RestClient::Request).to receive(:execute).and_return(double(body: "{}", code: 200, headers: {}))
        2.times { client.get_json(url) }
        expect(log.string.scan("tls_verification_disabled").size).to eq(1)
      end

      it "leaves plain HTTP requests alone" do
        expect(RestClient::Request).to receive(:execute)
          .with(hash_not_including(:verify_ssl))
          .and_return(double(body: "{}", code: 200, headers: {}))
        client.get_json("http://some.endpoint/some.json")
      end
    end

    it "keeps verification on for values other than false" do
      client = described_class.new(verify_ssl: "false")
      expect(RestClient::Request).to receive(:execute)
        .with(hash_not_including(:verify_ssl))
        .and_return(double(body: "{}", code: 200, headers: {}))
      client.get_json(url)
    end

    it "passes ssl_ca_file through to rest-client" do
      client = described_class.new(ssl_ca_file: "/path/to/ca.pem")
      expect(RestClient::Request).to receive(:execute)
        .with(hash_including(ssl_ca_file: "/path/to/ca.pem"))
        .and_return(double(body: "{}", code: 200, headers: {}))
      client.get_json(url)
    end
  end

  describe "#get_json" do
    describe "client" do
      it "can set custom headers on gets" do
        stub_request(:get, "http://some.other.endpoint/some.json").to_return(status: 200)
        described_class.new.get_json("http://some.other.endpoint/some.json", "HEADER-A" => "B",
                                                                             "HEADER-C" => "D")
        assert_requested(:get, %r{/some.json}) do |request|
          headers_with_uppercase_names = request.headers.transform_keys(&:upcase)
          (headers_with_uppercase_names["HEADER-A"] == "B") and (headers_with_uppercase_names["HEADER-C"] == "D")
        end
      end

      it "avoids setting content type headers without a body" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url)
        client.get_json(url)
        assert_requested(:get, url, headers: described_class.default_request_headers)
        assert_requested(:get, url) { |req| !req.headers.key?("Content-Type") && req.body.to_s.empty? }
      end
    end

    describe "when things go well" do
      it "fetches and parse json into response" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "{}", status: 200)
        expect(client.get_json(url).class).to(eq(ApiAdaptor::Response))
      end
    end

    describe "custom responses" do
      it "can build a custom response object" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "Hello there!")
        response = client.get_json(url) { |r| [:built, r.body] }
        expect(response).to(eq([:built, "Hello there!"]))
      end

      it "raises HTTPNotFound on custom response 404" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "", status: 404)
        expect { client.get_json(url, &:body) }.to(raise_error(ApiAdaptor::HTTPNotFound))
      end
    end

    describe "when handling exceptions" do
      it "raises TimedOutException for long requests" do
        url = "http://www.example.com/timeout.json"
        stub_request(:get, url).to_timeout
        expect { client.get_json(url) }.to raise_error(ApiAdaptor::TimedOutException)
      end

      it "raises TimedOutException for connection timeouts" do
        url = "http://www.example.com/timeout.json"
        exception = defined?(Net::OpenTimeout) ? Net::OpenTimeout : TimeoutError
        stub_request(:get, url).to_raise(exception)

        expect { client.get_json(url) }.to raise_error(ApiAdaptor::TimedOutException)
      end

      ["ftp://example.com/x", "file:///etc/passwd", "mailto:a@example.com"].each do |url|
        it "raises InvalidUrl for #{url}, which is not HTTP" do
          expect { client.get_json(url) }.to raise_error(ApiAdaptor::InvalidUrl, "not an HTTP or HTTPS URL: #{url}")
          assert_not_requested(:any, %r{\Ahttps?://example\.com(:\d+)?/})
        end
      end

      it "treats a URL with no scheme as http, as rest-client does" do
        stub_request(:get, "http://example.com/x").to_return(body: "{}")
        expect(client.get_json("example.com/x").to_hash).to eq({})
      end

      it "raises InvalidUrl for invalid URLs" do
        url = "http://www.example.com/there-is-a-space-in-this-slug /"
        stub_request(:get, url).to_timeout
        expect { client.get_json(url) }.to raise_error(ApiAdaptor::InvalidUrl)
      end

      it "raises EndpointNotFound if connection refused" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_raise(Errno::ECONNREFUSED)
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::EndpointNotFound))
      end

      it "raises SocketErrorException for socket errors" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_raise(SocketError)
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::SocketErrorException))
      end

      it "raises SSLVerificationError and logs it if the certificate cannot be verified" do
        url = "https://some.endpoint/some.json"
        log = StringIO.new
        client = described_class.new(logger: Logger.new(log))
        stub_request(:get, url).to_raise(RestClient::SSLCertificateNotVerified.new("certificate verify failed"))
        expect { client.get_json(url) }.to raise_error(ApiAdaptor::SSLVerificationError, /some\.endpoint.*certificate verify failed/)
        expect(log.string).to include("ssl_verification_failed")
      end

      it "raises HTTPErrorResponse if RestClient raises ServerBrokeConnection" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_raise(RestClient::ServerBrokeConnection)
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::HTTPErrorResponse))
      end
    end

    describe "when encountering a HTTP error" do
      it "raises HTTPBadRequest if the endpoint returns 400" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "{}", status: 400)
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::HTTPBadRequest))
      end

      it "raises HTTPUnauthorized if the endpoint returns 401" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "{}", status: 401)
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::HTTPUnauthorized))
      end

      it "raises HTTPForbidden if the endpoint returns 403" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "{}", status: 403)
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::HTTPForbidden))
      end

      it "raises HTTPNotFound if the endpoint returns 404" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "{}", status: 404)
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::HTTPNotFound))
      end

      it "raises HTTPGone if the endpoint returns 410" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "{}", status: 410)
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::HTTPGone))
      end

      it "raises HTTPPayloadTooLarge if the endpoint returns 413" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "{}", status: 413)
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::HTTPPayloadTooLarge))
      end

      it "raises HTTPUnprocessableEntity if the endpoint returns 422" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "{}", status: 422)
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::HTTPUnprocessableEntity))
      end

      it "raises HTTPTooManyRequests if the endpoint returns 429" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "{}", status: 429)
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::HTTPTooManyRequests))
      end

      it "raises HTTPClientError if the endpoint returns any other 4xx status" do
        url = "http://some.endpoint/some.json"
        # Exclude statuses with specific handling: 400, 401, 403, 404, 408 (timeout), 410, 413, 422, 429
        statuses = (400..499).to_a - [400, 401, 403, 404, 408, 410, 413, 422, 429]
        stub_request(:get, url).to_return(body: "{}", status: statuses.sample)
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::HTTPClientError))
      end

      it "raises HTTPServerError if the endpoint returns 500" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "{}", status: 500)
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::HTTPServerError))
      end

      it "raises HTTPBadGateway if the endpoint returns 502" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "{}", status: 502)
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::HTTPBadGateway))
      end

      it "raises HTTPUnavailable if the endpoint returns 503" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "{}", status: 503)
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::HTTPUnavailable))
      end

      it "raises HTTPGatewayTimeout if the endpoint returns 504" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "{}", status: 504)
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::HTTPGatewayTimeout))
      end

      it "raises HTTPServerError if the endpoint returns any other 5xx status" do
        url = "http://some.endpoint/some.json"
        statuses = (500..599).to_a - [500, 502, 503, 504]
        stub_request(:get, url).to_return(body: "{}", status: statuses.sample)
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::HTTPServerError))
      end
    end

    describe "when following redirects" do
      # Found by spec/properties/redirects_spec.rb: rest-client raised a bare
      # ArgumentError for some of these, and sent mailto:a@other.example to
      # http://other.example.
      ["ftp://other.example/x", "file:///etc/passwd", "mailto:a@other.example", "javascript:alert(1)"].each do |location|
        it "raises InvalidUrl, without following it, for a redirect to #{location}" do
          url = "http://some.endpoint/some.json"
          stub_request(:get, url).to_return(status: 302, headers: { "Location" => location })
          expect { client.get_json(url) }.to raise_error(ApiAdaptor::InvalidUrl, /not an HTTP or HTTPS URL/)
          assert_not_requested(:any, %r{\Ahttps?://(a@)?other\.example(:\d+)?/})
        end
      end

      it "follows permanent redirect" do
        url = "http://some.endpoint/some.json"
        new_url = "http://some.endpoint/other.json"
        stub_request(:get, url).to_return(body: "", status: 301, headers: { "Location" => new_url })
        stub_request(:get, new_url).to_return(body: "{\"a\": 1}", status: 200)
        result = client.get_json(url)
        expect(result["a"]).to(eq(1))
      end

      it "follows 302 found redirect" do
        url = "http://some.endpoint/some.json"
        new_url = "http://some.endpoint/other.json"
        stub_request(:get, url).to_return(body: "", status: 302, headers: { "Location" => new_url })
        stub_request(:get, new_url).to_return(body: "{\"a\": 1}", status: 200)
        result = client.get_json(url)
        expect(result["a"]).to(eq(1))
      end

      it "follows 303 see other" do
        url = "http://some.endpoint/some.json"
        new_url = "http://some.endpoint/other.json"
        stub_request(:get, url).to_return(body: "", status: 303, headers: { "Location" => new_url })
        stub_request(:get, new_url).to_return(body: "{\"a\": 1}", status: 200)
        result = client.get_json(url)
        expect(result["a"]).to(eq(1))
      end

      it "follows 307 temporary redirect" do
        url = "http://some.endpoint/some.json"
        new_url = "http://some.endpoint/other.json"
        stub_request(:get, url).to_return(body: "", status: 307, headers: { "Location" => new_url })
        stub_request(:get, new_url).to_return(body: "{\"a\": 1}", status: 200)
        result = client.get_json(url)
        expect(result["a"]).to(eq(1))
      end

      it "follows 308 permanent redirect" do
        url = "http://some.endpoint/some.json"
        new_url = "http://some.endpoint/other.json"
        stub_request(:get, url).to_return(body: "", status: 308, headers: { "Location" => new_url })
        stub_request(:get, new_url).to_return(body: "{\"a\": 1}", status: 200)
        result = client.get_json(url)
        expect(result["a"]).to(eq(1))
      end

      it "resolves relative Location redirects" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "", status: 308, headers: { "Location" => "/other.json" })
        stub_request(:get, "http://some.endpoint/other.json").to_return(body: "{\"a\": 1}", status: 200)
        result = client.get_json(url)
        expect(result["a"]).to(eq(1))
      end

      it "raises InvalidUrl and logs it when Location is not a valid URL" do
        log = StringIO.new
        client = described_class.new(bearer_token: "SOME_BEARER_TOKEN", logger: Logger.new(log))
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "", status: 307, headers: { "Location" => "http://exa mple.com/x" })

        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::InvalidUrl))
        expect(log.string).to include("invalid_uri")
        assert_requested(:get, url, times: 1)
      end

      it "raises RedirectLocationMissing when Location header is absent" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "", status: 307)
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::RedirectLocationMissing))
      end

      it "raises RedirectLocationMissing when a redirect error carries no response" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_raise(RestClient::Found.new(nil, 302))
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::RedirectLocationMissing))
      end

      it "strips bearer auth across cross-origin redirects" do
        client = described_class.new(bearer_token: "SOME_BEARER_TOKEN")
        url = "http://some.endpoint/some.json"
        new_url = "http://some.other.endpoint/other.json"
        stub_request(:get, url).to_return(body: "", status: 307, headers: { "Location" => new_url })
        stub_request(:get, new_url).to_return(body: "{\"a\": 1}", status: 200)

        result = client.get_json(url)
        expect(result["a"]).to(eq(1))

        assert_requested(:get, url) do |request|
          request.headers["Authorization"] == "Bearer SOME_BEARER_TOKEN"
        end

        assert_requested(:get, new_url) do |request|
          !request.headers.key?("Authorization")
        end
      end

      it "strips basic auth across cross-origin redirects" do
        client = described_class.new(basic_auth: { user: "user", password: "password" })
        url = "http://some.endpoint/some.json"
        new_url = "http://some.other.endpoint/other.json"
        stub_request(:get, url).with(basic_auth: %w[user password])
                               .to_return(body: "", status: 307, headers: { "Location" => new_url })
        stub_request(:get, new_url).to_return(body: "{\"a\": 1}", status: 200)

        result = client.get_json(url)
        expect(result["a"]).to(eq(1))

        assert_requested(:get, new_url) do |request|
          !request.headers.key?("Authorization")
        end
      end

      describe "caller-supplied credential headers" do
        let(:url) { "http://some.endpoint/some.json" }
        let(:other_origin) { "http://some.other.endpoint/other.json" }
        let(:same_origin) { "http://some.endpoint/other.json" }

        def follow(client, target, headers)
          stub_request(:get, url).to_return(body: "", status: 307, headers: { "Location" => target })
          stub_request(:get, target).to_return(body: "{\"a\": 1}", status: 200)
          client.get_json(url, headers)
        end

        def sent_header?(target, name)
          WebMock::RequestRegistry.instance.requested_signatures.hash.keys.any? do |request|
            target_uri = URI.parse(target)
            request.uri.host == target_uri.host && request.uri.path == target_uri.path &&
              request.headers.to_h.any? { |key, _| key.casecmp?(name) }
          end
        end

        ["Authorization", "authorization", "Proxy-Authorization", "proxy-authorization", "Cookie", "cookie",
         :authorization, :proxy_authorization, :cookie].each do |name|
          it "does not send #{name.inspect} to a different origin" do
            follow(client, other_origin, { name => "secret" })
            expect(sent_header?(other_origin, name.to_s.tr("_", "-"))).to be(false)
          end
        end

        it "sends them to the same origin" do
          follow(client, same_origin, { "authorization" => "secret", "Cookie" => "session=1" })
          expect(sent_header?(same_origin, "authorization")).to be(true)
          expect(sent_header?(same_origin, "cookie")).to be(true)
        end

        it "sends them to a different origin when forward_auth_on_cross_origin_redirects is set" do
          client = described_class.new(forward_auth_on_cross_origin_redirects: true)
          follow(client, other_origin, { "authorization" => "secret", "Cookie" => "session=1" })
          expect(sent_header?(other_origin, "authorization")).to be(true)
          expect(sent_header?(other_origin, "cookie")).to be(true)
        end

        it "keeps other headers on a cross-origin redirect" do
          follow(client, other_origin, { "X-Request-Id" => "abc" })
          expect(sent_header?(other_origin, "x-request-id")).to be(true)
        end
      end

      it "keeps auth on same-origin redirects" do
        client = described_class.new(bearer_token: "SOME_BEARER_TOKEN")
        url = "http://some.endpoint/some.json"
        new_url = "http://some.endpoint/other.json"
        stub_request(:get, url).to_return(body: "", status: 307, headers: { "Location" => new_url })
        stub_request(:get, new_url).to_return(body: "{\"a\": 1}", status: 200)

        client.get_json(url)

        assert_requested(:get, new_url, headers: { "Authorization" => "Bearer SOME_BEARER_TOKEN" })
      end

      it "treats a change of scheme or port as cross-origin" do
        client = described_class.new(bearer_token: "SOME_BEARER_TOKEN")
        url = "http://some.endpoint/some.json"
        other_port = "http://some.endpoint:8080/other.json"
        stub_request(:get, url).to_return(body: "", status: 307, headers: { "Location" => other_port })
        stub_request(:get, other_port).to_return(body: "{\"a\": 1}", status: 200)

        client.get_json(url)

        assert_requested(:get, other_port) do |request|
          !request.headers.key?("Authorization")
        end

        https_url = "https://some.endpoint:8443/secure.json"
        stub_request(:get, "http://some.endpoint:8443/upgrade.json")
          .to_return(body: "", status: 307, headers: { "Location" => https_url })
        stub_request(:get, https_url).to_return(body: "{\"a\": 1}", status: 200)

        client.get_json("http://some.endpoint:8443/upgrade.json")

        assert_requested(:get, https_url) do |request|
          !request.headers.key?("Authorization")
        end
      end

      it "forwards auth across cross-origin redirects only when forward_auth_on_cross_origin_redirects is set" do
        client = described_class.new(bearer_token: "SOME_BEARER_TOKEN",
                                     forward_auth_on_cross_origin_redirects: true)
        url = "http://some.endpoint/some.json"
        new_url = "http://some.other.endpoint/other.json"
        stub_request(:get, url).to_return(body: "", status: 307, headers: { "Location" => new_url })
        stub_request(:get, new_url).to_return(body: "{\"a\": 1}", status: 200)

        client.get_json(url)

        assert_requested(:get, new_url, headers: { "Authorization" => "Bearer SOME_BEARER_TOKEN" })
      end

      describe "with allow_cross_origin_redirects: false" do
        let(:log) { StringIO.new }
        let(:client) do
          described_class.new(bearer_token: "SOME_BEARER_TOKEN",
                              allow_cross_origin_redirects: false,
                              logger: Logger.new(log))
        end

        it "refuses a cross-origin redirect without requesting the target" do
          url = "http://some.endpoint/some.json"
          new_url = "http://some.other.endpoint/other.json"
          stub_request(:get, url).to_return(body: "", status: 307, headers: { "Location" => new_url })
          stub_request(:get, new_url).to_return(body: "{\"a\": 1}", status: 200)

          expect { client.get_json(url) }.to(raise_error(ApiAdaptor::HTTPErrorResponse))
          assert_not_requested(:get, new_url)
          expect(log.string).to include("307")
        end

        it "still follows same-origin redirects" do
          url = "http://some.endpoint/some.json"
          new_url = "http://some.endpoint/other.json"
          stub_request(:get, url).to_return(body: "", status: 307, headers: { "Location" => new_url })
          stub_request(:get, new_url).to_return(body: "{\"a\": 1}", status: 200)

          expect(client.get_json(url)["a"]).to(eq(1))
        end
      end

      it "handles infinite 302 redirects" do
        url = "http://some.endpoint/some.json"
        redirect = { body: "", status: 302, headers: { "Location" => url } }
        failure = ->(_request) { flunk("Request called too many times") }
        stub_request(:get, url).to_return(redirect).times(4).then.to_return(failure)
        expect { client.get_json(url) }.to(raise_error(ApiAdaptor::TooManyRedirects))
      end

      it "handles mutual 302 redirects" do
        first_url = "http://some.endpoint/some.json"
        second_url = "http://some.endpoint/some-other.json"
        first_redirect = { body: "", status: 302, headers: { "Location" => second_url } }
        second_redirect = { body: "", status: 302, headers: { "Location" => first_url } }
        failure = ->(_request) { flunk("Request called too many times") }
        stub_request(:get, first_url).to_return(first_redirect).times(2).then.to_return(failure)
        stub_request(:get, second_url).to_return(second_redirect).times(2).then.to_return(failure)
        expect { client.get_json(first_url) }.to(raise_error(ApiAdaptor::TooManyRedirects))
      end
    end
  end

  describe "#post_json" do
    describe "client" do
      it "can set custom headers on gets" do
        stub_request(:post, "http://some.other.endpoint/some.json").to_return(status: 200)
        described_class.new.post_json("http://some.other.endpoint/some.json", {}, "HEADER-A" => "B",
                                                                                  "HEADER-C" => "D")
        assert_requested(:post, %r{/some.json}) do |request|
          headers_with_uppercase_names = request.headers.transform_keys(&:upcase)
          (headers_with_uppercase_names["HEADER-A"] == "B") and (headers_with_uppercase_names["HEADER-C"] == "D")
        end
      end

      it "avoids setting content type headers without a body" do
        url = "http://some.endpoint/some.json"
        stub_request(:post, url)
        client.post_json(url)
        assert_requested(:post, url, headers: described_class.default_request_with_json_body_headers)
      end
    end

    describe "When handling exceptions" do
      it "raises EndpointNotFound if connection refused" do
        url = "http://some.endpoint/some.json"
        stub_request(:post, url).to_raise(Errno::ECONNREFUSED)
        expect { client.post_json(url) }.to(raise_error(ApiAdaptor::EndpointNotFound))
      end

      it "raises TimedOutException for long requests" do
        url = "http://some.endpoint/some.json"
        stub_request(:post, url).to_timeout
        expect { client.post_json(url, {}) }.to(raise_error(ApiAdaptor::TimedOutException))
      end
    end

    describe "when encountering a HTTP error" do
      it "raises HTTPForbidden if the endpoint returns 403" do
        url = "http://some.endpoint/some.json"
        stub_request(:post, url).to_return(body: "{}", status: 403)
        expect { client.post_json(url) }.to(raise_error(ApiAdaptor::HTTPForbidden))
      end

      it "raises HTTPNotFound if the endpoint returns 404" do
        url = "http://some.endpoint/some.json"
        stub_request(:post, url).to_return(body: "{}", status: 404)
        expect { client.post_json(url) }.to(raise_error(ApiAdaptor::HTTPNotFound))
      end

      it "raises HTTPGone if the endpoint returns 410" do
        url = "http://some.endpoint/some.json"
        stub_request(:post, url).to_return(body: "{}", status: 410)
        expect { client.post_json(url) }.to(raise_error(ApiAdaptor::HTTPGone))
      end

      it "raises HTTPServerError if the endpoint returns 500" do
        url = "http://some.endpoint/some.json"
        stub_request(:post, url).to_return(body: "{}", status: 500)
        expect { client.post_json(url) }.to(raise_error(ApiAdaptor::HTTPServerError))
      end
    end

    describe "when following redirects" do
      it "raises HTTPErrorResponse on 302 redirect" do
        url = "http://some.endpoint/some.json"
        new_url = "http://some.endpoint/other.json"
        stub_request(:post, url).to_return(body: "{}", status: 302, headers: { "Location" => new_url })
        expect { client.post_json(url, {}) }.to(raise_error(ApiAdaptor::HTTPErrorResponse))
      end

      it "does not follow 307 or 308 by default" do
        url = "http://some.endpoint/some.json"
        new_url = "http://some.endpoint/other.json"
        stub_request(:post, new_url).to_return(body: "{\"a\": 1}", status: 200)
        [307, 308].each do |status|
          stub_request(:post, url).to_return(body: "{}", status: status, headers: { "Location" => new_url })
          expect { client.post_json(url, {}) }.to(raise_error(ApiAdaptor::HTTPErrorResponse))
        end
        assert_not_requested(:post, new_url)
      end

      describe "with follow_non_get_redirects: true" do
        let(:client) { described_class.new(follow_non_get_redirects: true) }

        it "follows 307 and 308, resending the same method and body" do
          url = "http://some.endpoint/some.json"
          new_url = "http://some.endpoint/other.json"
          stub_request(:post, new_url).with(body: "{\"b\":2}").to_return(body: "{\"a\": 1}", status: 200)
          [307, 308].each do |status|
            stub_request(:post, url).to_return(body: "", status: status, headers: { "Location" => new_url })
            expect(client.post_json(url, { "b" => 2 })["a"]).to(eq(1))
          end
          assert_requested(:post, new_url, body: "{\"b\":2}", times: 2)
        end

        it "still does not follow 301, 302 or 303" do
          url = "http://some.endpoint/some.json"
          new_url = "http://some.endpoint/other.json"
          [301, 302, 303].each do |status|
            stub_request(:post, url).to_return(body: "{}", status: status, headers: { "Location" => new_url })
            expect { client.post_json(url, {}) }.to(raise_error(ApiAdaptor::HTTPErrorResponse))
          end
          assert_not_requested(:any, new_url)
        end

        it "applies the same opt-in to PUT, PATCH and DELETE" do
          url = "http://some.endpoint/some.json"
          new_url = "http://some.endpoint/other.json"
          %i[put patch delete].each do |method|
            stub_request(method, url).to_return(body: "", status: 307, headers: { "Location" => new_url })
            stub_request(method, new_url).to_return(body: "{\"a\": 1}", status: 200)
          end
          expect(client.put_json(url, {})["a"]).to(eq(1))
          expect(client.patch_json(url, {})["a"]).to(eq(1))
          expect(client.delete_json(url)["a"]).to(eq(1))
        end
      end
    end
  end

  describe "#put_json" do
    describe "client" do
      it "can set custom headers on puts" do
        stub_request(:put, "http://some.other.endpoint/some.json").to_return(status: 200)
        described_class.new.put_json("http://some.other.endpoint/some.json", {}, "HEADER-A" => "B",
                                                                                 "HEADER-C" => "D")
        assert_requested(:put, %r{/some.json}) do |request|
          headers_with_uppercase_names = request.headers.transform_keys(&:upcase)
          (headers_with_uppercase_names["HEADER-A"] == "B") and (headers_with_uppercase_names["HEADER-C"] == "D")
        end
      end

      it "avoids setting content type headers without a body" do
        url = "http://some.endpoint/some.json"
        stub_request(:put, url)
        client.put_json(url, {})

        expect(a_request(:put, url)
          .with(headers: described_class.default_request_with_json_body_headers)).to have_been_made
      end
    end

    describe "responses" do
      it "are always considered present and not blank" do
        url = "http://some.endpoint/some.json"
        stub_request(:put, url).to_return(body: "{\"a\":1}", status: 200)
        response = client.put_json(url, {})
        expect(!response.blank?).to(be_truthy)
        expect(response.present?).to(eq(true))
      end
    end

    describe "encoding" do
      it "JSON encodes the payload" do
        url = "http://some.endpoint/some.json"
        payload = { a: 1 }
        stub_request(:put, url).with(body: payload.to_json).to_return(body: "{}", status: 200)
        expect(client.put_json(url, payload).to_hash).to(eq({}))
      end

      it "does not encode JSON if payload is nil" do
        url = "http://some.endpoint/some.json"
        stub_request(:put, url).with(body: nil).to_return(body: "{}", status: 200)
        expect(client.put_json(url, nil).to_hash).to(eq({}))
      end
    end

    describe "when encountering a HTTP error" do
      it "raises HTTPForbidden if the endpoint returns 403" do
        url = "http://some.endpoint/some.json"
        stub_request(:put, url).to_return(body: "{}", status: 403)
        expect { client.put_json(url, {}) }.to(raise_error(ApiAdaptor::HTTPForbidden))
      end

      it "raises HTTPNotFound if the endpoint returns 404" do
        url = "http://some.endpoint/some.json"
        stub_request(:put, url).to_return(body: "{}", status: 404)
        expect { client.put_json(url, {}) }.to(raise_error(ApiAdaptor::HTTPNotFound))
      end

      it "raises HTTPGone if the endpoint returns 410" do
        url = "http://some.endpoint/some.json"
        stub_request(:put, url).to_return(body: "{}", status: 410)
        expect { client.put_json(url, {}) }.to(raise_error(ApiAdaptor::HTTPGone))
      end

      it "raises HTTPServerError if the endpoint returns 500" do
        url = "http://some.endpoint/some.json"
        stub_request(:put, url).to_return(body: "{}", status: 500)
        expect { client.put_json(url, {}) }.to(raise_error(ApiAdaptor::HTTPServerError))
      end
    end
  end

  describe "#patch_json" do
    describe "client" do
      it "can set custom headers on patches" do
        stub_request(:patch, "http://some.other.endpoint/some.json").to_return(status: 200)
        described_class.new.patch_json("http://some.other.endpoint/some.json", {}, "HEADER-A" => "B",
                                                                                   "HEADER-C" => "D")
        assert_requested(:patch, %r{/some.json}) do |request|
          headers_with_uppercase_names = request.headers.transform_keys(&:upcase)
          (headers_with_uppercase_names["HEADER-A"] == "B") and (headers_with_uppercase_names["HEADER-C"] == "D")
        end
      end
    end

    it "avoids setting content type headers without a body" do
      url = "http://some.endpoint/some.json"
      stub_request(:patch, url)
      client.patch_json(url, {})

      expect(a_request(:patch, url)
        .with(headers: described_class.default_request_with_json_body_headers)).to have_been_made
    end
  end

  describe "responses" do
    it "are always considered present and not blank" do
      url = "http://some.endpoint/some.json"
      stub_request(:patch, url).to_return(body: "{\"a\":1}", status: 200)
      response = client.patch_json(url, {})
      expect(!response.blank?).to(be_truthy)
      expect(response.present?).to(eq(true))
    end
  end

  describe "encoding" do
    it "JSON encodes the payload" do
      url = "http://some.endpoint/some.json"
      payload = { a: 1 }
      stub_request(:patch, url).with(body: payload.to_json).to_return(body: "{}", status: 200)
      expect(client.patch_json(url, payload).to_hash).to(eq({}))
    end

    it "does not encode JSON if payload is nil" do
      url = "http://some.endpoint/some.json"
      stub_request(:patch, url).with(body: nil).to_return(body: "{}", status: 200)
      expect(client.patch_json(url, nil).to_hash).to(eq({}))
    end
  end

  describe "when encountering a HTTP error" do
    it "raises HTTPForbidden if the endpoint returns 403" do
      url = "http://some.endpoint/some.json"
      stub_request(:patch, url).to_return(body: "{}", status: 403)
      expect { client.patch_json(url, {}) }.to(raise_error(ApiAdaptor::HTTPForbidden))
    end

    it "raises HTTPNotFound if the endpoint returns 404" do
      url = "http://some.endpoint/some.json"
      stub_request(:patch, url).to_return(body: "{}", status: 404)
      expect { client.patch_json(url, {}) }.to(raise_error(ApiAdaptor::HTTPNotFound))
    end

    it "raises HTTPGone if the endpoint returns 410" do
      url = "http://some.endpoint/some.json"
      stub_request(:patch, url).to_return(body: "{}", status: 410)
      expect { client.patch_json(url, {}) }.to(raise_error(ApiAdaptor::HTTPGone))
    end

    it "raises HTTPServerError if the endpoint returns 500" do
      url = "http://some.endpoint/some.json"
      stub_request(:patch, url).to_return(body: "{}", status: 500)
      expect { client.patch_json(url, {}) }.to(raise_error(ApiAdaptor::HTTPServerError))
    end
  end

  describe "#delete_json" do
    describe "client" do
      it "can set custom headers on deletes" do
        stub_request(:delete, "http://some.other.endpoint/some.json").to_return(status: 200)
        described_class.new.delete_json("http://some.other.endpoint/some.json", {}, "HEADER-A" => "B",
                                                                                    "HEADER-C" => "D")
        assert_requested(:delete, %r{/some.json}) do |request|
          headers_with_uppercase_names = request.headers.transform_keys(&:upcase)
          (headers_with_uppercase_names["HEADER-A"] == "B") and (headers_with_uppercase_names["HEADER-C"] == "D")
        end
      end

      it "sends the params it is given as JSON" do
        url = "http://some.endpoint/some.json"
        stub_request(:delete, url)
        client.delete_json(url, { "a" => 1 })
        assert_requested(:delete, url, body: '{"a":1}')
      end

      it "sends an empty JSON object when given no params" do
        url = "http://some.endpoint/some.json"
        stub_request(:delete, url)
        client.delete_json(url)
        assert_requested(:delete, url, body: "{}", headers: described_class.default_request_with_json_body_headers)
      end
    end

    describe "when encountering a HTTP error" do
      it "raises HTTPConflict if the endpoint returns 409" do
        url = "http://some.endpoint/some.json"
        stub_request(:delete, url).to_return(body: "{}", status: 409)
        expect { client.delete_json(url) }.to(raise_error(ApiAdaptor::HTTPConflict))
      end
    end
  end

  describe "#get_raw" do
    describe "when encountering a HTTP error" do
      it "raises HTTPNotFound if the endpoint returns 404" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "{}", status: 404)
        expect { client.get_raw(url) }.to(raise_error(ApiAdaptor::HTTPNotFound))
      end

      it "raises HTTPGone if the endpoint returns 410" do
        url = "http://some.endpoint/some.json"
        stub_request(:get, url).to_return(body: "{}", status: 410)
        expect { client.get_raw(url) }.to(raise_error(ApiAdaptor::HTTPGone))
      end
    end
  end

  describe "#post_multipart" do
    it "can post multipart responses" do
      url = "http://some.endpoint/some.json"
      stub_request(:post, url).with(
        headers: { "Content-Type" => %r{multipart/form-data; boundary=----RubyFormBoundary\w+} }
      ) do |request|
        request.body =~ /------RubyFormBoundary\w+\r\nContent-Disposition: form-data; name="a"\r\n\r\n123\r\n------RubyFormBoundary\w+--\r\n/
      end.to_return(body: "{\"b\": \"1\"}", status: 200)
      response = client.post_multipart("http://some.endpoint/some.json", "a" => "123")
      expect(response["b"]).to(eq("1"))
    end

    it "does not send content type header for multipart" do
      expect(RestClient::Request).to receive(:execute).with(hash_including(headers: hash_not_including("Content-Type")))
      client.post_multipart("http://example.com", {})
    end

    describe "when encountering a HTTP error" do
      it "raises HTTPNotFound if the endpoint returns 404" do
        url = "http://some.endpoint/some.json"
        stub_request(:post, url).to_return(body: "", status: 404)
        expect do
          client.post_multipart("http://some.endpoint/some.json", "a" => "123")
        end.to(raise_error(ApiAdaptor::HTTPNotFound))
      end

      it "raises HTTPServerError if the endpoint returns 500" do
        url = "http://some.endpoint/some.json"
        stub_request(:post, url).to_return(body: "", status: 500)
        expect do
          client.post_multipart("http://some.endpoint/some.json", "a" => "123")
        end.to(raise_error(ApiAdaptor::HTTPServerError))
      end
    end
  end

  describe "#put_multipart" do
    it "can post multipart responses" do
      url = "http://some.endpoint/some.json"
      stub_request(:put, url).with(headers: { "Content-Type" => %r{multipart/form-data; boundary=----RubyFormBoundary\w+} }) do |request|
        request.body =~ /------RubyFormBoundary\w+\r\nContent-Disposition: form-data; name="a"\r\n\r\n123\r\n------RubyFormBoundary\w+--\r\n/
      end.to_return(body: "{\"b\": \"1\"}", status: 200)
      response = client.put_multipart("http://some.endpoint/some.json", "a" => "123")
      expect(response["b"]).to(eq("1"))
    end

    describe "when encountering a HTTP error" do
      it "raises HTTPNotFound if the endpoint returns 404" do
        url = "http://some.endpoint/some.json"
        stub_request(:put, url).to_return(body: "", status: 404)
        expect do
          client.put_multipart("http://some.endpoint/some.json", "a" => "123")
        end.to(raise_error(ApiAdaptor::HTTPNotFound))
      end

      it "raises HTTPServerError if the endpoint returns 500" do
        url = "http://some.endpoint/some.json"
        stub_request(:put, url).to_return(body: "", status: 500)
        expect do
          client.put_multipart("http://some.endpoint/some.json", "a" => "123")
        end.to(raise_error(ApiAdaptor::HTTPServerError))
      end
    end

    it "does not send content type header for multipart" do
      expect(RestClient::Request).to receive(:execute).with(hash_including(headers: hash_not_including("Content-Type")))
      client.put_multipart("http://example.com", {})
    end
  end

  describe "redirect limits" do
    let(:urls) { (0..4).map { |i| "http://some.endpoint/hop#{i}.json" } }

    def chain(hops)
      hops.times { |i| stub_request(:get, urls[i]).to_return(status: 302, headers: { "Location" => urls[i + 1] }) }
      stub_request(:get, urls[hops]).to_return(body: "{\"a\": 1}", status: 200)
    end

    it "follows exactly max_redirects redirects" do
      chain(2)
      client = described_class.new(max_redirects: 2)
      expect(client.get_json(urls[0])["a"]).to(eq(1))
      urls[0..2].each { |url| assert_requested(:get, url, times: 1) }
    end

    it "raises TooManyRedirects on the next redirect, without requesting its target" do
      chain(3)
      client = described_class.new(max_redirects: 2)
      expect { client.get_json(urls[0]) }.to(raise_error(ApiAdaptor::TooManyRedirects, /max 2/))
      urls[0..2].each { |url| assert_requested(:get, url, times: 1) }
      assert_not_requested(:get, urls[3])
    end

    it "defaults to 3 redirects" do
      chain(4)
      expect { client.get_json(urls[0]) }.to(raise_error(ApiAdaptor::TooManyRedirects, /max 3/))
      assert_not_requested(:get, urls[4])
    end

    it "reads a max_redirects that is not a number as 0" do
      chain(1)
      client = described_class.new(max_redirects: "none")
      expect { client.get_json(urls[0]) }.to(raise_error(ApiAdaptor::TooManyRedirects, /max 0/))
    end

    it "treats a negative max_redirects as 0" do
      chain(1)
      client = described_class.new(max_redirects: -1)
      expect { client.get_json(urls[0]) }.to(raise_error(ApiAdaptor::TooManyRedirects, /max 0/))
      assert_not_requested(:get, urls[1])
    end

    it "accepts max_redirects as a string" do
      chain(1)
      client = described_class.new(max_redirects: "1")
      expect(client.get_json(urls[0])["a"]).to(eq(1))
    end

    [304, 305, 306].each do |status|
      it "does not follow a #{status} response" do
        stub_request(:get, urls[0]).to_return(status: status, headers: { "Location" => urls[1] })
        expect { client.get_json(urls[0]) }.to(raise_error(ApiAdaptor::HTTPErrorResponse))
        assert_not_requested(:get, urls[1])
      end
    end
  end

  describe "timeouts and connection errors" do
    let(:url) { "http://some.endpoint/some.json" }
    let(:log) { StringIO.new }
    let(:client) { described_class.new(logger: Logger.new(log)) }

    it "passes the default 4 second timeout to rest-client for reads and connections" do
      expect(RestClient::Request).to receive(:execute)
        .with(hash_including(timeout: 4, open_timeout: 4))
        .and_return(double(body: "{}", code: 200, headers: {}))
      client.get_json(url)
    end

    it "passes a custom timeout to rest-client for reads and connections" do
      client = described_class.new(timeout: 10)
      expect(RestClient::Request).to receive(:execute)
        .with(hash_including(timeout: 10, open_timeout: 10))
        .and_return(double(body: "{}", code: 200, headers: {}))
      client.get_json(url)
    end

    it "raises TimedOutException for a 408 response" do
      stub_request(:get, url).to_return(status: 408)
      expect { client.get_json(url) }.to(raise_error(ApiAdaptor::TimedOutException))
    end

    it "raises TimedOutException and logs a read timeout" do
      stub_request(:get, url).to_raise(RestClient::Exceptions::ReadTimeout)
      expect { client.get_json(url) }.to(raise_error(ApiAdaptor::TimedOutException))
      expect(log.string).to include('"status":"timeout"')
    end

    it "raises TimedOutException and logs a timeout rest-client did not wrap" do
      allow(RestClient::Request).to receive(:execute).and_raise(Timeout::Error, "execution expired")
      expect { client.get_json(url) }.to(raise_error(ApiAdaptor::TimedOutException, "execution expired"))
      expect(log.string).to include('"status":"timeout"')
    end

    it "raises TimedOutException and logs a connection reset" do
      stub_request(:get, url).to_raise(Errno::ECONNRESET)
      expect { client.get_json(url) }.to(raise_error(ApiAdaptor::TimedOutException))
      expect(log.string).to include('"status":"connection_reset"')
    end

    it "logs a refused connection and names the URL" do
      stub_request(:get, url).to_raise(Errno::ECONNREFUSED)
      expect { client.get_json(url) }.to(raise_error(ApiAdaptor::EndpointNotFound, "Could not connect to #{url}"))
      expect(log.string).to include('"status":"refused"')
    end

    it "raises InvalidUrl and logs it when rest-client cannot parse the URL" do
      # "a:b" parses as a URI, but rest-client prefixes http:// to it, and
      # "http://a:b" has an invalid port.
      expect { client.get_json("a:b") }.to(raise_error(ApiAdaptor::InvalidUrl))
      expect(log.string).to include('"status":"invalid_uri"')
    end

    it "logs a socket error" do
      stub_request(:get, url).to_raise(SocketError)
      expect { client.get_json(url) }.to(raise_error(ApiAdaptor::SocketErrorException))
      expect(log.string).to include('"status":"socket_error"')
    end
  end

  describe "HTTP error responses" do
    let(:url) { "http://some.endpoint/some.json" }

    # raise_error(Class) also matches subclasses, so compare the class exactly.
    {
      400 => ApiAdaptor::HTTPBadRequest,
      401 => ApiAdaptor::HTTPUnauthorized,
      403 => ApiAdaptor::HTTPForbidden,
      404 => ApiAdaptor::HTTPNotFound,
      409 => ApiAdaptor::HTTPConflict,
      410 => ApiAdaptor::HTTPGone,
      413 => ApiAdaptor::HTTPPayloadTooLarge,
      418 => ApiAdaptor::HTTPClientError,
      422 => ApiAdaptor::HTTPUnprocessableEntity,
      429 => ApiAdaptor::HTTPTooManyRequests,
      499 => ApiAdaptor::HTTPClientError,
      500 => ApiAdaptor::HTTPInternalServerError,
      501 => ApiAdaptor::HTTPServerError,
      502 => ApiAdaptor::HTTPBadGateway,
      503 => ApiAdaptor::HTTPUnavailable,
      504 => ApiAdaptor::HTTPGatewayTimeout,
      599 => ApiAdaptor::HTTPServerError
    }.each do |status, error_class|
      it "raises exactly #{error_class} for #{status}" do
        stub_request(:get, url).to_return(status: status, body: "")
        expect { client.get_json(url) }.to(raise_error { |error| expect(error.class).to(eq(error_class)) })
      end
    end

    it "raises exactly HTTPErrorResponse for a status outside 400 to 599" do
      stub_request(:get, url).to_return(status: 304)
      expect { client.get_json(url) }.to(raise_error { |error| expect(error.class).to(eq(ApiAdaptor::HTTPErrorResponse)) })
    end

    it "carries the status code, raw body, parsed details and URL" do
      body = { "error" => { "message" => "nope" } }.to_json
      stub_request(:get, url).to_return(status: 422, body: body)
      expect { client.get_json(url) }.to(raise_error(ApiAdaptor::HTTPUnprocessableEntity) do |error|
        expect(error.code).to(eq(422))
        expect(error.http_body).to(eq(body))
        expect(error.error_details).to(eq(JSON.parse(body)))
        expect(error.message).to(eq("URL: #{url}\nResponse body:\n#{body}"))
      end)
    end

    it "leaves error_details nil when the body is not JSON" do
      stub_request(:get, url).to_return(status: 500, body: "<html>oops</html>")
      expect { client.get_json(url) }.to(raise_error(ApiAdaptor::HTTPInternalServerError) do |error|
        expect(error.error_details).to(be_nil)
        expect(error.http_body).to(eq("<html>oops</html>"))
      end)
    end
  end

  describe "log entries and error messages" do
    let(:url) { "http://some.endpoint/some.json" }
    let(:log) { StringIO.new }
    let(:client) { described_class.new(logger: Logger.new(log)) }

    def log_entries
      log.string.lines.filter_map { |line| line[/\{.*\}/] }.map { |json| JSON.parse(json) }
    end

    def ok_response
      double(body: "{}", code: 200, headers: {})
    end

    it "logs the start of each request at debug level" do
      stub_request(:get, url).to_return(status: 200, body: "{}")
      client.get_json(url)
      entry = log_entries.first
      expect(entry).to include("request_uri" => url, "action" => "start")
      expect(entry["start_time"]).to be_a(Float)
    end

    it "logs a connection failure with the error's class, message and timing" do
      stub_request(:get, url).to_raise(Errno::ECONNREFUSED.new("nobody home"))
      expect { client.get_json(url) }.to raise_error(ApiAdaptor::EndpointNotFound)
      entry = log_entries.last
      expect(entry).to include("request_uri" => url, "status" => "refused",
                               "error_class" => "Errno::ECONNREFUSED",
                               "error_message" => "Connection refused - nobody home")
      expect(entry["start_time"]).to be_a(Float)
      expect(entry["end_time"]).to be_a(Float)
    end

    it "logs an error response with its status, body and timing" do
      stub_request(:get, url).to_return(status: 500, body: "oops")
      expect { client.get_json(url) }.to raise_error(ApiAdaptor::HTTPInternalServerError)
      entry = log_entries.last
      expect(entry).to include("request_uri" => url, "status" => 500, "body" => "oops")
      expect(entry["end_time"]).to be_a(Float)
    end

    it "logs the status of a rest-client error that has no response" do
      allow(RestClient::Request).to receive(:execute).and_raise(RestClient::Exception.new(nil, 599))
      expect { client.get_json(url) }.to raise_error(ApiAdaptor::HTTPErrorResponse)
      expect(log_entries.last).to include("status" => 599)
    end

    it "logs a null status for an error response with no status code" do
      allow(RestClient::Request).to receive(:execute).and_raise(RestClient::ExceptionWithResponse.new(nil, nil))
      expect { client.get_json(url) }.to raise_error(ApiAdaptor::HTTPErrorResponse)
      expect(log_entries.last).to include("status" => nil)
      expect(log_entries.last).to have_key("status")
    end

    it "logs a refused cross-origin redirect with the redirect's status" do
      client = described_class.new(allow_cross_origin_redirects: false, logger: Logger.new(log))
      stub_request(:get, url).to_return(status: 302, headers: { "Location" => "http://other.endpoint/" })
      expect { client.get_json(url) }.to raise_error(ApiAdaptor::HTTPErrorResponse)
      expect(log_entries.last).to include("request_uri" => url, "status" => 302)
    end

    it "logs an unparseable Location against the URL that sent it" do
      stub_request(:get, url).to_return(status: 302, headers: { "Location" => "http://exa mple.com/" })
      expect { client.get_json(url) }.to raise_error(ApiAdaptor::InvalidUrl)
      expect(log_entries.last).to include("request_uri" => url, "status" => "invalid_uri")
    end

    it "logs one exact entry when TLS verification is turned off" do
      client = described_class.new(verify_ssl: false, logger: Logger.new(log))
      allow(RestClient::Request).to receive(:execute).and_return(ok_response)
      client.get_json("https://some.endpoint/some.json")
      expect(log_entries).to include(
        "status" => "tls_verification_disabled",
        "message" => "TLS certificate verification is turned off for this client (verify_ssl: false)"
      )
    end

    it "explains and logs an unparseable request URL" do
      bad_url = "http://exa mple.com/"
      message = begin
        URI.parse(bad_url)
      rescue URI::InvalidURIError => e
        e.message
      end
      expect { client.get_json(bad_url) }.to raise_error(ApiAdaptor::InvalidUrl, message)
      expect(log_entries.last).to include("request_uri" => bad_url, "status" => "invalid_uri")
    end

    it "passes on rest-client's message for a 408 response" do
      stub_request(:get, url).to_return(status: 408)
      expect { client.get_json(url) }.to raise_error(ApiAdaptor::TimedOutException, "408 Request Timeout")
    end

    it "names the URL whose redirect had no Location" do
      stub_request(:get, url).to_return(status: 302)
      expect { client.get_json(url) }.to raise_error(
        ApiAdaptor::RedirectLocationMissing, "Redirect response missing Location header for #{url}"
      )
    end

    it "treats a blank Location as missing" do
      stub_request(:get, url).to_return(status: 302, headers: { "Location" => " " })
      expect { client.get_json(url) }.to raise_error(ApiAdaptor::RedirectLocationMissing)
    end

    it "names the original URL when there are too many redirects" do
      stub_request(:get, url).to_return(status: 302, headers: { "Location" => "http://some.endpoint/next.json" })
      stub_request(:get, "http://some.endpoint/next.json")
        .to_return(status: 302, headers: { "Location" => url })
      expect { client.get_json(url) }.to raise_error(
        ApiAdaptor::TooManyRedirects, "Too many redirects (max 3) while requesting #{url}"
      )
    end
  end

  describe "redirects for HEAD requests" do
    # No public method makes a HEAD request yet, so this goes through
    # do_request to pin down that HEAD redirects are followed like GET.
    it "follows them" do
      stub_request(:head, "http://some.endpoint/a").to_return(status: 302, headers: { "Location" => "/b" })
      stub_request(:head, "http://some.endpoint/b").to_return(status: 200)
      expect(described_class.new.send(:do_request, :head, "http://some.endpoint/a", nil).code).to eq(200)
    end
  end

  describe "credentials and bodies in logs and errors" do
    let(:url) { "http://bob:hunter2@some.endpoint/some.json?api_key=secret&page=2" }
    let(:redacted) { "http://[REDACTED]@some.endpoint/some.json?api_key=[REDACTED]&page=2" }
    # rest-client sends user:password@ as a Basic auth header, so the
    # request it makes has no userinfo in its URL.
    let(:sent_url) { "http://some.endpoint/some.json?api_key=secret&page=2" }
    let(:log) { StringIO.new }
    let(:client) { described_class.new(logger: Logger.new(log)) }

    def log_entries
      log.string.lines.filter_map { |line| line[/\{.*\}/] }.map { |json| JSON.parse(json) }
    end

    it "logs request URLs with credentials redacted" do
      stub_request(:get, sent_url).to_return(status: 200, body: "{}")
      client.get_json(url)
      expect(log_entries.first["request_uri"]).to eq(redacted)
      expect(log.string).not_to include("secret", "hunter2")
    end

    it "redacts credentials in exception messages that name the URL" do
      stub_request(:get, sent_url).to_raise(Errno::ECONNREFUSED)
      expect { client.get_json(url) }.to raise_error(ApiAdaptor::EndpointNotFound, "Could not connect to #{redacted}")
    end

    it "redacts credentials in the error message of an unparseable URL" do
      bad_url = "http://some endpoint/x?token=secret"
      expect { client.get_json(bad_url) }.to raise_error(ApiAdaptor::InvalidUrl) do |error|
        expect(error.message).not_to include("secret")
      end
      expect(log.string).not_to include("secret")
    end

    it "redacts the URL in the message of an HTTP error" do
      stub_request(:get, sent_url).to_return(status: 404, body: "nope")
      expect { client.get_json(url) }.to raise_error(ApiAdaptor::HTTPNotFound, "URL: #{redacted}\nResponse body:\nnope")
    end

    it "redacts the URL in the message of an HTTP error from get_raw" do
      stub_request(:get, sent_url).to_return(status: 404, body: "nope")
      expect { client.get_raw(url) }.to raise_error(ApiAdaptor::HTTPNotFound, "URL: #{redacted}\nResponse body:\nnope")
    end

    it "redacts the URL in the message of a redirect with no Location" do
      stub_request(:get, sent_url).to_return(status: 302)
      expect { client.get_json(url) }.to raise_error(
        ApiAdaptor::RedirectLocationMissing, "Redirect response missing Location header for #{redacted}"
      )
    end

    it "redacts the URL in the message of too many redirects" do
      client = described_class.new(logger: Logger.new(log), max_redirects: 0)
      stub_request(:get, sent_url).to_return(status: 302, headers: { "Location" => "/next" })
      expect { client.get_json(url) }.to raise_error(
        ApiAdaptor::TooManyRedirects, "Too many redirects (max 0) while requesting #{redacted}"
      )
    end

    it "redacts extra query parameters named in redact_params" do
      client = described_class.new(logger: Logger.new(log), redact_params: ["tenant"])
      stub_request(:get, "http://some.endpoint/x?tenant=acme").to_return(status: 200, body: "{}")
      client.get_json("http://some.endpoint/x?tenant=acme")
      expect(log_entries.first["request_uri"]).to eq("http://some.endpoint/x?tenant=[REDACTED]")
    end

    context "with a long error body" do
      let(:url) { "http://some.endpoint/some.json" }

      def body = "x" * 600

      before { stub_request(:get, url).to_return(status: 500, body: body) }

      it "logs only the first 500 bytes by default" do
        expect { client.get_json(url) }.to raise_error(ApiAdaptor::HTTPInternalServerError)
        expect(log_entries.last["body"]).to eq("#{"x" * 500}... (600 bytes in total)")
      end

      it "puts only the first 500 bytes in the exception message, and all of it in http_body" do
        expect { client.get_json(url) }.to raise_error(ApiAdaptor::HTTPInternalServerError) do |error|
          expect(error.message).to eq("URL: #{url}\nResponse body:\n#{"x" * 500}... (600 bytes in total)")
          expect(error.http_body).to eq(body)
        end
      end

      it "leaves the body out when max_logged_body_size is 0" do
        client = described_class.new(logger: Logger.new(log), max_logged_body_size: 0)
        expect { client.get_json(url) }.to raise_error(ApiAdaptor::HTTPInternalServerError) do |error|
          expect(error.message).to eq("URL: #{url}\nResponse body:\n")
        end
        expect(log_entries.last).to include("body" => nil)
      end

      it "leaves the body out when max_logged_body_size is negative" do
        client = described_class.new(logger: Logger.new(log), max_logged_body_size: -1)
        expect { client.get_json(url) }.to raise_error(ApiAdaptor::HTTPInternalServerError) do |error|
          expect(error.message).to eq("URL: #{url}\nResponse body:\n")
        end
        expect(log_entries.last).to include("body" => nil)
      end

      it "keeps the whole body when max_logged_body_size is nil" do
        client = described_class.new(logger: Logger.new(log), max_logged_body_size: nil)
        expect { client.get_json(url) }.to raise_error(ApiAdaptor::HTTPInternalServerError)
        expect(log_entries.last["body"]).to eq(body)
      end

      it "applies the same limit to get_raw errors" do
        expect { client.get_raw(url) }.to raise_error(ApiAdaptor::HTTPInternalServerError) do |error|
          expect(error.message).to end_with("... (600 bytes in total)")
        end
      end
    end
  end

  describe "request options passed to rest-client" do
    def ok_response
      double(body: "{}", code: 200, headers: {})
    end

    it "turns off rest-client's own redirect following" do
      expect(RestClient::Request).to receive(:execute).with(hash_including(max_redirects: 0)).and_return(ok_response)
      client.get_json("http://some.endpoint/some.json")
    end

    it "sends no Authorization header when bearer_token is nil" do
      client = described_class.new(bearer_token: nil)
      expect(RestClient::Request).to receive(:execute) do |params|
        expect(params[:headers].keys.map(&:to_s)).not_to include("Authorization")
        ok_response
      end
      client.get_json("http://some.endpoint/some.json")
    end

    it "does not pass ssl_ca_file unless one is set" do
      client = described_class.new(ssl_ca_file: nil)
      expect(RestClient::Request).to receive(:execute).with(hash_not_including(:ssl_ca_file)).and_return(ok_response)
      client.get_json("https://some.endpoint/some.json")
    end
  end

  describe "response size limit" do
    let(:url) { "http://some.endpoint/some.json" }
    let(:log) { StringIO.new }

    def log_entries
      log.string.lines.filter_map { |line| line[/\{.*\}/] }.map { |json| JSON.parse(json) }
    end

    it "reads up to 10 MB by default" do
      expect(RestClient::Request).to receive(:execute)
        .with(hash_including(max_response_size: 10 * 1024 * 1024))
        .and_return(double(body: "{}", code: 200, headers: {}))
      described_class.new.get_json(url)
    end

    it "accepts a body at the limit" do
      stub_request(:get, url).to_return(status: 200, body: "[#{"1," * 9}1]")
      expect(described_class.new(max_response_size: 21).get_json(url).to_hash.size).to eq(10)
    end

    it "raises ResponseTooLarge and logs it for a body over the limit" do
      stub_request(:get, url).to_return(status: 200, body: "x" * 101)
      client = described_class.new(max_response_size: 100, logger: Logger.new(log))
      expect { client.get_json(url) }.to raise_error(
        ApiAdaptor::ResponseTooLarge, "Response body is larger than max_response_size (100 bytes): it passed it"
      )
      expect(log_entries.last).to include("request_uri" => url, "status" => "response_too_large",
                                          "error_class" => "ApiAdaptor::ResponseTooLarge")
    end

    it "accepts a declared Content-Length at the limit" do
      stub_request(:get, url).to_return(status: 200, body: "x" * 100, headers: { "Content-Length" => "100" })
      expect(described_class.new(max_response_size: 100).get_raw(url).body.size).to eq(100)
    end

    it "refuses a declared Content-Length over the limit" do
      stub_request(:get, url).to_return(status: 200, body: "x" * 101, headers: { "Content-Length" => "101" })
      expect { described_class.new(max_response_size: 100).get_raw(url) }.to raise_error(
        ApiAdaptor::ResponseTooLarge, "Response body is larger than max_response_size (100 bytes): it declares 101 bytes"
      )
    end

    # ApiAdaptor::LimitedRequest is private, but these pin down how it
    # behaves for the rest-client options JsonClient does not use. Its
    # specs live here so mutant runs all the size-limit specs against it.
    it "reads the whole body through LimitedRequest when no limit is given" do
      stub_request(:get, url).to_return(status: 200, body: "x" * 50)
      expect(ApiAdaptor::LimitedRequest.execute(method: :get, url:).body).to eq("x" * 50)
    end

    it "hands the body LimitedRequest read to a block_response" do
      stub_request(:get, url).to_return(status: 200, body: "x" * 50)
      seen = nil
      ApiAdaptor::LimitedRequest.execute(method: :get, url:, max_response_size: 100, block_response: ->(r) { seen = r.body })
      expect(seen).to eq("x" * 50)
    end

    it "applies the limit to error responses too" do
      stub_request(:get, url).to_return(status: 404, body: "x" * 101)
      expect { described_class.new(max_response_size: 100).get_json(url) }
        .to raise_error(ApiAdaptor::ResponseTooLarge)
    end

    it "applies the limit to get_raw" do
      stub_request(:get, url).to_return(status: 200, body: "x" * 101)
      expect { described_class.new(max_response_size: 100).get_raw(url) }
        .to raise_error(ApiAdaptor::ResponseTooLarge)
    end

    it "turns the limit off with max_response_size: nil" do
      stub_request(:get, url).to_return(status: 200, body: "x" * 101)
      expect(described_class.new(max_response_size: nil).get_raw(url).body.size).to eq(101)
    end

    context "with a real server" do
      # WebMock reads a real response's whole body before handing it on,
      # which would hide whether the client stops reading early, so these
      # examples run with WebMock's Net::HTTP patches removed.
      around do |example|
        WebMock.disable!
        example.run
      ensure
        WebMock.enable!
      end

      # Serves one response, then closes. Returns the URL and the thread.
      def serve(response)
        server = TCPServer.new("127.0.0.1", 0)
        thread = Thread.new { answer_once(server, response) }
        ["http://127.0.0.1:#{server.addr[1]}/", thread]
      end

      def answer_once(server, response)
        conn = server.accept
        nil while (line = conn.gets) && line != "\r\n"
        response.call(conn)
      rescue IOError, SystemCallError
        nil
      ensure
        conn&.close
        server.close
      end

      it "refuses a declared Content-Length over the limit without waiting for the body" do
        url, thread = serve(lambda do |conn|
          conn.write("HTTP/1.1 200 OK\r\nContent-Length: 1000000\r\n\r\n")
          sleep 5 # never sends the body
        end)
        client = described_class.new(max_response_size: 1000, timeout: 2)
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

        expect { client.get_raw(url) }.to raise_error(ApiAdaptor::ResponseTooLarge, /declares 1000000 bytes/)
        expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 1
        thread.kill
      end

      it "stops reading a streamed body with no Content-Length once it passes the limit" do
        sent = 0
        url, thread = serve(lambda do |conn|
          conn.write("HTTP/1.1 200 OK\r\nConnection: close\r\n\r\n")
          # Far more than a socket buffer holds, so the writes can only all
          # succeed if the client keeps reading.
          5000.times do
            conn.write("x" * 10_240)
            sent += 10_240
          end
        end)
        client = described_class.new(max_response_size: 10 * 1024)

        expect { client.get_raw(url) }.to raise_error(ApiAdaptor::ResponseTooLarge, /passed it/)
        thread.join(2)
        expect(sent).to be < 5000 * 10_240
      end
    end
  end
end
