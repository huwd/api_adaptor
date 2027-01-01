{ pkgs, ... }:

{
  # CI runs the main jobs on Ruby 4.0 (and tests 3.3 and 3.4 too); match it.
  languages.ruby = {
    enable = true;
    package = pkgs.ruby_4_0;
    lsp.enable = false;
    # Use the Bundler that ships with Ruby, so it matches BUNDLED WITH in
    # Gemfile.lock. The nixpkgs bundler package lags behind.
    bundler.enable = false;
  };

  # Native extensions (bigdecimal, ffi, json, prism, racc, redcarpet...)
  # need a compiler, make and these headers.
  packages = with pkgs; [
    git
    gh
    gnumake
    pkg-config
    libffi
    libyaml
    zlib
  ];

  # Leave devenv's .env loading off; this only silences its hint that a
  # .env file exists. Set APP_* yourself when you need them.
  dotenv.disableHint = true;

  enterShell = ''
    bundle check >/dev/null 2>&1 || bundle install
  '';

  # `devenv test`: the default rake task runs specs, RuboCop and YARD.
  enterTest = ''
    set -e
    BUNDLE_FROZEN=true bundle install
    bundle exec rake
  '';
}
