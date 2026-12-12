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

desc "Report complexity, duplication and smells (RubyCritic), and methods nothing calls (debride)"
task :quality do
  sh "bundle exec rubycritic lib --no-browser --format console --format html"
  # debride needs prism 1, which conflicts with the bundle's prism 2, so it
  # runs outside the bundle: gem install debride -v 1.15.2
  Bundler.with_unbundled_env do
    if system("debride --help", out: File::NULL, err: File::NULL)
      sh "debride --whitelist .debride-allowlist lib"
    else
      warn "debride is not installed; skipping it. Install it with: gem install debride -v 1.15.2"
    end
  end
end
