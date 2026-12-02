# Security

Tuck holds the Accessibility permission, which lets it read other apps'
interfaces and post mouse and keyboard events, so security reports are taken
seriously.

## Reporting a vulnerability

Please report it privately through GitHub: open the repository's **Security**
tab and choose **Report a vulnerability**
(<https://github.com/bagels-io/tuck/security/advisories/new>). Do not open a
public issue for a security problem.

Include what you found, how to reproduce it, and the macOS and Tuck versions.
You should get a reply within a week.

## Scope

- The app in this repository and its build scripts.
- The README's "Privacy" section describes what Tuck reads, stores and sends.
  A way to make Tuck behave differently from what is written there, or to make
  it use its permission on another app's behalf, is a vulnerability.

Known and documented limitations (see the README) are not vulnerabilities:
the local self-signed development certificate, unnotarised releases, and the
development test hooks, which are off unless switched on with `defaults`.
