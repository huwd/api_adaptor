#!/usr/bin/env ruby
# frozen_string_literal: true

# Publishes api_adaptor when a push to main changes its version. ci.yml
# runs each step after every blocking check passes:
#
#   check    Did this push change the version, or does an unchanged
#            version have a changelog section but no tag, as after a
#            failed release? If so, is its tag free or already on this
#            commit? Read-only; it runs before the release environment
#            asks for approval.
#   prepare  Create a draft GitHub Release on this commit, with the
#            changelog section as notes and the built gem attached, or
#            reuse an existing draft, whose commit must be on main; then
#            download that gem to pkg/. Needs GH_TOKEN.
#   push     Sign pkg/'s gem with Sigstore and push it to RubyGems with
#            that attestation, unless the version is already there; then
#            it must be the same file. Needs RubyGems credentials, the
#            job's GitHub OIDC token for signing, and BUNDLE_GEMFILE set
#            to .github/release/Gemfile, which pins sigstore-cli.
#   finish   Publish the draft, which creates the tag on its commit.
#            Needs GH_TOKEN.
#
# Each step can run again after a failure: a rerun reuses the draft's gem
# rather than building a new one, so what reaches RubyGems is always the
# file attached to the release. When a rerun cannot succeed, a fix merged
# to main resumes the release from the draft.
#
# GitHub sometimes answers a request with a server error (HTTP 5xx) that
# a moment later it would not. prepare tries creating the draft up to
# CREATE_ATTEMPTS times, first checking whether GitHub made it anyway:
# if so it resumes that draft, attaching the gem when it has none.

require "digest"
require "fileutils"
require "json"
require "net/http"
require "open3"
require "uri"

