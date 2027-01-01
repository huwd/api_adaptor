# frozen_string_literal: true

require_relative "redaction"

module ApiAdaptor
  # Base exception class for all ApiAdaptor errors
  class BaseError < StandardError; end

  # Raised when too many redirects are followed
  #
  # @see JSONClient#max_redirects
  class TooManyRedirects < BaseError; end

  # Raised when a redirect response is missing the Location header
  class RedirectLocationMissing < BaseError; end

  # Raised when connection to the endpoint is refused (ECONNREFUSED)
  class EndpointNotFound < BaseError; end

  # Raised when a request times out
  #
  # @see JSONClient#initialize for timeout configuration
  class TimedOutException < BaseError; end

  # Raised when an invalid URL is provided
  class InvalidUrl < BaseError; end

  # Raised when a socket error occurs during the request
  class SocketErrorException < BaseError; end

  # Raised, with Configuration#strict_user_agent set, when a request would
  # send a User-Agent that leaves out an application detail
  #
  # @see Configuration
  class UserAgentIncomplete < BaseError; end

  # Raised when the server's TLS certificate cannot be verified, for example
  # because it is self-signed, expired or issued for another host name
  #
  # @see JSONClient#initialize for the ssl_ca_file and verify_ssl options
  class SSLVerificationError < BaseError; end

  # Raised when a response body is larger than the client's
  # max_response_size option allows. The client stops reading the body as
  # soon as it passes the limit.
  #
  # @see JSONClient#initialize for the max_response_size option
  class ResponseTooLarge < BaseError; end

  # Raised when a pagination link points to a different origin (scheme,
  # host and port) from the one the list was first requested from. Paging stays on
  # the list's origin, as redirects do by default.
  class CrossOriginLink < BaseError; end

  # Base class for all HTTP 4xx and 5xx error responses
  #
  # Provides access to the HTTP status code, error details, and response body.
  #
  # @example Handling HTTP errors
  #   begin
  #     client.get_json(url)
  #   rescue ApiAdaptor::HTTPNotFound => e
  #     puts "Resource not found: #{e.code}"
  #   rescue ApiAdaptor::HTTPServerError => e
  #     puts "Server error: #{e.code} - #{e.error_details}"
  #   end
  class HTTPErrorResponse < BaseError
    # @return [Integer] HTTP status code
    # @return [Hash, nil] Parsed error details from response body
    # @return [String, nil] Raw HTTP response body
    attr_accessor :code, :error_details, :http_body

    # Initializes a new HTTP error response
    #
    # @param code [Integer] HTTP status code
    # @param message [String, nil] Error message
    # @param error_details [Hash, nil] Parsed error details from JSON body
    # @param http_body [String, nil] Raw HTTP response body
    def initialize(code, message = nil, error_details = nil, http_body = nil)
      super(message)
      @code = code
      @error_details = error_details
      @http_body = http_body
    end
  end

  # Base class for all HTTP 4xx client errors
  class HTTPClientError < HTTPErrorResponse; end

  # Base class for intermittent client errors that may succeed on retry
  class HTTPIntermittentClientError < HTTPClientError; end

  # Raised on HTTP 404 Not Found
  class HTTPNotFound < HTTPClientError; end

  # Raised on HTTP 410 Gone
  class HTTPGone < HTTPClientError; end

  # Raised on HTTP 413 Payload Too Large
  class HTTPPayloadTooLarge < HTTPClientError; end

  # Raised on HTTP 401 Unauthorized
  class HTTPUnauthorized < HTTPClientError; end

  # Raised on HTTP 403 Forbidden
  class HTTPForbidden < HTTPClientError; end

  # Raised on HTTP 409 Conflict
  class HTTPConflict < HTTPClientError; end

  # Raised on HTTP 422 Unprocessable Entity
  class HTTPUnprocessableEntity < HTTPClientError; end

  # Raised on HTTP 422 Unprocessable Content (alternative name)
  class HTTPUnprocessableContent < HTTPClientError; end

  # Raised on HTTP 400 Bad Request
  class HTTPBadRequest < HTTPClientError; end

  # Raised on HTTP 429 Too Many Requests
  class HTTPTooManyRequests < HTTPIntermittentClientError; end

  # Base class for all HTTP 5xx server errors
  class HTTPServerError < HTTPErrorResponse; end

  # Base class for intermittent server errors that may succeed on retry
  class HTTPIntermittentServerError < HTTPServerError; end

  # Raised on HTTP 500 Internal Server Error
  class HTTPInternalServerError < HTTPServerError; end

  # Raised on HTTP 502 Bad Gateway
  class HTTPBadGateway < HTTPIntermittentServerError; end

  # Raised on HTTP 503 Service Unavailable
  class HTTPUnavailable < HTTPIntermittentServerError; end

  # Raised on HTTP 504 Gateway Timeout
  class HTTPGatewayTimeout < HTTPIntermittentServerError; end

  # Module providing HTTP error handling and exception mapping
  module ExceptionHandling
    # Builds a specific HTTP error exception based on the status code
    #
    # @param error [RestClient::Exception] The RestClient exception
    # @param url [String] The URL that was requested
    # @param details [Hash, nil] Parsed error details from JSON response
    # @param max_body_size [Integer, nil] Bytes of the response body to put in
    #   the message (see Redaction.truncate_body); nil keeps all of it. The
    #   exception's http_body always has the whole body
    #
    # @return [HTTPErrorResponse] Specific exception instance
    #
    # @api private
    def build_specific_http_error(error, url, details = nil, max_body_size: nil)
      message = "URL: #{url}\nResponse body:\n#{Redaction.truncate_body(error.http_body, max_body_size)}"
      code = error.http_code
      error_class_for_code(code).new(code, message, details, error.http_body)
    end

    # Maps HTTP status codes to exception classes
    #
    # @param code [Integer] HTTP status code
    #
    # @return [Class] Exception class for the status code
    #
    # @api private
    def error_class_for_code(code)
      ERROR_CLASSES_BY_CODE.fetch(code) { ERROR_CLASSES_BY_STATUS_CLASS.fetch(code.to_i / 100, HTTPErrorResponse) }
    end

    # Exceptions for specific status codes
    ERROR_CLASSES_BY_CODE = {
      400 => HTTPBadRequest,
      401 => HTTPUnauthorized,
      403 => HTTPForbidden,
      404 => HTTPNotFound,
      409 => HTTPConflict,
      410 => HTTPGone,
      413 => HTTPPayloadTooLarge,
      422 => HTTPUnprocessableEntity,
      429 => HTTPTooManyRequests,
      500 => HTTPInternalServerError,
      502 => HTTPBadGateway,
      503 => HTTPUnavailable,
      504 => HTTPGatewayTimeout
    }.freeze

    # Exceptions for the rest of each status class, by its first digit
    ERROR_CLASSES_BY_STATUS_CLASS = { 4 => HTTPClientError, 5 => HTTPServerError }.freeze
    private_constant :ERROR_CLASSES_BY_CODE, :ERROR_CLASSES_BY_STATUS_CLASS
  end
end
