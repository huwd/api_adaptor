# frozen_string_literal: true

# mutant loads this file for each of its partial runs, whose coverage
# means nothing; with CI set, the gates would fail the mutant job even
# when every mutation is killed. Today mutant happens to load the library
# first, so SimpleCov sees no files at all; this keeps that from
# depending on load order.
unless defined?(Mutant)
  require "simplecov"
  SimpleCov.start do
    enable_coverage :branch
    add_filter %r{^/spec/}
    # SimpleCov skips paths starting with a dot by default, which would
    # leave the release script in .github/scripts out of the gates.
    remove_filter(/\A\..*/)
    # devenv installs gems under .devenv/ in the project, where SimpleCov
    # would otherwise count them.
    add_filter %r{\A\.devenv/}

    # CI providers set CI to "true"; any value turns the gates on.
    if ENV["CI"]
      coverage(:line) do
        minimum 95
        minimum 90, per: :file
      end
      coverage(:branch) do
        minimum 90
        minimum 80, per: :file
      end
    end
  end
end

require "api_adaptor"
require "webmock/rspec"
require "timecop"

RSpec.configure do |config|
  # Enable flags like --only-failures and --next-failure
  config.example_status_persistence_file_path = ".rspec_status"

  # Disable RSpec exposing methods globally on `Module` and `main`
  config.disable_monkey_patching!

  config.expect_with :rspec do |c|
    c.syntax = :expect
  end

  # Every example starts from the same application details, whatever
  # APP_* the environment running the specs has, so User-Agent headers
  # are predictable and the warning about unset details stays quiet.
  # Specs about unset details include "with no application details".
  config.before do
    ApiAdaptor.reset_configuration!
    ApiAdaptor.configure do |c|
      c.app_name = "SpecApp"
      c.app_version = "1.0"
      c.app_contact = "specs@example.com"
    end
  end
end

RSpec.shared_context "with no application details" do
  around do |example|
    saved = ApiAdaptor::UserAgent::VARIABLES.values.to_h { |name| [name, ENV.fetch(name, nil)] }
    begin
      saved.each_key { |name| ENV.delete(name) }
      example.run
    ensure
      saved.each { |name, value| ENV[name] = value }
    end
  end

  # Runs after the global before hook, which sets the details.
  before { ApiAdaptor.reset_configuration! }
end
