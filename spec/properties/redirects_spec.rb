# frozen_string_literal: true

require "spec_helper"
require "support/property_helper"

# See parsers_spec.rb for why these are described with strings, and why
# the generators are passed to Rantly as values.
RSpec.describe "Property: redirect handling", :property do
  # Origins a redirect chain can visit. Some are the same origin written
  # differently; others differ by a single part.
  def origins
    %w[
      http://example.com http://example.com:80 HTTP://example.com https://example.com https://example.com:443
      http://example.com:8080 http://EXAMPLE.com http://example.com. http://other.example https://other.example
      http://[::1]:8080 http://user@example.com
    ]
  end

  # Credentials in the forms a caller might pass them.
  def credential_sources
    [
      [:bearer_token], [:basic_auth],
      [:header, "Authorization"], [:header, "authorization"], %i[header Authorization],
      [:header, "PROXY-AUTHORIZATION"], %i[header proxy_authorization], [:header, "Cookie"], %i[header cookie]
    ]
  end

  # The caller's secrets, as they appear in request headers. A Location
  # with user@ in it makes rest-client send Basic auth for that user, but
  # those credentials come from the redirect, not the caller.
  def caller_secrets_in(request)
    request.headers.values & ["Bearer t0ken", "Basic #{["u:p"].pack("m0")}", "secret"]
  end

  # The origin a browser would use: scheme and host ignore case, and a
  # default port is the same as no port.
  def origin(url)
    uri = URI.parse(url)
    [uri.scheme.downcase, uri.host.downcase, uri.port]
  end

  def client_and_headers(source, name, forward)
    options = { forward_auth_on_cross_origin_redirects: forward }
    case source
    when :bearer_token then [ApiAdaptor::JsonClient.new(**options, bearer_token: "t0ken"), {}]
    when :basic_auth then [ApiAdaptor::JsonClient.new(**options, basic_auth: { user: "u", password: "p" }), {}]
    else [ApiAdaptor::JsonClient.new(**options), { name => "secret" }]
    end
  end

  def record_requests
    requests = []
    WebMock.after_request { |request, _response| requests << request }
    requests
  end

  # Stubs a redirect chain through the given origins, each hop on its own
  # path, and returns the first URL.
  def stub_redirects(chain)
    chain.each_index do |i|
      last = i == chain.size - 1
      response = last ? { status: 200, body: "{}" } : { status: 302, headers: { "Location" => "#{chain[i + 1]}/hop#{i + 1}" } }
      stub_request(:get, %r{/hop#{i}\z}).to_return(response)
    end
    "#{chain.first}/hop0"
  end

  after { WebMock::CallbackRegistry.reset }

  it "never sends credentials to another origin unless told to forward them" do
    all_origins = origins
    sources = credential_sources
    property = property_of { [array(range(1, 4)) { choose(*all_origins) }, choose(*sources), boolean] }

    property.check do |chain, (source, name), forward|
      WebMock.reset!
      requests = record_requests
      client, headers = client_and_headers(source, name, forward)
      client.get_json(stub_redirects(chain), headers)

      expect(caller_secrets_in(requests.first)).not_to be_empty
      leaked = requests.zip(chain).drop(1).reject { |_, base| forward || origin(base) == origin(chain.first) }
                       .select { |request, _| caller_secrets_in(request).any? }
      expect(leaked.map(&:last)).to be_empty
    end
  end

  it "keeps credentials on redirects within one origin, however it is written" do
    property = property_of { array(range(2, 4)) { choose("http://example.com", "http://example.com:80", "HTTP://example.com") } }

    property.check do |chain|
      WebMock.reset!
      requests = record_requests
      ApiAdaptor::JsonClient.new(bearer_token: "t0ken").get_json(stub_redirects(chain))
      expect(requests.map { |r| caller_secrets_in(r) }).to all(eq(["Bearer t0ken"]))
    end
  end

  it "follows a Location to where it resolves, or raises an ApiAdaptor error" do
    locations = [
      "next", "/abs", "../up", "?q=1", "#frag", "//other.example/x", "http://other.example/x", "HTTPS://Other.Example:443/x",
      "ftp://other.example/x", "javascript:alert(1)", "mailto:a@example.com", "data:text/plain,hi", "file:///etc/passwd",
      "http://exa mple.com/", "http://[::1", "/é", "/%zz", "http://例え.jp/", "/#{"a" * 5000}", " /padded ", "\t/tab"
    ]
    start = "http://example.com/a/start"

    property_of { choose(*locations) }.check do |location|
      WebMock.reset!
      requests = record_requests
      stub_request(:any, /.*/).to_return(status: 200, body: "{}")
      stub_request(:get, start).to_return(status: 302, headers: { "Location" => location })

      begin
        ApiAdaptor::JsonClient.new.get_json(start)
        expect(requests.last.uri).to eq(WebMock::Util::URI.normalize_uri(URI.join(start, location.strip).to_s))
      rescue ApiAdaptor::InvalidUrl, ApiAdaptor::TooManyRedirects
        nil # a URL the client refuses, or one that resolves back to start
      end
    end
  end
end
