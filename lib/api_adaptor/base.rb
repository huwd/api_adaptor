# frozen_string_literal: true

require_relative "json_client"
require "cgi"
require_relative "null_logger"
require_relative "list_response"

module ApiAdaptor
  # Base class for building API-specific clients.
  #
  # Provides common functionality for JSON API clients including HTTP method delegation,
  # URL construction, and pagination support. Subclass this to create clients for specific APIs.
  #
  # @example Creating a custom API client
  #   class MyApiClient < ApiAdaptor::Base
  #     def initialize
  #       super("https://api.example.com", bearer_token: "abc123")
  #     end
  #
  #     def get_user(id)
  #       get_json("/users/#{id}")
  #     end
  #
  #     def list_posts(page: 1)
  #       get_list("/posts?page=#{page}")
  #     end
  #   end
  #
  # @example Using default options
  #   ApiAdaptor::Base.default_options = { timeout: 10 }
  #   client = MyApiClient.new  # Inherits 10-second timeout
  #
  # @see JSONClient for underlying HTTP client options
  class Base
    # Raised when an invalid API URL is provided
    class InvalidAPIURL < StandardError
    end

    extend Forwardable

    # Returns the underlying JSONClient instance, creating it if necessary
    #
    # @return [JSONClient] The HTTP client instance
    def client
      @client ||= create_client
    end

    # Creates a new JSONClient with the configured options
    #
    # @return [JSONClient] A new HTTP client instance
    def create_client
      JsonClient.new(options)
    end

    # @!method get_json(url, &block)
    #   Performs a GET request and parses JSON response
    #   @param url [String] The URL to request
    #   @yield [Hash] The parsed JSON response
    #   @return [Response, Object] Response object or yielded value
    #   @see JSONClient#get_json
    #
    # @!method post_json(url, params = {})
    #   Performs a POST request with JSON body
    #   @param url [String] The URL to request
    #   @param params [Hash] Data to send as JSON
    #   @return [Response] Response object
    #   @see JSONClient#post_json
    #
    # @!method put_json(url, params = {})
    #   Performs a PUT request with JSON body
    #   @param url [String] The URL to request
    #   @param params [Hash] Data to send as JSON
    #   @return [Response] Response object
    #   @see JSONClient#put_json
    #
    # @!method patch_json(url, params = {})
    #   Performs a PATCH request with JSON body
    #   @param url [String] The URL to request
    #   @param params [Hash] Data to send as JSON
    #   @return [Response] Response object
    #   @see JSONClient#patch_json
    #
    # @!method delete_json(url, params = {})
    #   Performs a DELETE request
    #   @param url [String] The URL to request
    #   @param params [Hash] Optional data to send as JSON
    #   @return [Response] Response object
    #   @see JSONClient#delete_json
    #
    # @!method get_raw(url)
    #   Performs a GET request and returns raw response
    #   @param url [String] The URL to request
    #   @return [RestClient::Response] Raw response object
    #   @see JSONClient#get_raw
    #
    # @!method get_raw!(url)
    #   Performs a GET request and returns raw response, raising on errors
    #   @param url [String] The URL to request
    #   @return [RestClient::Response] Raw response object
    #   @raise [HTTPClientError, HTTPServerError] On HTTP errors
    #   @see JSONClient#get_raw!
    #
    # @!method put_multipart(url, params = {})
    #   Performs a PUT request with multipart/form-data
    #   @param url [String] The URL to request
    #   @param params [Hash] Multipart form data
    #   @return [Response] Response object
    #   @see JSONClient#put_multipart
    #
    # @!method post_multipart(url, params = {})
    #   Performs a POST request with multipart/form-data
    #   @param url [String] The URL to request
    #   @param params [Hash] Multipart form data
    #   @return [Response] Response object
    #   @see JSONClient#post_multipart
    def_delegators :client,
                   :get_json,
                   :post_json,
                   :put_json,
                   :patch_json,
                   :delete_json,
                   :get_raw,
                   :get_raw!,
                   :put_multipart,
                   :post_multipart

    # @return [Hash] The client configuration options
    attr_reader :options

    class << self
      # @!attribute [w] logger
      #   Sets the default logger for all Base instances
      #   @param value [Logger] Logger instance
      attr_writer :logger

      # @!attribute [rw] default_options
      #   Default options merged into all Base instances
      #   @return [Hash, nil] Default options hash
      attr_accessor :default_options
    end

    # Returns the default logger for Base instances
    #
    # @return [Logger] Logger instance (defaults to NullLogger)
    def self.logger
      @logger ||= NullLogger.new
    end

    # Names a gem built on api_adaptor in the User-Agent header of its
    # requests, after the application and before api_adaptor. Call it in
    # the class body of a Base subclass; only that class and its own
    # subclasses send the product.
    #
    # @param name [String] The product's name, such as the gem's name
    # @param version [String] The product's version
    # @return [Array<String>] The products this class declares itself
    #
    # @example
    #   class WikidataAdaptor::RestApi < ApiAdaptor::Base
    #     user_agent_product "wikidata_adaptor", WikidataAdaptor::VERSION
    #   end
    #   # User-Agent: BookEnricher/1.4.0 (books@example.org) wikidata_adaptor/2.0.1 api_adaptor/2.2.0
    def self.user_agent_product(name, version)
      @user_agent_products = own_user_agent_products + ["#{name}/#{version}"]
    end

    # The products this class's requests name in User-Agent: its own,
    # then those of the classes it inherits from.
    #
    # @return [Array<String>]
    def self.user_agent_products
      return own_user_agent_products if equal?(Base)

      # A subclass of Base inherits from Base or from another subclass.
      parent = superclass #: singleton(Base)
      own_user_agent_products + parent.user_agent_products
    end

    # @api private
    def self.own_user_agent_products
      @user_agent_products || []
    end
    private_class_method :own_user_agent_products

    # Initializes a new API client
    #
    # @param endpoint_url [String, nil] Base URL for the API
    # @param options [Hash] Configuration options (see JSONClient#initialize for details)
    #
    # @raise [InvalidAPIURL] If endpoint_url is not an http or https URL with a host
    #
    # @example Basic initialization
    #   client = Base.new("https://api.example.com")
    #
    # @example With authentication
    #   client = Base.new("https://api.example.com", bearer_token: "abc123")
    def initialize(endpoint_url = nil, options = {})
      options = options.merge(endpoint_url: endpoint_url)
      raise InvalidAPIURL unless endpoint_url.nil? || http_url?(endpoint_url)

      base_options = { logger: Base.logger, user_agent_products: self.class.user_agent_products }
      default_options = base_options.merge(Base.default_options || {})
      @options = default_options.merge(options)
      self.endpoint = endpoint_url
    end

    # Constructs a URL for a given slug with query parameters
    #
    # @param slug [String] The API endpoint slug
    # @param options [Hash] Query parameters to append
    #
    # @return [String] Full URL with .json extension and query string
    #
    # @example
    #   url_for_slug("users/123", include: "posts")
    #   # => "https://api.example.com/users/123.json?include=posts"
    def url_for_slug(slug, options = {})
      url = "#{base_url}/#{slug}.json"
      options.empty? ? url : "#{url}?#{query_string(options)}"
    end

    # Performs a GET request and wraps the response in a ListResponse
    #
    # @param url [String] The URL to request
    #
    # @return [ListResponse] Paginated response wrapper
    #
    # @example
    #   list = client.get_list("/posts?page=1")
    #   list.results       # => Array of items
    #   list.current_page  # => 1
    #   list.total_pages   # => 10
    def get_list(url)
      get_json(url) do |r|
        ListResponse.new(r, self, list_url: url)
      end
    end

    private

    def http_url?(url)
      uri = URI.parse(url)
      uri.is_a?(URI::HTTP) && !uri.host.to_s.empty?
    rescue URI::InvalidURIError
      false
    end

    attr_accessor :endpoint

    # Encodes params in key order, with Rails-style key[] for arrays.
    # An array value gives an array of pairs, which join flattens.
    def query_string(params)
      params.sort.map do |key, value|
        case value
        when Array
          value.map do |v|
            "#{CGI.escape("#{key}[]")}=#{CGI.escape(v.to_s)}"
          end
        else
          "#{CGI.escape(key.to_s)}=#{CGI.escape(value.to_s)}"
        end
      end.join("&")
    end
  end
end
