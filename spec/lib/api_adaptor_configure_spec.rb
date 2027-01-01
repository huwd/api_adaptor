# frozen_string_literal: true

require "api_adaptor/user_agent"

RSpec.describe ApiAdaptor do
  include_context "with no application details"

  describe ".configuration" do
    it "is the same Configuration each time" do
      expect(described_class.configuration).to be_a(ApiAdaptor::Configuration).and equal(described_class.configuration)
    end
  end

  describe ".configure" do
    it "yields the configuration and returns it", :aggregate_failures do
      returned = described_class.configure { |config| config.app_name = "BookEnricher" }
      expect(returned).to equal(described_class.configuration)
      expect(described_class.configuration.app_name).to eq("BookEnricher")
    end
  end

  describe ".reset_configuration!" do
    it "replaces the configuration with an empty one", :aggregate_failures do
      old = described_class.configure { |config| config.app_name = "BookEnricher" }
      fresh = described_class.reset_configuration!
      expect(fresh).to equal(described_class.configuration).and(have_attributes(app_name: nil))
      expect(fresh).not_to equal(old)
    end

    it "lets the warning about unset details appear again", :aggregate_failures do
      expect { ApiAdaptor::UserAgent.build }.to output.to_stderr
      described_class.reset_configuration!
      expect { ApiAdaptor::UserAgent.build }.to output(/APP_NAME/).to_stderr
    end
  end
end
