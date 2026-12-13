# frozen_string_literal: true

require "digest"
require "json"

# Stands in for git, gh, gem and RubyGems in the release script's specs,
# keeping just enough state to follow a release from check to finish.
class FakeReleaseShell
  attr_accessor :release, :signing_fails
  attr_reader :commands, :tags, :pushed

  def initialize(head:, before_source: nil, tags: {}, release: nil, rubygems_published: nil)
    @head = head
    @before_source = before_source
    @tags = tags
    @release = release
    @rubygems_published = rubygems_published
    @signing_fails = false
    @commands = []
    @pushed = []
  end

  def run(*command)
    @commands << command
    name, words = handler(command)
    output = send(name, *command.drop(words))
    output.is_a?(String) ? output : ""
  end

  def try(*command)
    @commands << command
    command.first == "git" ? @before_source : @release&.to_json
  end

  def rubygems_sha(_version)
    @rubygems_published && Digest::SHA256.hexdigest(@rubygems_published)
  end

  private

  # The method that answers a command, and how many of its words name it.
  def handler(command)
    return [:"release_#{command[2]}", 3] if command.first(2) == %w[gh release]

    [{ %w[git rev-parse] => :rev_parse, %w[git ls-remote] => :ls_remote,
       %w[gem build] => :gem_build, %w[gem push] => :gem_push,
       %w[bundle exec] => :bundle_exec }.fetch(command.first(2)), 2]
  end

  def rev_parse(*)
    "#{@head}\n"
  end

  def ls_remote(_origin, ref, *)
    name = ref.delete_prefix("refs/tags/")
    @tags[name] ? "#{@tags[name]}\t#{ref}\n" : ""
  end

  def gem_build(_gemspec, _flag, path)
    File.write(path, "built #{path}")
  end

  # bundle exec sigstore-cli sign FILE --bundle BUNDLE
  def bundle_exec(_tool, _sign, path, _flag, bundle)
    raise Release::Error, "bundle exec sigstore-cli failed" if @signing_fails

    File.write(bundle, "signature of #{File.read(path)}")
  end

  # gem push FILE --attestation BUNDLE: records the gem and its attestation.
  def gem_push(path, _flag, attestation)
    @pushed << [File.read(path), File.read(attestation)]
  end

  # gh release create TAG FILE --draft --target COMMIT ...
  def release_create(tag, path, *flags)
    target = flags[flags.index("--target") + 1]
    @release = { "isDraft" => true, "target" => target, "asset" => File.read(path), "tag" => tag }
  end

  # gh release download TAG --pattern NAME --dir DIR --clobber
  def release_download(_tag, *flags)
    path = File.join(flags[flags.index("--dir") + 1], flags[flags.index("--pattern") + 1])
    File.write(path, @release.fetch("asset"))
  end

  def release_edit(tag, *)
    @release["isDraft"] = false
    @tags[tag] = @release.fetch("target")
  end
end
