# frozen_string_literal: true

require "api_adaptor/null_logger"

RSpec.describe ApiAdaptor::NullLogger do
  subject { logger }

  let(:logger) { described_class.new }

  it { is_expected.to respond_to(:unknown) }
  it { is_expected.to respond_to(:fatal) }
  it { is_expected.to respond_to(:error) }
  it { is_expected.to respond_to(:warn) }
  it { is_expected.to respond_to(:info) }
  it { is_expected.to respond_to(:debug) }

  it "returns nil when calling info" do
    expect(logger.info("some message")).to be_nil
  end

  it "returns nil when calling fatal" do
    expect(logger.fatal("some message")).to be_nil
  end

  it "returns nil when calling unknown" do
    expect(logger.unknown("some message")).to be_nil
  end

  it "accepts multiple args and returns nil for info" do
    expect(logger.info("msg", key: "value")).to be_nil
  end

  it "returns false for debug?" do
    expect(logger).not_to be_debug
  end

  it "returns false for info?" do
    expect(logger).not_to be_info
  end

  it "returns false for error?" do
    expect(logger).not_to be_error
  end

  it "returns false for warn?" do
    expect(logger).not_to be_warn
  end

  it "returns false for fatal?" do
    expect(logger).not_to be_fatal
  end

  %i[unknown fatal error warn info debug].each do |level|
    it "does nothing for #{level}, whatever it is given", :aggregate_failures do
      expect { expect(logger.public_send(level, "message", key: "value")).to be_nil }
        .not_to output.to_stderr
    end
  end

  %i[fatal? error? warn? info? debug?].each do |predicate|
    it "answers false to #{predicate}" do
      expect(logger.public_send(predicate)).to be(false)
    end
  end
end
