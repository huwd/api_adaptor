# frozen_string_literal: true

require "spec_helper"
require_relative "../../../.github/scripts/release"

RSpec.describe Release::Shell, :aggregate_failures do
  subject(:shell) { described_class.new }

  it "returns a command's output, and raises when it fails" do
    expect(shell.run("echo", "hello")).to eq("hello\n")
    expect { shell.run("false") }.to raise_error(Release::Error, "false failed")
  end

  it "returns only standard output, leaving warnings out" do
    expect(shell.run("sh", "-c", "echo out; echo warning >&2")).to eq("out\n")
  end

  it "includes what a failed command printed, such as RubyGems' reason for refusing a push" do
    expect { shell.run("sh", "-c", "echo Pushing gem; echo Refused >&2; exit 1") }
      .to raise_error(Release::Error, "sh -c echo Pushing gem; echo Refused >&2; exit 1 failed:\nPushing gem\nRefused")
  end

  it "tries a command, giving nil when it fails" do
    expect(shell.try("echo", "hello")).to eq("hello\n")
    expect(shell.try("false")).to be_nil
  end

  describe "#wait" do
    it "sleeps for the seconds given" do
      expect(Kernel).to receive(:sleep).with(10)
      shell.wait(10)
    end
  end

  describe "#rubygems_sha" do
    let(:url) { "https://rubygems.org/api/v2/rubygems/api_adaptor/versions/2.1.0.json" }

    it "returns the published gem's SHA-256" do
      stub_request(:get, url).to_return(body: { sha: "abc" }.to_json)
      expect(shell.rubygems_sha("2.1.0")).to eq("abc")
    end

    it "is nil when RubyGems has no such version" do
      stub_request(:get, url).to_return(status: 404)
      expect(shell.rubygems_sha("2.1.0")).to be_nil
    end

    it "raises on any other response, rather than guessing" do
      stub_request(:get, url).to_return(status: 500)
      expect { shell.rubygems_sha("2.1.0") }.to raise_error(Release::Error, "RubyGems returned 500 for api_adaptor 2.1.0")
    end
  end
end
