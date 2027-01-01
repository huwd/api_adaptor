## [Unreleased]

## [2.2.0] - 2027-01-01

### Added

- Support for Ruby 4.1. Every change is now tested on Ruby 3.3, 3.4,
  4.0 and 4.1.
- `ApiAdaptor.configure`, to set the application's name, version and
  contact in code rather than only in `APP_NAME`, `APP_VERSION` and
  `APP_CONTACT`. A value set in code wins over the environment.
- `Base.user_agent_product`, for a gem built on api_adaptor to name
  itself in the `User-Agent` of its client's requests, and the
  `user_agent_products:` option on `JsonClient.new` it passes.
- `strict_user_agent`, which makes a request raise
  `ApiAdaptor::UserAgentIncomplete` while any application detail is
  unset.

### Changed

- `User-Agent` now ends with `api_adaptor/<version>`, and leaves out
  any application detail that is unset instead of sending a
  placeholder. With no details set, it was
  `Ruby ApiAdaptor App/Version not stated (Contact not stated)` and is
  now `api_adaptor/2.2.0`. With all of them set, it was
  `MyTool/1.2 (me@example.org)` and is now
  `MyTool/1.2 (me@example.org) api_adaptor/2.2.0`. Update any test stub
  that matches the whole header, or build it with
  `JsonClient.default_request_headers`.
- While any detail is unset, api_adaptor warns once per process on
  stderr, naming the unset variables. Set them to silence it.

### Fixed

- A negative `max_logged_body_size` leaves the body out, as 0 does.
  Before, the first error response raised `NoMethodError` instead of
  the HTTP error.

## [2.1.1] - 2026-12-13

### Fixed

- Published gems carry a Sigstore attestation again, so RubyGems.org
  shows the workflow run that built each one. 2.1.0 was published
  without one.

## [2.1.0] - 2026-12-13

### Added

- Each release has a GitHub Release, with its changelog section as the
  notes and the published `.gem` attached.
- RBS type signatures for the public API ship in `sig/`, so code that
  uses api_adaptor can be type-checked with Steep or an RBS-aware
  editor.

### Removed

- Support for Ruby 3.2, which reached end of life on 31 March 2026.
  api_adaptor now needs Ruby 3.3 or later. Bundler keeps projects on
  Ruby 3.2 at api_adaptor 2.0.0.

### Fixed

- A `Cache-Control` age with no value, such as `max-age` without
  `=seconds`, reads as 0, like a value that is not a number, so the
  response counts as already expired. Before, `max_age`,
  `shared_max_age` and `reverse_max_age` raised `NoMethodError`, and so
  did `Response#expires_at` and `#expires_in`.

## [2.0.0] - 2026-12-12

### Upgrading from 1.x

2.0.0 changes defaults to make requests safer. Check these before upgrading; each is described in full below.

- HTTPS certificates are now verified. For a server with a private CA or self-signed certificate, pass `ssl_ca_file:`; use `verify_ssl: false` only for local testing.
- Cross-origin redirects drop `Authorization`, `Proxy-Authorization` and `Cookie` headers in any case. Set `forward_auth_on_cross_origin_redirects: true` if a redirect must keep them.
- Pagination raises `ApiAdaptor::CrossOriginLink` for a `Link` URL on another origin.
- Responses over 10 MB raise `ApiAdaptor::ResponseTooLarge`. Set `max_response_size:` to fetch larger ones.
- `ApiAdaptor::Base.new` raises `InvalidAPIURL`, and requests raise `ApiAdaptor::InvalidUrl`, for URLs that are not `http` or `https`.
- Logs and exception messages redact credentials and shorten error bodies to 500 bytes.
- `addressable` is no longer a dependency. Add it to your own Gemfile if your application uses it.

