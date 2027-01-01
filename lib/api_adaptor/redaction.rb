# frozen_string_literal: true

require "cgi"

module ApiAdaptor
  # Removes credentials from text that the client logs or puts in exception
  # messages, and shortens response bodies before they are logged.
  #
  # Log lines and exception messages often end up in log stores and error
  # trackers that more people can read than the API's credentials were meant
  # for, so the client passes every URL and error message through {.redact}
  # and every logged response body through {.truncate_body}.
  #
  # @example
  #   ApiAdaptor::Redaction.redact("https://bob:pw@api.example.com/x?api_key=secret&page=2")
  #   # => "https://[REDACTED]@api.example.com/x?api_key=[REDACTED]&page=2"
  module Redaction
    # Replacement for a redacted value
    REDACTED = "[REDACTED]"

    # Query parameter names whose values are redacted. A name matches if it
    # contains any of these, ignoring case, so "access_token" and "X-Api-Key"
    # both match. Short names that would match too much ("key", "sig") match
    # only exactly.
    SENSITIVE_PARAM_PARTS = %w[token secret passw signature credential session auth apikey api_key api-key].freeze

    # Query parameter names redacted only when they match exactly, ignoring case
    SENSITIVE_PARAM_NAMES = %w[key sig code].freeze

    # Default number of bytes of a response body to keep in logs and
    # exception messages
    DEFAULT_MAX_BODY_SIZE = 500

    # Redacts credentials in URLs found anywhere in a string: the
    # user:password@ part, and the values of sensitive query parameters.
    #
    # @param text [String, nil] A URL, or a message that may contain one
    # @param extra_params [Array<String>] More query parameter names to
    #   redact, matched exactly and ignoring case
    # @return [String, nil] The text with credentials replaced by [REDACTED]
    def self.redact(text, extra_params = [])
      return if text.nil?

      extra = extra_params.map { |name| name.to_s.downcase }
      text.gsub(%r{(://)[^/?#@\s"']+@}, "\\1#{REDACTED}@")
          .gsub(/([?&])([^=&#?\s"']+)=[^&#\s"']*/) do |pair|
            separator = Regexp.last_match(1)
            # Group 2 is not optional, so it always matches.
            name = Regexp.last_match(2) #: String
            sensitive_param?(name, extra) ? "#{separator}#{name}=#{REDACTED}" : pair
          end
    end

    # Shortens a response body to at most max_size bytes, noting how long it
    # was. A max_size of 0 or less drops the body; nil keeps all of it.
    #
    # @param body [String, nil] The response body
    # @param max_size [Integer, nil] Bytes to keep
    # @return [String, nil] The body, shortened if needed
    def self.truncate_body(body, max_size)
      return body if body.nil? || max_size.nil? || body.bytesize <= max_size
      return nil unless max_size.positive?

      # The slice starts inside a body longer than max_size, so it is a String.
      kept = body.byteslice(0, max_size) #: String
      "#{kept.scrub("")}... (#{body.bytesize} bytes in total)"
    end

    # @api private
    def self.sensitive_param?(name, extra)
      normalised = CGI.unescape(name).downcase
      SENSITIVE_PARAM_NAMES.include?(normalised) ||
        extra.include?(normalised) ||
        SENSITIVE_PARAM_PARTS.any? { |part| normalised.include?(part) }
    end
  end
end
