# ApiAdaptor

[![CI](https://github.com/huwd/api_adaptor/actions/workflows/ci.yml/badge.svg)](https://github.com/huwd/api_adaptor/actions/workflows/ci.yml)
[![Gem Version](https://badge.fury.io/rb/api_adaptor.svg)](https://badge.fury.io/rb/api_adaptor)
[![Documentation](https://img.shields.io/badge/docs-YARD-blue.svg)](https://huwd.github.io/api_adaptor/)

A basic adaptor to send HTTP requests and parse the responses.
Intended to bootstrap the quick writing of Adaptors for specific APIs, without having to write the same old JSON request and processing time and time again.

## Installation

Install the gem and add to the application's Gemfile by executing:

```shell
bundle add api_adaptor
```

If bundler is not being used to manage dependencies, install the gem by executing:

```shell
gem install api_adaptor
```

## API Documentation

Full API documentation is available at [https://huwd.github.io/api_adaptor/](https://huwd.github.io/api_adaptor/)

Generate documentation locally:

```bash
bundle exec yard         # Generate docs to doc/
bundle exec yard server  # Preview at http://localhost:8808
```

## Releasing

A release is a pull request that changes `ApiAdaptor::VERSION`, refreshes
`Gemfile.lock` and moves the `## [Unreleased]` entries in `CHANGELOG.md`
under a new `## [X.Y.Z] - YYYY-MM-DD` heading. Merging it starts the release:

1. CI runs every check on the merged commit on `main`. The release check
   then confirms the version changed, that `CHANGELOG.md` has its section,
   and that no `vX.Y.Z` tag exists on another commit.
2. The release job waits for a maintainer to approve it in the `release`
   environment.
3. It builds the gem and attaches it to a draft GitHub Release, with the
   version's changelog section as the notes.
4. It signs that gem with a [Sigstore](https://www.sigstore.dev/)
   attestation and pushes both to RubyGems with Trusted Publishing.
   RubyGems shows the attestation on the version's page, linking it to
   the workflow run that built it. If signing fails, nothing is pushed.
5. It publishes the GitHub Release, which creates the `vX.Y.Z` tag on the
   merged commit.

A merge that does not change the version publishes nothing, unless the
version's release failed before it was tagged. If the job fails, rerun it:
it reuses the draft's gem, skips a push RubyGems already has, and refuses to
continue if RubyGems has a different file for the version. A failure the job
cannot get past, such as a bug in the release script, is fixed in a pull
request as usual. Merging it resumes the release from the existing draft,
which keeps its original commit and gets its tag there. The [Release dry run](https://github.com/huwd/api_adaptor/actions/workflows/release.yml)
workflow builds and checks the gem from any branch without publishing.
[Published versions](https://rubygems.org/gems/api_adaptor/versions)

## Usage

Use the ApiAdaptor as a base class for your API wrapper, for example:

```ruby
  class MyApi < ApiAdaptor::Base; end
```

Use your new class to create a client that can make HTTP requests to JSON APIs for:

```ruby
client = MyApi.new
client.get_json("http://some.endpoint/json")
client.post_json("http://some.endpoint/json", { "foo": "bar" })
client.put_json("http://some.endpoint/json", { "foo": "bar" })
client.patch_json("http://some.endpoint/json", { "foo": "bar" })
client.delete_json("http://some.endpoint/json", { "foo": "bar" })
```

You can also get a raw response from the API

```ruby
client.get_raw("http://some.endpoint/json")
```

### Redirects (3xx)

Some APIs return a `3xx` response (commonly `307`/`308`) with a `Location` header that points to the “real” URL.
`ApiAdaptor::JsonClient` follows these redirects in a controlled way so callers consistently receive a final JSON response.

#### Defaults

- Redirects are followed for `GET`/`HEAD` when the status is `301`, `302`, `303`, `307`, or `308`.
- `max_redirects` defaults to `3`.
- Cross-origin redirects (scheme/host/port change) are allowed by default, but credentials are **not** forwarded.
- Non-GET requests (`POST`, `PUT`, `PATCH`, `DELETE`) do **not** follow redirects by default.

#### Configuration

You can configure redirect behaviour by passing options into your `ApiAdaptor::Base` subclass (they are forwarded to `ApiAdaptor::JsonClient`):

```ruby
client = MyApi.new(
  "https://example.com",
  max_redirects: 3,
  allow_cross_origin_redirects: true,
  forward_auth_on_cross_origin_redirects: false,
  follow_non_get_redirects: false
)

client.get_json("https://example.com/some/endpoint.json")
```

Or, if you are using `ApiAdaptor::JsonClient` directly:

```ruby
client = ApiAdaptor::JsonClient.new(
  bearer_token: "SOME_BEARER_TOKEN",
  max_redirects: 3,
  allow_cross_origin_redirects: true,
  forward_auth_on_cross_origin_redirects: false
)

client.get_json("https://example.com/some/endpoint.json")
```

#### Security: auth and cross-origin redirects

Following redirects across origins can accidentally leak credentials (for example `Authorization` bearer tokens) to an unexpected host.
To reduce risk:

- By default, when the redirect target is cross-origin, the `Authorization`, `Proxy-Authorization` and `Cookie` headers are removed, whatever their case, and basic auth is not applied.
- To completely prevent cross-origin redirects, set `allow_cross_origin_redirects: false`.
- Only set `forward_auth_on_cross_origin_redirects: true` if you fully trust the redirect target.

#### Non-GET redirects (risk of replay)

Redirects for non-GET requests are risky because they may cause a request to be replayed (and potentially create duplicate side effects).
For that reason, redirect-following is disabled for non-GET requests by default.

If you do want to follow `307`/`308` for non-GET requests, you can opt in:

```ruby
client = MyApi.new(
  "https://example.com",
  follow_non_get_redirects: true
)

client.post_json("https://example.com/some/endpoint.json", { "a" => 1 })
```

#### Handling redirect failures

You can rescue these redirect-specific exceptions:

- `ApiAdaptor::TooManyRedirects` (exceeded `max_redirects`)
- `ApiAdaptor::RedirectLocationMissing` (a redirect response without a usable `Location`)

Example:

```ruby
begin
  client.get_json("https://example.com/some/endpoint.json")
rescue ApiAdaptor::TooManyRedirects, ApiAdaptor::RedirectLocationMissing => e
  # handle / log / retry / surface a friendly message
  raise e
end
```

### TLS certificate verification

HTTPS requests verify the server's certificate against your system's certificate store. A request to a server with an untrusted, expired or mismatched certificate fails.

To call a local test server with a self-signed certificate, trust that certificate rather than turning verification off:

```ruby
client = ApiAdaptor::JsonClient.new(ssl_ca_file: "config/local-ca.pem")
```

As a last resort for local testing, `verify_ssl: false` turns verification off for that client. The client then accepts any certificate, so never use it with real credentials or outside a local environment. It logs a warning the first time it makes a request.

```ruby
client = ApiAdaptor::JsonClient.new(verify_ssl: false)
```

Only `false` turns verification off; any other value leaves it on.

### Logging

Pass a `Logger` to see what the client does. It writes one JSON object per line:

| Entry | Level | Fields |
| ----- | ----- | ------ |
| A request starts | debug | `request_uri`, `start_time`, `action: "start"` |
| The server returns an error status | warn | `request_uri`, `start_time`, `end_time`, `status` (the HTTP status, or `null` if there is none), `body` |
| The request fails before a response, for example a refused connection, a timeout or an invalid URL | error | `request_uri`, `start_time`, `end_time`, `status` (such as `"refused"`, `"timeout"` or `"invalid_uri"`), `error_class`, `error_message` |
| `verify_ssl: false` is used, once for each client | warn | `status: "tls_verification_disabled"`, `message` |

Times are seconds since the Unix epoch, as floats.

Logs and error trackers are often readable by more people than an API's credentials, so the client keeps credentials and large bodies out of them:

- **URLs are redacted.** In `request_uri`, `error_message` and exception messages, a `user:password@` part and the values of sensitive query parameters become `[REDACTED]`. A parameter is sensitive if its name contains `token`, `secret`, `passw`, `signature`, `credential`, `session`, `auth` or `apikey` (or `api_key` or `api-key`), or is exactly `key`, `sig` or `code`, ignoring case. Add your own names with `redact_params:`.
- **Response bodies are shortened.** The `body` field, and the response body in an `HTTPErrorResponse` message, keep the first 500 bytes and say how long the body was. Set `max_logged_body_size:` to change the limit, to `0` to leave the body out, or to `nil` to keep all of it. `HTTPErrorResponse#http_body` and `#error_details` always have the whole body.

```ruby
client = ApiAdaptor::JsonClient.new(
  logger: Logger.new($stdout),
  redact_params: ["tenant_id"],
  max_logged_body_size: 200
)
```

### Response size limit

The client reads at most 10 MB of a response body. A larger body raises `ApiAdaptor::ResponseTooLarge`, and the client stops reading as soon as it passes the limit, so a broken or hostile server cannot make it use unbounded memory. A `Content-Length` over the limit is refused before any of the body is read. The limit counts the body after gzip or deflate decoding, and it applies to error responses as well.

Change the limit with `max_response_size:`, in bytes, or turn it off with `nil`:

```ruby
client = ApiAdaptor::JsonClient.new(max_response_size: 50 * 1024 * 1024)
client = ApiAdaptor::JsonClient.new(max_response_size: nil)
```

### Conventional usage

An example of how to use this repository to bootstrap an API can be found in the [WikiData REST adaptor](https://github.com/huwd/wikidata_adaptor) it was built for.

A REST API module can be created with:

```ruby
module MyApiAdaptor
  # Wikidata REST API class
  class RestApi < ApiAdaptor::Base
    def get_foo(foo_id)
      get_json("#{endpoint}/foo/#{CGI.escape(foo_id)}")
    end
  end
end
```

and can be wrapped in a top level module:

```ruby
module MyApiAdaptor
  class Error < StandardError; end

  def self.rest_endpoint
    ENV["MYAPI_REST_ENDPOINT"] || "https://example.com"
  end

  def self.rest_api
    MyApiAdaptor::RestApi.new(rest_endpoint)
  end
end
```

The intended convention is to have test helpers ship alongside the actual Adaptor code.
See [WikiData examples here](https://github.com/huwd/wikidata_adaptor/blob/main/lib/wikidata_adaptor/test_helpers/rest_api.rb).
This allows other applications that integrate the API Adaptor to easily mock out calls and receive representative data back.

## User-Agent

Every request sends a `User-Agent` header that names your application, its version and how to contact you, then api_adaptor:

```text
BookEnricher/1.4.0 (books@example.org) api_adaptor/2.2.0
```

Public APIs use this to tell clients apart and to reach whoever runs one that misbehaves. Wikimedia's [User-Agent policy](https://meta.wikimedia.org/wiki/User-Agent_policy), for example, asks for a descriptive name, a version and contact details, followed by the library, and says it may block clients with generic user agents without notice.

### Naming your application

Set the details in code:

```ruby
ApiAdaptor.configure do |config|
  config.app_name = "BookEnricher"
  config.app_version = BookEnricher::VERSION
  config.app_contact = "books@example.org"   # an email address or URL
end
```

or in the environment, as `APP_NAME`, `APP_VERSION` and `APP_CONTACT` (see `.env.example`). A value set in code wins over the environment. A blank value counts as unset.

If a detail is unset, the header leaves it out, and api_adaptor warns once on stderr, naming the unset variables. To raise `ApiAdaptor::UserAgentIncomplete` instead, before any request is sent, set:

```ruby
ApiAdaptor.configure { |config| config.strict_user_agent = true }
```

### Naming a gem built on api_adaptor

A gem that wraps an API names itself on its client class. Only that class, and classes that inherit from it, send the product:

```ruby
class WikidataAdaptor::RestApi < ApiAdaptor::Base
  user_agent_product "wikidata_adaptor", WikidataAdaptor::VERSION
end
```

```text
BookEnricher/1.4.0 (books@example.org) wikidata_adaptor/2.0.1 api_adaptor/2.2.0
```

Set application details in the application, not in the gem. A `JsonClient` built without `Base` takes the same products as an option: `JsonClient.new(user_agent_products: ["wikidata_adaptor/2.0.1"])`.

### In tests

`ApiAdaptor.reset_configuration!` discards what `configure` set, and lets the warning appear again. Stubs that match the whole header can build it with `ApiAdaptor::JsonClient.default_request_headers`.

## Development

After checking out the repo, run `bundle install` to install dependencies.

With [devenv](https://devenv.sh), `devenv shell` gives you Ruby 4.0, as CI
uses, and installs the bundle. With direnv, run `direnv allow` once to
enter it whenever you `cd` in. `devenv test` runs `bundle exec rake`.

### Running Tests

```bash
bundle exec rspec        # Run tests only
bundle exec rubocop      # Run linter only
bundle exec rake         # Run tests, linter, and build docs
```

### Code Coverage

SimpleCov tracks test coverage. View the report at `coverage/index.html` after running tests.

Current coverage: 92.3% line, 81.65% branch

### Type signatures

The gem ships [RBS](https://github.com/ruby/rbs) signatures for its public
API in `sig/`, so Steep and RBS-aware editors can check code that uses it.
With an RBS collection, `rbs collection install` picks them up from the
installed gem. Signatures for rest-client come from
[gem_rbs_collection](https://github.com/ruby/gem_rbs_collection).

### Documentation

Generate YARD documentation:

```bash
bundle exec yard         # Generate docs to doc/
bundle exec yard server  # Preview at http://localhost:8808
bundle exec yard stats   # View documentation coverage
```

### Quality Standards

- **Tests:** RSpec with WebMock for HTTP mocking
- **Linting:** RuboCop with rubocop-yard for documentation
- **Coverage:** SimpleCov. CI fails below 95% line or 90% branch coverage overall, or 90% line or 80% branch coverage in any one file.
- **Documentation:** YARD for all public APIs
- **Types:** RBS signatures in `sig/`, checked against `lib/` with Steep in CI

## Troubleshooting

### Redirects Not Following

By default, only GET/HEAD requests follow redirects. For POST/PUT/PATCH/DELETE:

```ruby
client = MyApi.new("https://example.com", follow_non_get_redirects: true)
```

### Timeout Errors

Default timeout is 4 seconds. Configure longer timeouts:

```ruby
client = MyApi.new("https://example.com", timeout: 10)
```

### Cross-Origin Redirect Security

By default, auth headers are stripped on cross-origin redirects. To allow (use with caution):

```ruby
client = MyApi.new(
  "https://example.com",
  forward_auth_on_cross_origin_redirects: true  # Security risk!
)
```

Or disable cross-origin redirects entirely:

```ruby
client = MyApi.new("https://example.com", allow_cross_origin_redirects: false)
```

## Contributing

To report a security vulnerability, follow the [security policy](SECURITY.md). Do not open a public issue.

Bug reports and pull requests are welcome on GitHub at <https://github.com/huwd/api_adaptor>. This project is intended to be a safe, welcoming space for collaboration, and contributors are expected to adhere to the [code of conduct](https://github.com/huwd/api_adaptor/blob/main/CODE_OF_CONDUCT.md).

## License

The gem is available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).

## Code of Conduct

Everyone interacting in the ApiAdaptor project's codebases, issue trackers, chat rooms and mailing lists is expected to follow the [code of conduct](https://github.com/huwd/api_adaptor/blob/main/CODE_OF_CONDUCT.md).
