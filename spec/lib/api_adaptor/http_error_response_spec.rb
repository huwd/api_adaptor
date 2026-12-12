# frozen_string_literal: true

require "spec_helper"

RSpec.describe ApiAdaptor::HTTPErrorResponse do
  it "needs only a status code", :aggregate_failures do
    error = described_class.new(500)
    expect(error.code).to eq(500)
    expect(error.message).to eq("ApiAdaptor::HTTPErrorResponse")
    expect(error.error_details).to be_nil
    expect(error.http_body).to be_nil
  end

  it "keeps the message, details and body it is given", :aggregate_failures do
    error = described_class.new(500, "broken", { "error" => "x" }, "body")
    expect(error.message).to eq("broken")
    expect(error.error_details).to eq({ "error" => "x" })
    expect(error.http_body).to eq("body")
  end
end
