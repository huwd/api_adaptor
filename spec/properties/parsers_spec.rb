# frozen_string_literal: true

require "spec_helper"
require "support/property_helper"

# Described with strings rather than classes, so that mutant, which picks
# specs by the class or method they describe, keeps using the example
# specs; these properties are slower, and draw new cases with each seed.
#
# Rantly runs each property_of block on its own generator object, where
# these helper methods cannot be seen. So each example takes the values
# and procs it needs into locals first, and the block closes over them;
# a proc runs on the generator with call(...).
RSpec.describe "Property: header and query parsers", :property do
  describe "Response::CacheControl" do
    def directive_name
      proc { array(range(1, 3)) { sized(range(1, 6)) { string(:lower) } }.join("-") }
    end

    def directive_value
      proc { boolean ? true : range(0, 1_000_000).to_s }
    end

    it "gives back the directives it was built from after to_s and parsing again" do
      name = directive_name
      value = directive_value
      property = property_of { dict(range(0, 6)) { [call(name), call(value)] } }

      property.check do |directives|
        built = ApiAdaptor::Response::CacheControl.new.merge!(directives)
        expect(ApiAdaptor::Response::CacheControl.new(built.to_s)).to eq(directives)
      end
    end

    it "reads directive names in any case, with spaces around =" do
      name_gen = directive_name
      property = property_of { [call(name_gen), range(0, 1_000_000), sized(range(0, 3)) { string(:blank) }] }

      property.check do |name, seconds, blanks|
        header = "#{name.upcase}#{blanks}=#{blanks}#{seconds}"
        expect(ApiAdaptor::Response::CacheControl.new(header)).to eq(name => seconds.to_s)
      end
    end

    it "never raises on arbitrary text, and keeps only lower-case names" do
      property_of { sized(range(0, 60)) { string(:ascii) } }.check do |header|
        expect(ApiAdaptor::Response::CacheControl.new(header).keys).to all(match(/\A[-a-z]+\z/))
      end
    end

    it "reads every age as a whole number of seconds or nil, whatever the header says" do
      name = directive_name
      ages = %w[max-age s-maxage r-maxage]
      property = property_of do
        directives = array(range(0, 4)) { [choose(*ages, call(name)), choose(nil, "", "=", "=5", "=abc", "=-1")] }
        directives.map(&:join).join(choose(", ", ",", " "))
      end

      property.check do |header|
        cache_control = ApiAdaptor::Response::CacheControl.new(header)
        ages_read = [cache_control.max_age, cache_control.shared_max_age, cache_control.reverse_max_age]

        expect(ages_read).to all(be_nil.or(be_an(Integer)))
      end
    end
  end

  describe "Base#url_for_slug query strings" do
    # Characters that need escaping or are easy to mishandle in a query
    # string, alongside plain ones.
    def query_text
      tricky = ["a", "Z", "0", " ", "&", "=", "?", "#", "[", "]", "%", "+", "/", ";", "é", "漢", "🙂"]
      proc { array(range(0, 8)) { choose(*tricky) }.join }
    end

    let(:api) { Class.new(ApiAdaptor::Base) { def base_url = endpoint }.new("http://example.com") }

    it "encodes keys and values so URI.decode_www_form gives them back" do
      text = query_text
      property = property_of { dict(range(1, 5)) { [call(text), boolean ? call(text) : array(range(1, 3)) { call(text) }] } }

      property.check do |params|
        expected = params.sort.flat_map { |k, v| v.is_a?(Array) ? v.map { |e| ["#{k}[]", e] } : [[k, v]] }
        expect(URI.decode_www_form(URI.parse(api.url_for_slug("slug", params)).query)).to eq(expected)
      end
    end
  end

  describe "ListResponse Link headers" do
    def list_with_link(header)
      raw = double(body: { "results" => [] }.to_json, headers: { link: header },
                   request: double(url: "http://example.com/items"))
      ApiAdaptor::ListResponse.new(raw, nil)
    end

    it "reports next and previous pages exactly when those rels are present" do
      property = property_of { array(range(0, 5)) { [choose("next", "previous", "first", "last", "self"), range(1, 99)] } }

      property.check do |links|
        list = list_with_link(links.map { |rel, page| "<http://example.com/items?page=#{page}>; rel=\"#{rel}\"" }.join(", "))
        rels = links.map(&:first)
        expect([list.next_page?, list.previous_page?]).to eq([rels.include?("next"), rels.include?("previous")])
      end
    end

    it "never raises on a malformed Link header" do
      property_of { sized(range(0, 80)) { string(:ascii) } }.check do |header|
        list = list_with_link(header)
        expect { [list.next_page?, list.previous_page?] }.not_to raise_error
      end
    end
  end
end
