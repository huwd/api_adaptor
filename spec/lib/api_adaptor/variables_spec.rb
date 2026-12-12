# frozen_string_literal: true

require "spec_helper"

RSpec.describe ApiAdaptor::Variables do
  {
    app_name: ["APP_NAME", "Ruby ApiAdaptor App"],
    app_version: ["APP_VERSION", "Version not stated"],
    app_contact: ["APP_CONTACT", "Contact not stated"]
  }.each do |method, (variable, default)|
    describe ".#{method}" do
      around do |example|
        saved = ENV.fetch(variable, nil)
        example.run
      ensure
        ENV[variable] = saved
      end

      it "reads #{variable}" do
        ENV[variable] = "from the environment"
        expect(described_class.public_send(method)).to eq("from the environment")
      end

      it "falls back to #{default.inspect} when #{variable} is not set" do
        ENV.delete(variable)
        expect(described_class.public_send(method)).to eq(default)
      end
    end
  end
end
