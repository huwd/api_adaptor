# frozen_string_literal: true

# Steep checks lib/ against the signatures in sig/. sig-shims/ holds
# signatures for dependencies that have none; it is not shipped.
D = Steep::Diagnostic

target :lib do
  signature "sig", "sig-shims"
  check "lib"
  library "cgi", "json", "openssl", "socket", "time"

  # The default level treats nil-related mistakes as errors. Where nil
  # cannot reach a line but Steep cannot see why, narrow the type with a
  # local variable or guard, or assert it with `#: Type` and say why.
  configure_code_diagnostics(D::Ruby.default)
end