### Changed
- `ApiAdaptor::Base.new` now raises `InvalidAPIURL` unless the endpoint is an `http` or `https` URL with a host. It previously accepted any string matching the RFC 3986 grammar, including `javascript:`, `file:` and `ftp:` URLs the client cannot use.
- Logged URLs and exception messages now redact credentials: a `user:password@` part, and the values of query parameters whose names suggest a secret, such as `api_key`, `access_token`, `signature` or `password`. Set `redact_params:` to redact more names. Callers that parse `request_uri` from the logs will see `[REDACTED]` in place of those values.
- Error response bodies in log entries and in `HTTPErrorResponse` messages are now cut to their first 500 bytes, with a note of the full length. Set `max_logged_body_size:` to change the limit, `0` to leave bodies out, or `nil` for the old behaviour. `HTTPErrorResponse#http_body` still has the whole body.
- Response bodies over 10 MB now raise `ApiAdaptor::ResponseTooLarge` instead of being read into memory. Set `max_response_size:` to a larger number of bytes, or to `nil` to turn the limit off, if you fetch larger responses.

### Removed
- Removed the private `ApiAdaptor::Base#uri_encode` helper and the runtime dependency on `addressable`. Nothing in the gem called it, and it raised `NameError` unless the application had loaded Addressable itself. A subclass that needs to encode a value for a URL path can use `ERB::Util.url_encode`, which also escapes `/`, `?` and `#`.

### Fixed
- An unparseable request URL is now logged with status `invalid_uri`, like every other failed request. It still raises `ApiAdaptor::InvalidUrl` with the same message.
- An error with no HTTP status code is now logged with `"status":null` rather than `"status":0`.
- `post_json`, `put_json`, `patch_json` and `delete_json` no longer add `Content-Type` to the headers hash passed in by the caller.
- `ApiAdaptor::Base.new` no longer adds `:endpoint_url` to the options hash passed in by the caller.
- `Response#expires_at` and `#expires_in` return `nil` instead of raising `ArgumentError` when a `Date` or `Expires` header does not parse.
- Relative pagination links, such as `</items?page=2>; rel="next"`, are now resolved against the page's URL. They previously raised `ArgumentError`.
- `ListResponse#with_subsequent_pages` stops when a `next` link names a page it has already fetched. A cycle of links previously made it yield the same results forever.
- A URL or redirect with a scheme other than `http` or `https`, such as `ftp:`, `file:` or `mailto:`, now raises `ApiAdaptor::InvalidUrl`. rest-client raised a bare `ArgumentError` for some of these, and sent others, such as `mailto:a@example.com`, to `http://example.com`. A URL with no scheme is still treated as `http`.

### Security
- `ListResponse#next_page`, `#previous_page` and `#with_subsequent_pages` now follow only `Link` URLs on the origin the list was first requested from, as the client does for redirects by default. A link to another scheme, host or port raises `ApiAdaptor::CrossOriginLink`. Earlier versions followed any `Link` URL with the client's credentials, so an API response, or anyone able to change one, could send the caller's bearer token or Basic auth to a host of its choosing.
- Cross-origin redirects now remove caller-supplied `Authorization` and `Proxy-Authorization` headers whatever their case. Previously only the exact spellings `Authorization` and `Proxy-Authorization` were removed, so a header passed as `authorization`, `proxy-authorization` or a symbol such as `:authorization` was sent to the redirect target.
- Cross-origin redirects now also remove a caller-supplied `Cookie` header. Set `forward_auth_on_cross_origin_redirects: true` to keep sending credentials to the new origin.
- HTTPS requests now verify the server's TLS certificate. Earlier versions passed `verify_ssl: OpenSSL::SSL::VERIFY_NONE` on every HTTPS request, so anyone able to intercept a connection could read bearer tokens and basic auth credentials, and alter responses. The override dated from rest-client 1.6, when `VERIFY_NONE` was the default; rest-client 1.7.0 made `VERIFY_PEER` the default in 2014. If you call a server whose certificate your system does not trust, requests now fail.

