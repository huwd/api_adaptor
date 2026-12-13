# Security policy

This page explains how to report a security vulnerability in the `api_adaptor` gem, which versions get fixes, and what happens after you report one.

## Report a vulnerability privately

Report vulnerabilities through GitHub's private vulnerability reporting:

1. Go to the [Security tab](https://github.com/huwd/api_adaptor/security) of the repository.
2. Select **Report a vulnerability**.
3. Describe the problem, the affected versions, and how to reproduce it. A reproduction that runs only on your own machine, for example with a local server or WebMock, is the most useful.

Do not open a public issue or pull request for a vulnerability. That discloses it before a fix is available.

## Supported versions

Security fixes go into the latest minor release only. If you use an older version, upgrade to get the fix.

| Version | Security fixes |
| ------- | -------------- |
| Latest minor release | Yes |
| Earlier releases | No |

## What happens after you report

- You should get an acknowledgement within 7 days.
- The maintainer works with you on the report in a private GitHub security advisory, and agrees a disclosure date with you.
- If the problem also affects other projects, for example a library this gem shares code with, the maintainer will coordinate disclosure with them before publishing.

## How fixes are released

Each security fix is released:

- as a patch release on [RubyGems](https://rubygems.org/gems/api_adaptor), with a matching [GitHub Release](https://github.com/huwd/api_adaptor/releases)
- with an entry under **Security** in the [changelog](CHANGELOG.md)
- with a published [GitHub security advisory](https://github.com/huwd/api_adaptor/security/advisories)

Reporters are credited in the advisory and the changelog, unless they ask not to be.
