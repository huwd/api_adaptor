# frozen_string_literal: true

require "api_adaptor/list_response"
require "api_adaptor/base"

RSpec.describe ApiAdaptor::ListResponse do
  describe "accessing results" do
    it "allows Enumerable access to the results array" do
      data = {
        "results" => %w[foo bar baz],
        "total" => 3,
        "_response_info" => {
          "status" => "ok"
        }
      }
      response = described_class.new(double(body: data.to_json), nil)

      expect(response.first).to eq "foo"
      expect(response.to_a).to eq %w[foo bar baz]
      expect(response.any?).to be_truthy
    end

    it "handles an empty result set" do
      data = {
        "results" => [],
        "total" => 0,
        "_response_info" => {
          "status" => "ok"
        }
      }
      response = described_class.new(double(body: data.to_json), nil)

      expect(response.to_a).to eq []
      expect(response.none?).to be_truthy
    end
  end

  describe "handling pagination" do
    before do
      page1 = {
        "results" => %w[foo1 bar1],
        "total" => 6,
        "current_page" => 1,
        "pages" => 3,
        "page_size" => 2,
        "_response_info" => {
          "status" => "ok",
          "links" => [
            { "href" => "http://www.example.com/2", "rel" => "next" },
            { "href" => "http://www.example.com/1", "rel" => "self" }
          ]
        }
      }
      page2 = {
        "results" => %w[foo2 bar2],
        "total" => 6,
        "current_page" => 2,
        "pages" => 3,
        "page_size" => 2,
        "_response_info" => {
          "status" => "ok",
          "links" => [
            { "href" => "http://www.example.com/1", "rel" => "previous" },
            { "href" => "http://www.example.com/3", "rel" => "next" },
            { "href" => "http://www.example.com/2", "rel" => "self" }
          ]
        }
      }
      page3 = {
        "results" => %w[foo3 bar3],
        "total" => 6,
        "current_page" => 3,
        "pages" => 3,
        "page_size" => 2,
        "_response_info" => {
          "status" => "ok",
          "links" => [
            { "href" => "http://www.example.com/2", "rel" => "previous" },
            { "href" => "http://www.example.com/3", "rel" => "self" }
          ]
        }
      }
      @p1_response = double(
        body: page1.to_json,
        status: 200,
        request: double(url: "http://www.example.com/1"),
        headers: {
          link: '<http://www.example.com/1>; rel="self", <http://www.example.com/2>; rel="next"'
        }
      )
      @p2_response = double(
        body: page2.to_json,
        status: 200,
        request: double(url: "http://www.example.com/2"),
        headers: {
          link: '<http://www.example.com/2>; rel="self", <http://www.example.com/3>; rel="next", <http://www.example.com/1>; rel="previous"'
        }
      )
      @p3_response = double(
        body: page3.to_json,
        status: 200,
        request: double(url: "http://www.example.com/3"),
        headers: {
          link: '<http://www.example.com/3>; rel="self", <http://www.example.com/1>; rel="previous"'
        }
      )

      @client = double
      allow(@client).to receive(:get_list).with("http://www.example.com/1").and_return(described_class.new(
                                                                                         @p1_response, @client
                                                                                       ))
      allow(@client).to receive(:get_list).with("http://www.example.com/2").and_return(described_class.new(
                                                                                         @p2_response, @client
                                                                                       ))
      allow(@client).to receive(:get_list).with("http://www.example.com/3").and_return(described_class.new(
                                                                                         @p3_response, @client
                                                                                       ))
    end

    describe "accessing next page" do
      it "allows accessing the next page" do
        resp = described_class.new(@p1_response, @client)
        expect(resp.next_page?).to be_truthy
        expect(resp.next_page["results"]).to eq %w[foo2 bar2]
      end

      it "returns nil with no next page" do
        resp = described_class.new(@p3_response, @client)
        expect(resp.next_page?).to be_falsy
        expect(resp.next_page).to be_nil
      end

      it "memoizes the next_page" do
        resp = described_class.new(@p1_response, @client)
        first_call = resp.next_page

        allow(@client).to receive(:get_list).with("http://www.example.com/2").and_return(described_class.new(
                                                                                           @p2_response, @client
                                                                                         ))
        second_call = resp.next_page
        expect(first_call).to eq second_call
      end
    end

    describe "accessing previous page" do
      it "allows accessing the previous page" do
        resp = described_class.new(@p2_response, @client)
        expect(resp.previous_page?).to be_truthy
        expect(resp.previous_page["results"]).to eq %w[foo1 bar1]
      end

      it "returns nil with no previous page" do
        resp = described_class.new(@p1_response, @client)
        expect(resp.previous_page?).to be_falsy
        expect(resp.previous_page).to be_nil
      end

      it "memoizes the previous_page" do
        resp = described_class.new(@p2_response, @client)
        first_call = resp.previous_page

        allow(@client).to receive(:get_list).with("http://www.example.com/1").and_return(described_class.new(
                                                                                           @p1_response, @client
                                                                                         ))
        second_call = resp.previous_page
        expect(first_call).to eq second_call
      end
    end

    describe "accessing content across all pages" do
      before do
        @response = described_class.new(@p1_response, @client)
      end

      it "allows iteration across multiple pages" do
        expect(@response.with_subsequent_pages.count).to eq 6
        expect(@response.with_subsequent_pages.to_a).to eq %w[foo1 bar1 foo2 bar2 foo3 bar3]
        expect(@response.with_subsequent_pages.grep(/foo/)).to eq %w[foo1 foo2 foo3]
      end

      it "does not load a page multiple times" do
        allow(@client).to receive(:get_list).with("http://www.example.com/2").once.and_return(described_class.new(
                                                                                                @p2_response, @client
                                                                                              ))
        allow(@client).to receive(:get_list).with("http://www.example.com/3").once.and_return(described_class.new(
                                                                                                @p3_response, @client
                                                                                              ))

        3.times do
          @response.with_subsequent_pages.to_a
        end
      end

      it "works with a non-paginated response" do
        data = {
          "results" => %w[foo1 bar1],
          "total" => 2,
          "_response_info" => {
            "status" => "ok"
          }
        }
        response = described_class.new(double(body: data.to_json, status: 200, headers: {}, request: double(url: "http://www.example.com/1")), nil)

        expect(response.with_subsequent_pages.to_a).to eq %w[foo1 bar1]
      end
    end
  end

  describe "following page links to other origins" do
    let(:api) { ApiAdaptor::Base.new("http://example.com", bearer_token: "abc123") }
    let(:list) { "http://example.com/list" }

    def page(results, link = nil)
      headers = { "Content-Type" => "application/json" }
      headers["Link"] = link if link
      { body: { "results" => results }.to_json, headers: headers }
    end

    it "refuses a next link to another origin without requesting it" do
      stub_request(:get, list).to_return(page([1], '<http://other.example/next>; rel="next"'))
      other = stub_request(:get, "http://other.example/next")

      expect { api.get_list(list).with_subsequent_pages.to_a }
        .to raise_error(
          ApiAdaptor::CrossOriginLink,
          "Refusing to follow next link to http://other.example/next: it leaves the origin of #{list}"
        )
      expect(other).not_to have_been_requested
    end

    it "refuses a previous link to another origin" do
      stub_request(:get, list).to_return(page([1], '<http://other.example/>; rel="previous"'))
      expect { api.get_list(list).previous_page }.to raise_error(ApiAdaptor::CrossOriginLink)
    end

    it "treats a change of scheme or port as another origin" do
      stub_request(:get, list).to_return(page([1], '<https://example.com/list?page=2>; rel="next"'))
      expect { api.get_list(list).next_page }.to raise_error(ApiAdaptor::CrossOriginLink)
    end

    it "refuses links back to a host the list was redirected to" do
      stub_request(:get, list).to_return(status: 302, headers: { "Location" => "http://other.example/list" })
      stub_request(:get, "http://other.example/list")
        .to_return(page([1], '<http://other.example/list?page=2>; rel="next"'))
      page2 = stub_request(:get, "http://other.example/list?page=2")

      expect { api.get_list(list).next_page }.to raise_error(ApiAdaptor::CrossOriginLink)
      expect(page2).not_to have_been_requested
    end

    it "resolves a relative link against the page's URL" do
      stub_request(:get, list).to_return(page([1], '</list?page=2>; rel="next"'))
      stub_request(:get, "#{list}?page=2").to_return(page([2]))

      expect(api.get_list(list).with_subsequent_pages.to_a).to eq([1, 2])
      assert_requested(:get, "#{list}?page=2", headers: { "Authorization" => "Bearer abc123" })
    end

    it "stops when a next link returns to a page already fetched" do
      stub_request(:get, list).to_return(page([1], '</list?page=2>; rel="next"'))
      stub_request(:get, "#{list}?page=2").to_return(page([2], '</list>; rel="next"'))

      expect(api.get_list(list).with_subsequent_pages.to_a).to eq([1, 2])
      assert_requested(:get, list, times: 1)
    end

    it "stops when a later page links to itself" do
      stub_request(:get, list).to_return(page([1], '</list?page=2>; rel="next"'))
      stub_request(:get, "#{list}?page=2").to_return(page([2], '</list?page=2>; rel="next"'))

      expect(api.get_list(list).with_subsequent_pages.to_a).to eq([1, 2])
      assert_requested(:get, "#{list}?page=2", times: 1)
    end

    ["https://example.com:80/list?page=2", "http://example.com:8080/list?page=2"].each do |other_origin|
      it "refuses a link to #{other_origin}, which has a different scheme or port" do
        stub_request(:get, list).to_return(page([1], "<#{other_origin}>; rel=\"next\""))
        expect { api.get_list(list).next_page }.to raise_error(ApiAdaptor::CrossOriginLink)
      end
    end

    it "passes options such as web_urls_relative_to on to Response" do
      raw = double(body: { "results" => [{ "web_url" => "http://example.com/a" }] }.to_json, headers: {})
      list = described_class.new(raw, nil, web_urls_relative_to: "http://example.com")
      expect(list.results.first["web_url"]).to eq("/a")
    end

    it "raises InvalidUrl for a link that does not parse" do
      stub_request(:get, list).to_return(page([1], '<http://exa mple.com/>; rel="next"'))
      expect { api.get_list(list).next_page }.to raise_error(ApiAdaptor::InvalidUrl, /exa mple/)
    end
  end
end
