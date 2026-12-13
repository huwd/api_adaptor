# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require_relative "../../.github/scripts/release"
require "support/fake_release_shell"

RSpec.describe Release, :aggregate_failures do
  let(:changelog) do
    <<~MARKDOWN
      ## [Unreleased]

      ## [2.1.0] - 2026-12-14

      ### Fixed

      - A fix.

      ## [2.0.0] - 2026-12-12

      - Older.
    MARKDOWN
  end
  let(:out) { StringIO.new }
  let(:env) { { "BEFORE_SHA" => "b" * 40, "GITHUB_OUTPUT" => github_output } }
  let(:dir) { Dir.mktmpdir }

  def head
    "a" * 40
  end

  def github_output
    File.join(dir, "github_output")
  end

  def runner(shell)
    Release::Runner.new(shell: shell, env: env, out: out)
  end

  around do |example|
    Dir.chdir(dir) do
      FileUtils.mkdir_p("lib/api_adaptor")
      File.write("lib/api_adaptor/version.rb", %(module ApiAdaptor\n  VERSION = "2.1.0"\nend\n))
      File.write("CHANGELOG.md", changelog)
      example.run
    end
  ensure
    FileUtils.remove_entry(dir)
  end

  describe ".parse_version" do
    it "reads the version from version.rb's source" do
      expect(described_class.parse_version(%(  VERSION = "1.2.3-beta.1"\n))).to eq("1.2.3-beta.1")
    end

    it "is nil without a VERSION, or without a file" do
      expect(described_class.parse_version("module ApiAdaptor; end")).to be_nil
      expect(described_class.parse_version(nil)).to be_nil
    end
  end

  describe ".notes_for" do
    it "returns the section's body, up to the next version heading" do
      expect(described_class.notes_for(changelog, "2.1.0")).to eq("### Fixed\n\n- A fix.")
    end

    it "reads the last section to the end of the file" do
      expect(described_class.notes_for(changelog, "2.0.0")).to eq("- Older.")
    end

    it "matches the version exactly, not as a pattern or a prefix" do
      expect(described_class.notes_for(changelog, "2.1")).to be_nil
      expect(described_class.notes_for(changelog, "2x1x0")).to be_nil
    end

    it "accepts a heading with no date" do
      expect(described_class.notes_for("## [3.0.0]\n\n- New.\n", "3.0.0")).to eq("- New.")
    end
  end

  describe "check" do
    it "releases nothing when the version did not change" do
      shell = FakeReleaseShell.new(head:, before_source: %(VERSION = "2.1.0"))
      runner(shell).check

      expect(File.read(github_output)).to eq("release=false\n")
      expect(out.string).to include("Version 2.1.0 unchanged")
      expect(shell.commands).not_to include(a_collection_starting_with(%w[git ls-remote]))
    end

    it "releases a changed version, comparing with the commit before the push" do
      shell = FakeReleaseShell.new(head:, before_source: %(VERSION = "2.0.0"))
      runner(shell).check

      expect(File.read(github_output)).to eq("release=true\nversion=2.1.0\n")
      expect(shell.commands).to include(["git", "show", "#{"b" * 40}:lib/api_adaptor/version.rb"])
      expect(out.string).to include("Releasing 2.1.0 (was 2.0.0) from #{head}")
    end

    ["", "0" * 40].each do |before|
      it "compares with HEAD's parent when the push has no previous commit (#{before.inspect})" do
        env["BEFORE_SHA"] = before
        shell = FakeReleaseShell.new(head:)
        runner(shell).check

        expect(shell.commands).to include(["git", "show", "#{head}^:lib/api_adaptor/version.rb"])
        expect(out.string).to include("(was absent)")
      end
    end

    it "prints the outputs when there is no GITHUB_OUTPUT" do
      env.delete("GITHUB_OUTPUT")
      runner(FakeReleaseShell.new(head:, before_source: %(VERSION = "2.1.0"))).check

      expect(out.string).to end_with("release=false\n")
    end

    it "refuses a version with no changelog section" do
      File.write("CHANGELOG.md", "## [Unreleased]\n")

      expect { runner(FakeReleaseShell.new(head:)).check }
        .to raise_error(Release::Error, "CHANGELOG.md has no ## [2.1.0] section")
    end

    it "refuses a version whose tag is on another commit" do
      shell = FakeReleaseShell.new(head:, tags: { "v2.1.0" => "c" * 40 })

      expect { runner(shell).check }
        .to raise_error(Release::Error, "v2.1.0 already exists on #{"c" * 40}, not this commit #{head}")
    end

    it "carries on when the tag is already on this commit, to resume a release" do
      runner(FakeReleaseShell.new(head:, tags: { "v2.1.0" => head })).check

      expect(File.read(github_output)).to eq("release=true\nversion=2.1.0\n")
    end

    it "refuses a version.rb without a VERSION" do
      File.write("lib/api_adaptor/version.rb", "module ApiAdaptor; end\n")

      expect { runner(FakeReleaseShell.new(head:)).check }
        .to raise_error(Release::Error, "No VERSION in lib/api_adaptor/version.rb")
    end
  end

  describe "a release from start to finish" do
    # Each step runs in a new Runner, as each runs in its own CI step.
    let(:shell) { FakeReleaseShell.new(head:) }

    before { runner(shell).prepare }

    it "drafts the release on this commit, with the changelog section and the built gem" do
      expect(shell.release).to include("isDraft" => true, "target" => head, "tag" => "v2.1.0")
      expect(File.read("pkg/release-notes.md")).to eq("### Fixed\n\n- A fix.\n")
      expect(File.read("pkg/api_adaptor-2.1.0.gem")).to eq("built pkg/api_adaptor-2.1.0.gem")
    end

    it "signs the gem attached to the draft, then pushes it with that attestation" do
      runner(shell).push

      gem = "built pkg/api_adaptor-2.1.0.gem"
      expect(shell.pushed).to eq([[gem, "signature of #{gem}"]])
      expect(shell.commands.map(&:first).last(2)).to eq(%w[bundle gem])
      expect(out.string).to include("Pushed api_adaptor-2.1.0.gem to RubyGems with a Sigstore attestation")
    end

    it "publishes the draft, which tags this commit" do
      runner(shell).finish

      expect(shell.tags).to eq("v2.1.0" => head)
      expect(out.string).to include("Published v2.1.0 at #{head}")
    end
  end

  describe "prepare" do
    it "reuses a draft's gem rather than building another" do
      shell = FakeReleaseShell.new(head:, release: { "isDraft" => true, "target" => head, "asset" => "first build" })
      runner(shell).prepare

      expect(shell.commands).not_to include(a_collection_starting_with(%w[gem build]))
      expect(File.read("pkg/api_adaptor-2.1.0.gem")).to eq("first build")
      expect(out.string).to include("Resuming the draft release v2.1.0")
    end

    it "fetches the gem of a release already published" do
      shell = FakeReleaseShell.new(head:, tags: { "v2.1.0" => head },
                                   release: { "isDraft" => false, "target" => head, "asset" => "released" })
      runner(shell).prepare

      expect(File.read("pkg/api_adaptor-2.1.0.gem")).to eq("released")
      expect(out.string).to include("v2.1.0 is already published")
    end

    it "refuses when the tag is on another commit" do
      shell = FakeReleaseShell.new(head:, tags: { "v2.1.0" => "c" * 40 })

      expect { runner(shell).prepare }.to raise_error(Release::Error, /already exists on c{40}/)
    end
  end

  describe "push" do
    before do
      FileUtils.mkdir_p("pkg")
      File.write("pkg/api_adaptor-2.1.0.gem", "the gem")
    end

    it "signs with the pinned sigstore-cli and pushes with the bundle it writes" do
      shell = FakeReleaseShell.new(head:)
      runner(shell).push

      gem = "pkg/api_adaptor-2.1.0.gem"
      expect(shell.commands).to include(["bundle", "exec", "sigstore-cli", "sign", gem, "--bundle", "#{gem}.sigstore.json"],
                                        ["gem", "push", gem, "--attestation", "#{gem}.sigstore.json"])
    end

    it "pushes nothing when signing fails, rather than pushing unsigned" do
      shell = FakeReleaseShell.new(head:)
      shell.signing_fails = true

      expect { runner(shell).push }.to raise_error(Release::Error, "bundle exec sigstore-cli failed")
      expect(shell.pushed).to be_empty
    end

    it "skips a gem RubyGems already has" do
      shell = FakeReleaseShell.new(head:, rubygems_published: "the gem")
      runner(shell).push

      expect(shell.pushed).to be_empty
      expect(shell.commands).not_to include(a_collection_starting_with(%w[bundle exec]))
      expect(out.string).to include("RubyGems already has this api_adaptor-2.1.0.gem")
    end

    it "refuses when RubyGems has a different file for the version" do
      shell = FakeReleaseShell.new(head:, rubygems_published: "another gem")

      expect { runner(shell).push }.to raise_error(Release::Error, /RubyGems has a different api_adaptor 2.1.0/)
      expect(shell.pushed).to be_empty
    end
  end

  describe "finish" do
    it "refuses when the published tag is not on this commit" do
      shell = FakeReleaseShell.new(head:, release: { "isDraft" => true, "target" => "c" * 40, "asset" => "gem" })

      expect { runner(shell).finish }.to raise_error(Release::Error, "v2.1.0 points to #{"c" * 40}, not #{head}")
    end
  end
end
