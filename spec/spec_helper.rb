# frozen_string_literal: true

require "simplecov"
SimpleCov.start do
  enable_coverage :branch
  add_filter %r{^/spec/}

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
