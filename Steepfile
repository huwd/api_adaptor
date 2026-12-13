# frozen_string_literal: true

# Steep checks lib/ against the signatures in sig/. sig-shims/ holds
# signatures for dependencies that have none; it is not shipped.
D = Steep::Diagnostic

target :lib do
  signature "sig", "sig-shims"
  check "lib"
  library "cgi", "json", "openssl", "socket", "time"

  # Lenient to start with, as issue #130 proposes. D::Ruby.default
  # reports 13 more problems, nearly all places Steep cannot see a nil
  # check (a method called twice, an instance variable tested earlier).
  # Tighten to D::Ruby.default once lib/ checks cleanly at that level.
  configure_code_diagnostics(D::Ruby.lenient)
end
