# frozen_string_literal: true

require "rest-client"
require_relative "exceptions"

module ApiAdaptor
  # A rest-client request that stops reading a response body once it passes
  # a size limit, so a broken or hostile server cannot make the client
  # allocate as much memory as it sends.
  #
  # The limit comes from the :max_response_size request argument, in bytes;
  # nil turns it off. A Content-Length over the limit is refused before any
  # of the body is read, and the body is counted as it arrives, so a missing
  # or false Content-Length does not get round the limit. The count is of the
  # decoded body, after any gzip or deflate, so a small compressed response
  # cannot expand past the limit either.
  #
  # @api private
  class LimitedRequest < RestClient::Request
    private

    # rest-client always passes a block here: the one that reads the body,
    # or the caller's :block_response.
    def net_http_do_request(http, req, body = nil, &block)
      limit = args[:max_response_size]
      return super if limit.nil?

      super(http, req, body) do |response|
        response.body = read_limited_body(response, limit)
        block.call(response)
      end
    end

    def read_limited_body(response, limit)
      declared = response["content-length"]
      raise_too_large(limit, "declares #{declared} bytes") if declared && declared.to_i > limit

      body = +""
      response.read_body do |chunk|
        body << chunk
        raise_too_large(limit, "passed it") if body.bytesize > limit
      end
      body
    end

    def raise_too_large(limit, detail)
      raise ResponseTooLarge, "Response body is larger than max_response_size (#{limit} bytes): it #{detail}"
    end
  end
end
