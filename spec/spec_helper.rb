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
end
