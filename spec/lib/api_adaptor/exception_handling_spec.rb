# frozen_string_literal: true

require "spec_helper"

RSpec.describe ApiAdaptor::ExceptionHandling do
  describe "#build_specific_http_error" do
    let(:handler) { Class.new { include ApiAdaptor::ExceptionHandling }.new }
    let(:body) { "x" * 600 }
    let(:error) { RestClient::NotFound.new(double(body:, code: 404, headers: {}), 404) }

    it "keeps the whole body and no details when only the error and URL are given", :aggregate_failures do
      built = handler.build_specific_http_error(error, "http://some.endpoint/x")
      expect(built).to be_a(ApiAdaptor::HTTPNotFound)
      expect(built.message).to eq("URL: http://some.endpoint/x\nResponse body:\n#{body}")
      expect(built.error_details).to be_nil
    end

    it "passes on the status code, details and whole body", :aggregate_failures do
      built = handler.build_specific_http_error(error, "http://some.endpoint/x", { "error" => "gone" })
      expect(built.code).to eq(404)
      expect(built.error_details).to eq({ "error" => "gone" })
      expect(built.http_body).to eq(body)
    end

    it "cuts the body in the message to max_body_size" do
      built = handler.build_specific_http_error(error, "http://some.endpoint/x", max_body_size: 10)
      expect(built.message).to eq("URL: http://some.endpoint/x\nResponse body:\n#{"x" * 10}... (600 bytes in total)")
    end
  end

  describe "#error_class_for_code" do
    let(:handler) { Class.new { include ApiAdaptor::ExceptionHandling }.new }

    {
      400 => ApiAdaptor::HTTPBadRequest,
      401 => ApiAdaptor::HTTPUnauthorized,
      403 => ApiAdaptor::HTTPForbidden,
      404 => ApiAdaptor::HTTPNotFound,
      409 => ApiAdaptor::HTTPConflict,
      410 => ApiAdaptor::HTTPGone,
      413 => ApiAdaptor::HTTPPayloadTooLarge,
      422 => ApiAdaptor::HTTPUnprocessableEntity,
      429 => ApiAdaptor::HTTPTooManyRequests,
      402 => ApiAdaptor::HTTPClientError,
      499 => ApiAdaptor::HTTPClientError,
      500 => ApiAdaptor::HTTPInternalServerError,
      502 => ApiAdaptor::HTTPBadGateway,
      503 => ApiAdaptor::HTTPUnavailable,
      504 => ApiAdaptor::HTTPGatewayTimeout,
      501 => ApiAdaptor::HTTPServerError,
      599 => ApiAdaptor::HTTPServerError,
      399 => ApiAdaptor::HTTPErrorResponse,
      600 => ApiAdaptor::HTTPErrorResponse,
      nil => ApiAdaptor::HTTPErrorResponse
    }.each do |code, error_class|
      it "maps #{code.inspect} to #{error_class}" do
        expect(handler.error_class_for_code(code)).to be(error_class)
      end
    end
  end
end
