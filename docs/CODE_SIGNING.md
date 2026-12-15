# Code signing policy

Free code signing provided by [SignPath.io](https://about.signpath.io/), certificate by
[SignPath Foundation](https://signpath.org/).

> **Status:** the application to the SignPath Foundation program is in progress. Until it is approved, the Windows
> installer is published unsigned.

## What gets signed

- `Vynote.exe`, the Windows application.
- `Vynote-v<version>-windows-setup.exe`, the Windows installer published on the
  [GitHub releases page](https://github.com/santiagofr1/Vynote/releases).

Only files built from this repository are signed. The installer also contains libraries from upstream open source
projects (the Flutter engine and the plugins listed in `pubspec.yaml`), which are included as they are and are not
signed with this project's certificate.

## How releases are built and signed

- Every release is built by the public [Release workflow](../.github/workflows/release.yml) on GitHub-hosted runners,
  from the `main` branch of this repository. Nothing built on a personal machine is ever signed.
- The workflow uploads the unsigned files as GitHub Actions artifacts and submits them to SignPath, which verifies
  that they come from that workflow run before signing them.
- Every signing request is approved manually by an approver (see below) before it is signed.
- The private key is generated and kept in SignPath's hardware security module. This project never has access to it.

## Team roles

Vynote is maintained by a single person, who holds every role:

- **Committers and reviewers:** [santiagofr1](https://github.com/santiagofr1). Changes from anyone else arrive as pull
  requests and are reviewed by the maintainer before they are merged.
- **Approvers:** [santiagofr1](https://github.com/santiagofr1). Each signing request is approved by hand, release by
  release.

All team members use multi-factor authentication on GitHub and on SignPath.

## Privacy policy

This program will not transfer any information to other networked systems unless specifically requested by the user
or the person installing or operating it. The details are in the [privacy policy](../PRIVACY.md):

- Google Drive sync is off until the user turns it on. Then the notebooks go directly from the device to the user's
  own Google Drive, under [Google's privacy policy](https://policies.google.com/privacy).
- On Windows, the app looks for updates only when the user asks for it: it queries GitHub's public releases API for
  the latest version, and the request carries no user data. It is subject to [GitHub's privacy statement](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement).

## Reporting a problem

If you think a file signed for this project breaks this policy, open an issue at
[github.com/santiagofr1/Vynote/issues](https://github.com/santiagofr1/Vynote/issues) or write to
[support@signpath.io](mailto:support@signpath.io).
