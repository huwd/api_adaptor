# frozen_string_literal: true

require "api_adaptor/user_agent"

RSpec.describe ApiAdaptor::Configuration do
  include_context "with no application details"

  let(:config) { described_class.new }

  {
    app_name: "APP_NAME",
    app_version: "APP_VERSION",
    app_contact: "APP_CONTACT"
  }.each do |detail, variable|
    describe "##{detail}" do
      it "is nil when neither code nor #{variable} sets it" do
        expect(config.public_send(detail)).to be_nil
      end

      it "reads #{variable}" do
        ENV[variable] = "from the environment"
        expect(config.public_send(detail)).to eq("from the environment")
      end

      it "prefers a value set in code to #{variable}" do
        ENV[variable] = "from the environment"
        config.public_send(:"#{detail}=", "from code")
        expect(config.public_send(detail)).to eq("from code")
      end

      it "falls back to #{variable} when the value set in code is blank" do
        ENV[variable] = "from the environment"
        config.public_send(:"#{detail}=", "  ")
        expect(config.public_send(detail)).to eq("from the environment")
      end

      it "treats a blank #{variable} as unset, and strips spaces", :aggregate_failures do
        ENV[variable] = " "
        expect(config.public_send(detail)).to be_nil
        ENV[variable] = " padded "
        expect(config.public_send(detail)).to eq("padded")
      end
    end
  end

  describe "#strict_user_agent" do
    it "is off until set" do
      expect(config.strict_user_agent).to be(false)
    end
  end
end
