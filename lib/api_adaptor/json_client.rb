# frozen_string_literal: true

require_relative "exceptions"
require_relative "variables"
require_relative "user_agent"
require_relative "null_logger"
require_relative "headers"
require_relative "response"
require_relative "redaction"
require_relative "limited_request"

require "rest-client"

module ApiAdaptor
  # HTTP client for JSON APIs with comprehensive redirect handling and authentication support.
  #
  # JSONClient provides a low-level interface for making HTTP requests to JSON APIs. It handles
  # automatic JSON parsing, configurable redirect following, authentication (bearer token and basic auth),
  # timeout management, and comprehensive error handling.
  #
  # @example Basic usage with bearer token
  #   client = JSONClient.new(bearer_token: "abc123")
  #   response = client.get_json("https://api.example.com/users")
  #   users = response["data"]
  #
  # @example Custom timeout and redirect configuration
  #   client = JSONClient.new(
  #     timeout: 10,
  #     max_redirects: 5,
  #     follow_non_get_redirects: true
  #   )
  #
  # @example With basic authentication
  #   client = JSONClient.new(
  #     basic_auth: { user: "username", password: "password" }
  #   )
  #
  # @example Disable cross-origin redirects for security
  #   client = JSONClient.new(
  #     allow_cross_origin_redirects: false
  #   )
  #
  # @see Base for a higher-level API client framework
  class JsonClient
    include ApiAdaptor::ExceptionHandling

    # @return [Logger] Logger instance for request/response logging
    # @return [Hash] Client configuration options
    attr_accessor :logger, :options

    # Initializes a new JSON HTTP client
    #
    # @param options [Hash] Configuration options
    # @option options [String] :bearer_token Bearer token for Authorization header
    # @option options [Hash] :basic_auth Basic authentication credentials with :user and :password keys
    # @option options [Integer] :timeout Request timeout in seconds (default: 4)
    # @option options [Integer] :max_redirects Maximum number of redirects to follow (default: 3)
    # @option options [Boolean] :allow_cross_origin_redirects Allow redirects to different origins (default: true)
    # @option options [Boolean] :forward_auth_on_cross_origin_redirects Forward auth headers on cross-origin redirects (default: false, security risk if enabled)
    # @option options [Boolean] :follow_non_get_redirects Follow redirects for POST/PUT/PATCH/DELETE (default: false, only 307/308 supported)
    # @option options [Logger] :logger Custom logger instance (default: NullLogger)
    # @option options [String] :ssl_ca_file Path to a PEM file of CA certificates to trust for HTTPS,
    #   for example a local test server's self-signed certificate (default: the system certificate store)
    # @option options [Boolean] :verify_ssl Set to false to turn off TLS certificate verification.
    #   For local test servers only: the client then accepts any certificate, and logs a warning.
    #   Any other value leaves verification on (default: verification on)
    # @option options [Integer, nil] :max_logged_body_size Bytes of an error response body to keep in
    #   log entries and exception messages. 0 or less leaves the body out; nil keeps all of it (default: 500).
    #   HTTPErrorResponse#http_body always has the whole body
    # @option options [Array<String>] :redact_params Query parameter names to redact in logged URLs
    #   and exception messages, in addition to {Redaction::SENSITIVE_PARAM_PARTS} and
    #   {Redaction::SENSITIVE_PARAM_NAMES}
    # @option options [Integer, nil] :max_response_size Largest response body to read, in bytes.
    #   A larger one raises ResponseTooLarge. nil turns the limit off (default: 10 MB)
    # @option options [Array<String>, String] :user_agent_products Products to name in the User-Agent header
    #   after the application and before api_adaptor, such as "wikidata_adaptor/2.0.1".
    #   Base passes the ones its subclass declares with Base.user_agent_product
    #
    # @raise [RuntimeError] If disable_timeout or negative timeout is provided
    #
    # @example Default configuration
    #   client = JSONClient.new
    #   # timeout: 4s, max_redirects: 3, only GET/HEAD follow redirects
    #
    # @example Full configuration
    #   client = JSONClient.new(
    #     bearer_token: "secret",
    #     timeout: 10,
    #     max_redirects: 5,
    #     allow_cross_origin_redirects: false,
    #     logger: Logger.new($stdout)
    #   )
    def initialize(options = {})
      raise "It is no longer possible to disable the timeout." if options[:disable_timeout] || options[:timeout].to_i.negative?

      @logger = options[:logger] || NullLogger.new
      @options = options
    end

    # Returns default HTTP headers for all requests
    #
    # @param user_agent_products [Array<String>, String, nil] Products to
    #   name in User-Agent after the application; see {UserAgent.build}
    # @return [Hash] Default headers including Accept and User-Agent
    # @raise [UserAgentIncomplete] If an application detail is unset and
    #   Configuration#strict_user_agent is set
    def self.default_request_headers(user_agent_products = nil)
      {
        "Accept" => "application/json",
        "User-Agent" => UserAgent.build(user_agent_products)
      }
    end

    # Returns default headers for requests with JSON body
    #
    # @return [Hash] Default headers plus Content-Type: application/json
    def self.default_request_with_json_body_headers
      default_request_headers.merge(json_body_headers)
    end

    # Returns Content-Type header for JSON requests
    #
    # @return [Hash] Content-Type header
    def self.json_body_headers
      {
        "Content-Type" => "application/json"
      }
    end

    # Default request timeout in seconds
    DEFAULT_TIMEOUT_IN_SECONDS = 4

    # Default maximum number of redirects to follow
    DEFAULT_MAX_REDIRECTS = 3

    # Default largest response body the client reads, in bytes (10 MB)
    DEFAULT_MAX_RESPONSE_SIZE = 10 * 1024 * 1024

    # Request headers that carry credentials, in lower case. They are not
    # sent to a different origin on redirect unless
    # forward_auth_on_cross_origin_redirects is set.
    CREDENTIAL_HEADERS = %w[authorization proxy-authorization cookie].freeze

    # Performs a GET request and returns the raw response
    #
    # @param url [String] The URL to request
    #
    # @return [RestClient::Response] Raw HTTP response
    #
    # @raise [HTTPClientError, HTTPServerError] On HTTP errors
    # @raise [TimedOutException] On timeout
    # @raise [EndpointNotFound] On connection refused
    # @raise [InvalidUrl] On invalid URI
    # @raise [TooManyRedirects] When max_redirects is exceeded
    # @raise [RedirectLocationMissing] When redirect lacks Location header
    def get_raw!(url)
      do_raw_request(:get, url)
    end

    # Performs a GET request and returns the raw response (alias for get_raw!)
    #
    # @param url [String] The URL to request
    #
    # @return [RestClient::Response] Raw HTTP response
    #
    # @see #get_raw!
    def get_raw(url)
      get_raw!(url)
    end

    # Performs a GET request and parses the JSON response
    #
    # @param url [String] The URL to request
    # @param additional_headers [Hash] Additional HTTP headers to include
    # @yield [response] Optional block to create custom response object
    # @yieldparam response [RestClient::Response] The raw HTTP response
    # @yieldreturn [Object] Custom response object
    #
    # @return [Response, Object] Response object or custom object from block
    #
    # @raise [HTTPClientError, HTTPServerError] On HTTP errors
    # @raise [TimedOutException] On timeout
    #
    # @example Basic usage
    #   response = client.get_json("https://api.example.com/users")
    #   users = response["data"]
    #
    # @example With custom response class
    #   users = client.get_json("https://api.example.com/users") do |r|
    #     UserListResponse.new(r)
    #   end
    def get_json(url, additional_headers = {}, &)
      do_json_request(:get, url, nil, additional_headers, &)
    end

    # Performs a POST request with JSON body
    #
    # @param url [String] The URL to request
    # @param params [Hash] Data to send as JSON in request body (default: {})
    # @param additional_headers [Hash] Additional HTTP headers to include
    #
    # @return [Response] Response object with parsed JSON
    #
    # @raise [HTTPClientError, HTTPServerError] On HTTP errors
    #
    # @example
    #   response = client.post_json("https://api.example.com/users", {
    #     name: "Alice",
    #     email: "alice@example.com"
    #   })
    def post_json(url, params = {}, additional_headers = {})
      do_json_request(:post, url, params, additional_headers)
    end

    # Performs a PUT request with JSON body
    #
    # @param url [String] The URL to request
    # @param params [Hash] Data to send as JSON in request body
    # @param additional_headers [Hash] Additional HTTP headers to include
    #
    # @return [Response] Response object with parsed JSON
    #
    # @raise [HTTPClientError, HTTPServerError] On HTTP errors
    def put_json(url, params, additional_headers = {})
      do_json_request(:put, url, params, additional_headers)
    end

    # Performs a PATCH request with JSON body
    #
    # @param url [String] The URL to request
    # @param params [Hash] Data to send as JSON in request body
    # @param additional_headers [Hash] Additional HTTP headers to include
    #
    # @return [Response] Response object with parsed JSON
    #
    # @raise [HTTPClientError, HTTPServerError] On HTTP errors
    def patch_json(url, params, additional_headers = {})
      do_json_request(:patch, url, params, additional_headers)
    end

    # Performs a DELETE request with optional JSON body
    #
    # @param url [String] The URL to request
    # @param params [Hash] Optional data to send as JSON in request body (default: {})
    # @param additional_headers [Hash] Additional HTTP headers to include
    #
    # @return [Response] Response object with parsed JSON
    #
    # @raise [HTTPClientError, HTTPServerError] On HTTP errors
    def delete_json(url, params = {}, additional_headers = {})
      do_json_request(:delete, url, params, additional_headers)
    end

    # Performs a POST request with multipart/form-data
    #
    # @param url [String] The URL to request
    # @param params [Hash] Multipart form data (may include file uploads)
    #
    # @return [Response] Response object
    #
    # @example Uploading a file
    #   client.post_multipart("https://api.example.com/upload", {
    #     file: File.open("image.jpg", "rb"),
    #     description: "Profile photo"
    #   })
    def post_multipart(url, params)
      r = do_raw_request(:post, url, params.merge(multipart: true))
      Response.new(r)
    end

    # Performs a PUT request with multipart/form-data
    #
    # @param url [String] The URL to request
    # @param params [Hash] Multipart form data (may include file uploads)
    #
    # @return [Response] Response object
    def put_multipart(url, params)
      r = do_raw_request(:put, url, params.merge(multipart: true))
      Response.new(r)
    end

    private

    def do_raw_request(method, url, params = nil)
      do_request(method, url, params)
    rescue RestClient::Exception => e
      raise build_specific_http_error(e, redact(url), max_body_size: max_logged_body_size)
    end

    # method: the symbolic name of the method to use, e.g. :get, :post
    # url:    the request URL
    # params: the data to send (JSON-serialised) in the request body
    # additional_headers: headers to set on the request (in addition to the default ones)
    # create_response: optional block to instantiate a custom response object
    #                  from the Net::HTTPResponse
    def do_json_request(method, url, params, additional_headers)
      begin
        additional_headers = additional_headers.merge(self.class.json_body_headers) if params
        response = do_request(method, url, params&.to_json, additional_headers)
      rescue RestClient::Exception => e
        # Attempt to parse the body as JSON if possible
        body = e.http_body
        error_details = begin
          JSON.parse(body) if body
        rescue JSON::ParserError
          nil
        end
        raise build_specific_http_error(e, redact(url), error_details, max_body_size: max_logged_body_size)
      end

      # If no custom response is given, just instantiate Response
      block_given? ? yield(response) : Response.new(response)
    end

    # Take a hash of parameters for Request#execute; return a hash of
    # parameters with authentication information included
    def with_auth_options(method_params)
      if (token = @options[:bearer_token])
        method_params.merge(headers: method_params.fetch(:headers).merge("Authorization" => "Bearer #{token}"))
      elsif (basic_auth = @options[:basic_auth])
        method_params.merge(user: basic_auth[:user], password: basic_auth[:password])
      else
        method_params
      end
    end

    # Take a hash of parameters for Request#execute; return a hash of
    # parameters with timeouts included
    def with_timeout(method_params)
      method_params.merge(
        timeout: options[:timeout] || DEFAULT_TIMEOUT_IN_SECONDS,
        open_timeout: options[:timeout] || DEFAULT_TIMEOUT_IN_SECONDS
      )
    end

    def with_headers(method_params, default_headers, additional_headers)
      method_params.merge(headers: default_headers.merge(Headers.headers).merge(additional_headers))
    end

    # Header names are case-insensitive, and rest-client also accepts
    # symbols such as :proxy_authorization, so compare normalised names.
    def without_credential_headers(headers)
      headers.reject do |name, _value|
        CREDENTIAL_HEADERS.include?(name.to_s.downcase.tr("_", "-"))
      end
    end

    # Take a hash of parameters for Request#execute; return a hash of
    # parameters with any TLS options the caller set. Without options,
    # rest-client verifies certificates against the system store.
    def with_ssl_options(method_params)
      ssl_options = {} #: method_params
      if options[:verify_ssl] == false
        warn_verification_disabled
        ssl_options[:verify_ssl] = OpenSSL::SSL::VERIFY_NONE
      end
      if (ca_file = options[:ssl_ca_file])
        ssl_options[:ssl_ca_file] = ca_file
      end
      method_params.merge(ssl_options)
    end

    def warn_verification_disabled
      return if @warned_verification_disabled

      logger.warn({ status: "tls_verification_disabled",
                    message: "TLS certificate verification is turned off for this client (verify_ssl: false)" }.to_json)
      @warned_verification_disabled = true
    end

    def max_logged_body_size
      options.fetch(:max_logged_body_size, Redaction::DEFAULT_MAX_BODY_SIZE)
    end

    def redact(text)
      Redaction.redact(text, options.fetch(:redact_params, []))
    end

    def max_redirects
      value = options.fetch(:max_redirects, DEFAULT_MAX_REDIRECTS)
      value = value.to_i
      value.negative? ? 0 : value
    end

    def follow_non_get_redirects?
      options.fetch(:follow_non_get_redirects, false)
    end

    def allow_cross_origin_redirects?
      options.fetch(:allow_cross_origin_redirects, true)
    end

    def forward_auth_on_cross_origin_redirects?
      options.fetch(:forward_auth_on_cross_origin_redirects, false)
    end

    # Redirects followed for GET and HEAD, and the subset that keeps the
    # method and body, which is all that is followed for other methods.
    GET_REDIRECT_CODES = [301, 302, 303, 307, 308].freeze
    METHOD_PRESERVING_REDIRECT_CODES = [307, 308].freeze
    private_constant :GET_REDIRECT_CODES, :METHOD_PRESERVING_REDIRECT_CODES

    def follow_redirect_code?(method, code)
      return GET_REDIRECT_CODES.include?(code) if %i[get head].include?(method)

      follow_non_get_redirects? && METHOD_PRESERVING_REDIRECT_CODES.include?(code)
    end

    # rest-client gives response headers as a hash with symbol keys.
    def response_location(response)
      response.headers[:location] if response
    end

    # The scheme, host and port of url. Raises URI::InvalidURIError for a
    # scheme other than http or https: rest-client refuses some of those
    # with a bare ArgumentError, and puts http:// in front of others, such
    # as mailto:a@example.com, so the request would go to a different host
    # from the one checked here. A URL with no scheme is left to
    # rest-client, which treats it as http.
    def origin_for(url)
      uri = URI.parse(url)
      raise URI::InvalidURIError, "not an HTTP or HTTPS URL: #{url}" unless uri.scheme.nil? || uri.is_a?(URI::HTTP)

      [uri.scheme, uri.host, uri.port]
    end

    # The absolute URL and origin of a redirect target, or InvalidUrl if
    # the Location header does not resolve against the current URL.
    def redirect_target(current_url, location, loggable)
      next_url = String(URI.join(current_url, location))
      [next_url, origin_for(next_url)]
    rescue URI::Error => e
      log_error_and_raise(loggable, "invalid_uri", e, InvalidUrl)
    end

    def refuse_redirect_to?(origin, initial_origin)
      !origin.eql?(initial_origin) && !allow_cross_origin_redirects?
    end

    def do_request(method, url, params, additional_headers = {})
      current_method = method
      current_url = url
      current_params = params
      redirects_left = max_redirects
      initial_origin = nil

      loop do
        loggable = { request_uri: redact(current_url), start_time: Time.now.to_f }
        start_logging = loggable.merge(action: "start")
        logger.debug start_logging.to_json

        method_params = {
          method: current_method,
          url: current_url,
          max_redirects: 0,
          max_response_size: options.fetch(:max_response_size, DEFAULT_MAX_RESPONSE_SIZE)
        }
        method_params[:payload] = current_params
        method_params = with_timeout(method_params)
        method_params = with_headers(method_params, self.class.default_request_headers(options[:user_agent_products]), additional_headers)

        begin
          current_origin = origin_for(current_url)
          initial_origin ||= current_origin
          cross_origin = !current_origin.eql?(initial_origin)
          include_auth = !cross_origin || forward_auth_on_cross_origin_redirects?
          if include_auth
            method_params = with_auth_options(method_params)
          else
            method_params[:headers] = without_credential_headers(method_params.fetch(:headers))
          end

          method_params = with_ssl_options(method_params) if URI.parse(current_url).instance_of?(URI::HTTPS)
          return LimitedRequest.execute(method_params)
        rescue RestClient::ExceptionWithResponse => e
          log_error_and_raise(loggable, "timeout", e, TimedOutException) if e.is_a?(RestClient::Exceptions::Timeout)

          status_code = e.http_code

          raise TimedOutException, e if status_code == 408

          if follow_redirect_code?(current_method, status_code)
            location = response_location(e.response)
            raise RedirectLocationMissing, "Redirect response missing Location header for #{redact(current_url)}" unless location&.match?(/\S/)

            next_url, next_origin = redirect_target(current_url, location, loggable)
            log_response_and_reraise(loggable, status_code, e) if refuse_redirect_to?(next_origin, initial_origin)

            raise TooManyRedirects, "Too many redirects (max #{max_redirects}) while requesting #{redact(url)}" if redirects_left.zero?

            redirects_left -= 1
            current_url = next_url

            next
          end

          log_response_and_reraise(loggable, status_code, e)
        rescue ResponseTooLarge => e
          log_error_and_raise(loggable, "response_too_large", e, ResponseTooLarge)
        rescue Errno::ECONNREFUSED => e
          log_error_and_raise(loggable, "refused", e, EndpointNotFound, "Could not connect to #{current_url}")
        rescue Timeout::Error => e
          # rest-client wraps timeouts raised while it transmits, which the
          # ExceptionWithResponse rescue handles; this catches any others.
          log_error_and_raise(loggable, "timeout", e, TimedOutException)
        rescue URI::InvalidURIError => e
          log_error_and_raise(loggable, "invalid_uri", e, InvalidUrl)
        rescue RestClient::SSLCertificateNotVerified => e
          log_error_and_raise(loggable, "ssl_verification_failed", e, SSLVerificationError,
                              "Could not verify the TLS certificate for #{current_url}: #{e}")
        rescue RestClient::Exception => e
          log_response_and_reraise(loggable, e.http_code, e)
        rescue Errno::ECONNRESET => e
          log_error_and_raise(loggable, "connection_reset", e, TimedOutException)
        rescue SocketError => e
          log_error_and_raise(loggable, "socket_error", e, SocketErrorException)
        end
      end
    end

    # Logs a failed request at error level and raises error_class in place
    # of the low-level error.
    #
    # mutant:disable - its one surviving mutation, error.class for
    # error.class.name, renders the same in to_json, so no spec can catch it.
    def log_error_and_raise(loggable, status, error, error_class, message = error.message)
      logger.error loggable.merge(status: status, error_message: redact(error.message), error_class: error.class.name,
                                  end_time: Time.now.to_f).to_json
      raise error_class, redact(message)
    end

    # Logs an HTTP error response at warn level and raises the original
    # rest-client error, which callers map to an ApiAdaptor error.
    def log_response_and_reraise(loggable, status, error)
      body = Redaction.truncate_body(error.http_body, max_logged_body_size)
      logger.warn loggable.merge(status: status, end_time: Time.now.to_f, body: body).to_json
      # Called from the rescue in do_request, so this re-raises error.
      raise
    end
  end
end
