# frozen_string_literal: true

require "zlib"

# Rantly prints a line per property unless told not to; it reads this
# when it is loaded.
ENV["RANTLY_VERBOSE"] ||= "0"
require "rantly"
require "rantly/rspec_extensions"

# Property specs generate their inputs with Rantly, which draws from
# Ruby's global random number generator. Each example seeds it from
# PROPERTY_SEED and its own description, so a run is repeatable and
# does not depend on the order examples run in.
#
#   bundle exec rspec spec/properties                                # as CI runs them
#   RANTLY_COUNT=1000 PROPERTY_SEED=$RANDOM bundle exec rspec spec/properties  # more, new cases
#
# A failure prints the generated value it failed on, and the seed to
# reproduce it.
module PropertyHelper
  SEED = Integer(ENV.fetch("PROPERTY_SEED", "20261212"))

  def self.seed_for(example)
    SEED ^ Zlib.crc32(example.full_description)
  end
end

RSpec.configure do |config|
  config.before(:each, :property) do |example|
    srand(PropertyHelper.seed_for(example))
  end

  config.after(:each, :property) do |example|
    next unless example.exception

    warn "Property failed with PROPERTY_SEED=#{PropertyHelper::SEED} " \
         "(example seed #{PropertyHelper.seed_for(example)})"
  end
end
