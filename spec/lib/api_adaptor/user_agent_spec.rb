# frozen_string_literal: true

require "api_adaptor/user_agent"

RSpec::Matchers.define_negated_matcher :not_output, :output

RSpec.describe ApiAdaptor::UserAgent do
  include_context "with no application details"

  let(:library) { "api_adaptor/#{ApiAdaptor::VERSION}" }
  let(:config) { ApiAdaptor.configuration }

  def configure(name: nil, version: nil, contact: nil)
    config.app_name = name
    config.app_version = version
    config.app_contact = contact
  end

  describe ".build" do
    context "with every detail set" do
      before { configure(name: "BookEnricher", version: "1.4.0", contact: "books@example.org") }

      it "names the application, its version and contact, then api_adaptor" do
        expect(described_class.build).to eq("BookEnricher/1.4.0 (books@example.org) #{library}")
      end

      it "puts products between the application and api_adaptor, in order" do
        expect(described_class.build(["mytool-wikidata/1.0", "wikidata_adaptor/2.0.1"]))
          .to eq("BookEnricher/1.4.0 (books@example.org) mytool-wikidata/1.0 wikidata_adaptor/2.0.1 #{library}")
      end

      it "skips nil products" do
        expect(described_class.build([nil, "wikidata_adaptor/2.0.1"]))
          .to eq("BookEnricher/1.4.0 (books@example.org) wikidata_adaptor/2.0.1 #{library}")
      end

      it "warns about nothing" do
        expect { described_class.build }.not_to output.to_stderr
      end

      it "reads the configuration it is given" do
        other = ApiAdaptor::Configuration.new
        other.app_name = "Other"
        other.app_version = "2"
        other.app_contact = "other@example.org"
        expect(described_class.build(nil, other)).to eq("Other/2 (other@example.org) #{library}")
      end
    end

    context "with details unset" do
      before { allow(Kernel).to receive(:warn) }

      it "sends only api_adaptor when nothing is set" do
        expect(described_class.build).to eq(library)
      end

      it "leaves out an unset version" do
        configure(name: "BookEnricher", contact: "books@example.org")
        expect(described_class.build).to eq("BookEnricher (books@example.org) #{library}")
      end

      it "leaves out an unset contact" do
        configure(name: "BookEnricher", version: "1.4.0")
        expect(described_class.build(["wikidata_adaptor/2.0.1"])).to eq("BookEnricher/1.4.0 wikidata_adaptor/2.0.1 #{library}")
      end

      it "puts the contact last, and drops the version, when there is no name" do
        configure(version: "1.4.0", contact: "books@example.org")
        expect(described_class.build(["wikidata_adaptor/2.0.1"])).to eq("wikidata_adaptor/2.0.1 #{library} (books@example.org)")
      end

      it "skips nil products when there is no name" do
        configure(contact: "books@example.org")
        expect(described_class.build([nil, "wikidata_adaptor/2.0.1"])).to eq("wikidata_adaptor/2.0.1 #{library} (books@example.org)")
      end

      it "warns once per process, naming the unset variables and no values" do
        configure(version: "1.4.0")
        expect(Kernel).to receive(:warn).once
                                        .with("api_adaptor: User-Agent leaves out APP_NAME, APP_CONTACT: set them in the environment or with ApiAdaptor.configure")
        2.times { described_class.build }
      end

      it "writes the warning to stderr" do
        allow(Kernel).to receive(:warn).and_call_original
        expect { described_class.build }
          .to output("api_adaptor: User-Agent leaves out APP_NAME, APP_VERSION, APP_CONTACT: " \
                     "set them in the environment or with ApiAdaptor.configure\n").to_stderr
      end
    end

    context "with strict_user_agent set" do
      before { config.strict_user_agent = true }

      it "raises UserAgentIncomplete, naming the unset variables, instead of warning", :aggregate_failures do
        configure(name: "BookEnricher")
        expect { described_class.build }.to raise_error(
          ApiAdaptor::UserAgentIncomplete,
          "User-Agent leaves out APP_VERSION, APP_CONTACT: set them in the environment or with ApiAdaptor.configure"
        ).and(not_output.to_stderr)
      end

      it "raises every time, not just the first" do
        2.times { expect { described_class.build }.to raise_error(ApiAdaptor::UserAgentIncomplete) }
      end

      it "builds the header when every detail is set" do
        configure(name: "BookEnricher", version: "1.4.0", contact: "books@example.org")
        expect(described_class.build).to eq("BookEnricher/1.4.0 (books@example.org) #{library}")
      end
    end
  end

  describe ".reset_warning" do
    it "lets the warning appear again" do
      expect(Kernel).to receive(:warn).twice
      described_class.build
      described_class.reset_warning
      described_class.build
    end
  end
end
