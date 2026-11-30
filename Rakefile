# frozen_string_literal: true

require "bundler/gem_tasks"
require "rspec/core/rake_task"

RSpec::Core::RakeTask.new(:spec)

require "rubocop/rake_task"

RuboCop::RakeTask.new

require "yard"

YARD::Rake::YardocTask.new(:yard) do |t|
  t.stats_options = ["--list-undoc"]
end

task default: %i[spec rubocop yard]

desc "Run mutation testing (SINCE=<git ref> to mutate only code changed since that ref)"
task :mutant do
  args = %w[bundle exec mutant run]
  args += ["--since", ENV["SINCE"]] if ENV["SINCE"]
  sh(*args)
end