### Added
- `ssl_ca_file:` option to trust a specific CA or self-signed certificate, for example a local test server's.
- `verify_ssl: false` option to turn certificate verification off for local testing. The client logs a warning the first time it makes a request with it.
- `ApiAdaptor::SSLVerificationError`, raised and logged when a server's certificate cannot be verified. Previously the underlying `RestClient::SSLCertificateNotVerified` escaped.
- `ApiAdaptor::CrossOriginLink`, raised when a pagination link leaves the list's origin.
- `ApiAdaptor::Redaction`, which redacts credentials in URLs and shortens response bodies. The client uses it for everything it logs and every exception message it builds.
- `max_response_size:` option and `ApiAdaptor::ResponseTooLarge`. The client refuses a `Content-Length` over the limit before reading, and stops reading a body as soon as it passes the limit.

## [1.0.4] - 2026-08-31

### Changed
- Updated GitHub Actions dependencies: ruby/setup-ruby v1.316.0, github/codeql-action v4 (autobuild/init/analyze), actions/upload-pages-artifact v5.0.0, rubygems/release-gem v1.4.0.
- Updated bundled development dependencies: rubocop 1.89.0, rubocop-ast 1.50.0, webmock 3.26.3, yard 0.9.45, json 2.21.2, parser 3.3.12.0, language_server-protocol 3.17.0.6.

## [1.0.3] - 2026-06-13

### Changed
- Updated GitHub Actions dependencies: actions/checkout v6.0.3, ruby/setup-ruby v1.310.0, github/codeql-action v4.36.2, rubygems/release-gem v1.3.0, actions/configure-pages v6.0.0.
- Updated bundled development dependencies: rubocop 1.87.0, rubocop-yard 1.2.0, yard 0.9.44.
- Release workflow now runs on Node 24.

## [1.0.2] - 2026-05-31

### Changed
- Removed Ruby 3.2 from CI test and lint matrices because Ruby 3.2 reached end-of-life on 2026-04-01.
- Ruby 3.2 remains installable for this release, but runtime support will be dropped in the next major release.

## [1.0.1] - 2026-05-31

### Changed
- Updated bundled gem dependencies to their latest compatible versions, including addressable, bigdecimal, json, rake, rubocop, timecop, webmock, and yard.
- Updated GitHub Actions dependencies, including ruby/setup-ruby v1.300.0, rubygems/release-gem v1.2.0, actions/deploy-pages v5.0.0, and refreshed CodeQL action pins.
- Use Ruby 3.4 for YARD documentation generation to keep docs builds compatible with the current toolchain.

## [1.0.0] - 2026-02-15

### Added
- YARD documentation for all public APIs (100% coverage)
- YARD documentation deployment to GitHub Pages
- CLAUDE.md development guide for AI assistants and contributors
- rubocop-yard plugin for documentation linting
- API Documentation section in README with links to hosted docs
- Development section in README with testing, coverage, and documentation commands
- Troubleshooting section in README for common issues
- Badges in README for CI status, gem version, and documentation

### Changed
- README enhanced with wikidata_adaptor best practices
- Default Rake task now includes YARD documentation generation
- RuboCop now enforces documentation standards via rubocop-yard
- GitHub Actions updated to use consistent SHA pinning across all workflows
- All development dependencies updated to latest compatible versions

### Fixed
- Standardized GitHub Actions versions across all workflows
- Updated ruby/setup-ruby to v1.288.0 in all workflows
- Updated rubygems/release-gem to v1.1.2 in release workflow
- Updated actions/configure-pages to v5.0.0 in pages workflow
- Updated actions/upload-pages-artifact to v4.0.0 in pages workflow
- Updated actions/deploy-pages to v4.0.5 in pages workflow
- Fixed invalid date format in CHANGELOG (2025-31-01 → 2025-01-31)

## [0.1.0] - 2025-01-31

- Improvements to 307, 308 redirect behaviour
- Greater configuration over redirect behaviour
- Add CI/CD to Rubygems
- Test against Ruby v4.0

## [0.0.2] - 2024-14-01

- Improvements to CI/CD
  - Enable CodeQL
  - Enable Dependabot
  - Enable Rubocop Testing
  - Enable unit testing against Ruby v3.2, v3.3, v3.4

## [0.0.1] - 2023-06-01

- Initial release

## [0.0.0] - 2023-05-29

- Bootstrapping