# Publishes api_adaptor when a version bump reaches main; see above.
module Release
  GEM = "api_adaptor"
  VERSION_FILE = "lib/api_adaptor/version.rb"
  CHANGELOG = "CHANGELOG.md"
  NO_COMMIT = /\A0+\z/
  # What gh prints when GitHub answers with a server error.
  SERVER_ERROR = /\bHTTP 5\d\d\b/
  CREATE_ATTEMPTS = 3
  # Seconds to wait before each further attempt, times the attempts so far.
  RETRY_WAIT = 10
  NOTES_PATH = "pkg/release-notes.md"

  class Error < StandardError; end

  module_function

  # The version a version.rb file declares, or nil.
  def parse_version(source)
    source.to_s[/^\s*VERSION\s*=\s*["']([^"']+)["']/, 1]
  end

  # The body of a version's changelog section, without its heading, or
  # nil when there is no "## [X.Y.Z]" heading for it.
  def notes_for(changelog, version)
    heading = /\A## \[#{Regexp.escape(version)}\](?:[ \t-]|$)/
    lines = changelog.lines
    start = lines.index { |line| line.match?(heading) } or return nil
    body = lines[(start + 1)..].take_while { |line| !line.start_with?("## ") }
    body.join.strip
  end

  # Runs commands, so specs can replace it.
  class Shell
    def run(*command)
      output, errors, status = Open3.capture3(*command)
      return output if status.success?

      # What the command printed says why, such as RubyGems' reason for
      # refusing a push.
      printed = (output + errors).strip
      failed = "#{command.first(3).join(" ")} failed"
      raise Error, printed.empty? ? failed : "#{failed}:\n#{printed}"
    end

    def try(*command)
      output, status = Open3.capture2(*command, err: File::NULL)
      status.success? ? output : nil
    end

    def wait(seconds)
      Kernel.sleep(seconds)
    end

    # The published gem's SHA-256, or nil if RubyGems has no such version.
    def rubygems_sha(version)
      uri = URI("https://rubygems.org/api/v2/rubygems/#{GEM}/versions/#{version}.json")
      response = Net::HTTP.get_response(uri)
      return nil if response.is_a?(Net::HTTPNotFound)
      raise Error, "RubyGems returned #{response.code} for #{GEM} #{version}" unless response.is_a?(Net::HTTPSuccess)

      JSON.parse(response.body).fetch("sha")
    end
  end

  # The GitHub Release for one version: finding it, drafting it with its
  # gem, and fetching that gem back.
  class GitHubRelease
    def initialize(shell:, out:, tag:, gem_path:)
      @shell = shell
      @out = out
      @tag = tag
      @gem_path = gem_path
    end

    # The release, or nil if there is none. Any other failure raises, so a
    # server error is never taken for "none" and answered with a second
    # draft.
    def fetch
      JSON.parse(@shell.run("gh", "release", "view", @tag, "--json", "isDraft,assets,targetCommitish"))
    rescue Error => e
      raise unless e.message.end_with?("release not found")
    end

    # Drafts the release on target with the gem, built here. After a
    # server error it waits, then resumes the draft if GitHub made it
    # anyway, or tries again.
    def create(target, notes)
      build_gem
      File.write(NOTES_PATH, "#{notes}\n")
      1.upto(CREATE_ATTEMPTS) do |attempt|
        return create_once(target)
      rescue Error => e
        raise unless e.message.match?(SERVER_ERROR) && attempt < CREATE_ATTEMPTS

        pause(attempt, e.message[SERVER_ERROR])
        made = fetch and return resume(made)
      end
    end

    # Carries on with a release an earlier run made, attaching the gem to
    # a draft that lacks it, as when GitHub made the draft but failed
    # before gh attached the gem.
    def resume(release)
      draft = release.fetch("isDraft")
      @out.puts draft ? "Resuming the draft release #{@tag}" : "#{@tag} is already published"
      return unless draft && release.fetch("assets").none? { |asset| asset.fetch("name") == gem_name }

      build_gem
      @shell.run("gh", "release", "upload", @tag, @gem_path)
      @out.puts "Attached #{gem_name} to the draft release #{@tag}"
    end

    # Replaces any local build with the gem attached to the release, so a
    # rerun pushes the same file the release carries.
    def download_gem
      FileUtils.mkdir_p("pkg")
      @shell.run("gh", "release", "download", @tag, "--pattern", gem_name, "--dir", "pkg", "--clobber")
    end

    private

    def gem_name = File.basename(@gem_path)

    # gem build --output does not create pkg/, which a fresh checkout lacks.
    def build_gem
      FileUtils.mkdir_p("pkg")
      @shell.run("gem", "build", "#{GEM}.gemspec", "--output", @gem_path)
    end

    def create_once(target)
      @shell.run("gh", "release", "create", @tag, @gem_path, "--draft", "--target", target,
                 "--title", @tag, "--notes-file", NOTES_PATH)
      @out.puts "Created the draft release #{@tag} with #{gem_name}"
    end

    def pause(attempt, error)
      delay = RETRY_WAIT * attempt
      @out.puts "GitHub could not create the draft release #{@tag} (#{error}); trying again in #{delay}s"
      @shell.wait(delay)
    end
  end

  # The four steps, each a public method; see the top of this file.
  class Runner
    def initialize(shell: Shell.new, env: ENV, out: $stdout)
      @shell = shell
      @env = env
      @out = out
    end

    # Writes release=true and the version to GITHUB_OUTPUT when this push
    # changed the version, or follows a release cut short, and the release
    # can go ahead.
    def check
      reason = release_reason
      @out.puts reason || "Version #{version} unchanged; nothing to release"
      return output(release: false) unless reason

      tag_free!(commit)
      output(release: true, version: version)
    end

    def prepare
      release = github.fetch
      target = release ? release.fetch("targetCommitish") : commit
      on_main!(target)
      tag_free!(target)
      release ? github.resume(release) : github.create(commit, notes)
      github.download_gem
    end

    def push
      published = @shell.rubygems_sha(version)
      if published.nil?
        sign_and_push
      elsif published == Digest::SHA256.file(gem_path).hexdigest
        # RubyGems takes attestations only with the push, so a version
        # already there keeps whatever it was pushed with.
        @out.puts "RubyGems already has this #{File.basename(gem_path)}"
      else
        raise Error, "RubyGems has a different #{GEM} #{version} (#{published}); not overwriting"
      end
    end

    def finish
      release = github.fetch or raise Error, "There is no #{tag} release to publish"
      target = release.fetch("targetCommitish")
      @shell.run("gh", "release", "edit", tag, "--draft=false")
      tagged = tag_commit
      raise Error, "#{tag} points to #{tagged}, not #{target}" unless tagged == target

      @out.puts "Published #{tag} at #{target}"
    end

    private

    def version
      @version ||= Release.parse_version(File.read(VERSION_FILE)) or raise Error, "No VERSION in #{VERSION_FILE}"
    end

    def tag = "v#{version}"

    def gem_path = "pkg/#{GEM}-#{version}.gem"

    def attestation_path = "#{gem_path}.sigstore.json"

    # Signing fails the step rather than pushing unsigned; a rerun signs
    # again.
    def sign_and_push
      @shell.run("bundle", "exec", "sigstore-cli", "sign", gem_path, "--bundle", attestation_path)
      @shell.run("gem", "push", gem_path, "--attestation", attestation_path)
      @out.puts "Pushed #{File.basename(gem_path)} to RubyGems with a Sigstore attestation"
    end

    def commit = @commit ||= @shell.run("git", "rev-parse", "HEAD").strip

    # The commit before this push, or HEAD's parent for a new branch.
    def base_commit
      before = @env.fetch("BEFORE_SHA", "")
      before.empty? || before.match?(NO_COMMIT) ? "#{commit}^" : before
    end

    def notes
      Release.notes_for(File.read(CHANGELOG), version) or
        raise Error, "#{CHANGELOG} has no ## [#{version}] section"
    end

    # The commit the tag names, or nil if there is no such tag.
    def tag_commit
      refs = @shell.run("git", "ls-remote", "origin", "refs/tags/#{tag}", "refs/tags/#{tag}^{}")
      # An annotated tag's peeled ref (^{}) is listed last and names the commit.
      refs.lines.last&.split&.first
    end

    # A draft from an earlier push must be on main: HEAD or its ancestor.
    def on_main!(target)
      return if @shell.try("git", "merge-base", "--is-ancestor", target, commit)

      raise Error, "The #{tag} release targets #{target}, which is not on main"
    end

    def tag_free!(target)
      tagged = tag_commit or return
      raise Error, "#{tag} already exists on #{tagged}, not this commit #{target}" unless tagged == target
    end

    # Why this push releases the version, or nil if it does not. Either
    # the version changed, or its release was cut short: the changelog has
    # a section for it, but it has no tag yet.
    def release_reason
      previous = Release.parse_version(@shell.try("git", "show", "#{base_commit}:#{VERSION_FILE}"))
      if previous != version
        notes
        "Releasing #{version} (was #{previous || "absent"}) from #{commit}"
      elsif tag_commit.nil? && Release.notes_for(File.read(CHANGELOG), version)
        "Resuming the unfinished release of #{version}: #{tag} is not tagged yet"
      end
    end

    def github = @github ||= GitHubRelease.new(shell: @shell, out: @out, tag: tag, gem_path: gem_path)

    def output(values)
      lines = values.map { |key, value| "#{key}=#{value}\n" }.join
      path = @env["GITHUB_OUTPUT"]
      path ? File.write(path, lines, mode: "a") : @out.print(lines)
    end
  end
end

# :nocov: - the command line entry point; specs drive Release::Runner directly.
if $PROGRAM_NAME == __FILE__
  step = ARGV.fetch(0) { abort "Usage: #{$PROGRAM_NAME} check|prepare|push|finish" }
  abort "Unknown step #{step}" unless %w[check prepare push finish].include?(step)

  begin
    Release::Runner.new.public_send(step)
  rescue Release::Error => e
    abort "::error::#{e.message}"
  end
end
# :nocov:
