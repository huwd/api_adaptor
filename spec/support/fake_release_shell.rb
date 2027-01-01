# frozen_string_literal: true

require "digest"
require "json"

# Stands in for git, gh, gem and RubyGems in the release script's specs,
# keeping just enough state to follow a release from check to finish.
class FakeReleaseShell
  SERVER_ERROR = "gh release create failed:\nHTTP 500 (https://api.github.com/repos/huwd/api_adaptor/releases)"

  attr_accessor :release, :signing_fails
  attr_reader :commands, :tags, :pushed
  # How each gh release create fails, in turn: :error (a server error),
  # :error_after_creating (a server error, though the draft was made,
  # without its gem) or :refused (an error that is not GitHub's).
  attr_writer :create_failures
  # Whether gh release view fails with a server error once a create has
  # been tried.
  attr_writer :view_fails_after_create
  # Commits other than HEAD that are on main.
  attr_writer :on_main
  # Where publishing a release puts its tag, if not on its target.
  attr_writer :publish_tags

  def initialize(head:, before_source: nil, tags: {}, release: nil, rubygems_published: nil)
    @head = head
    @before_source = before_source
    @tags = tags
    @release = release
    @rubygems_published = rubygems_published
    @signing_fails = false
    @on_main = []
    @commands = []
    @pushed = []
    @create_failures = []
  end

  # The seconds it was asked to wait, in turn.
  def waits = @commands.filter_map { |name, seconds| seconds if name == "wait" }

  def run(*command)
    @commands << command
    name, words = handler(command)
    output = send(name, *command.drop(words))
    output.is_a?(String) ? output : ""
  end

  def try(*command)
    @commands << command
    case command.first(2)
    when %w[git show] then @before_source
    when %w[git merge-base] then on_main?(command[3]) ? "" : nil
    end
  end

  def wait(seconds)
    @commands << ["wait", seconds]
  end

  def rubygems_sha(_version)
    @rubygems_published && Digest::SHA256.hexdigest(@rubygems_published)
  end

  private

  def on_main?(commit)
    commit == @head || @on_main.include?(commit)
  end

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

  # gh release view TAG --json ...
  def release_view(*)
    raise Release::Error, "gh release view failed:\nHTTP 502 (https://api.github.com/graphql)" if @view_fails_after_create && @create_tried
    raise Release::Error, "gh release view failed:\nrelease not found" unless @release

    @release.to_json
  end

  # gh release create TAG FILE --draft --target COMMIT ...
  def release_create(tag, path, *flags)
    @create_tried = true
    target = flags[flags.index("--target") + 1]
    draft = { "isDraft" => true, "targetCommitish" => target, "tag" => tag, "assets" => [], "asset" => nil }
    fail_create(@create_failures.shift, draft)
    @release = draft
    release_upload(tag, path)
  end

  def fail_create(failure, draft)
    case failure
    when :error then raise Release::Error, SERVER_ERROR
    when :refused then raise Release::Error, "gh release create failed:\nHTTP 422: Validation Failed"
    when :error_after_creating
      @release = draft
      raise Release::Error, SERVER_ERROR
    end
  end

  # gh release upload TAG FILE
  def release_upload(_tag, path)
    @release["assets"] << { "name" => File.basename(path) }
    @release["asset"] = File.read(path)
  end

  # gh release download TAG --pattern NAME --dir DIR --clobber
  def release_download(_tag, *flags)
    path = File.join(flags[flags.index("--dir") + 1], flags[flags.index("--pattern") + 1])
    File.write(path, @release.fetch("asset"))
  end

  def release_edit(tag, *)
    @release["isDraft"] = false
    @tags[tag] = @publish_tags || @release.fetch("targetCommitish")
  end
end
