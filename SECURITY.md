# Security policy

`secure-keys` handles secrets, so security reports get priority over every other kind of issue.

## Supported versions

| Version | Supported |
|---|---|
| 3.1.x | ✅ Security and bug fixes |
| 3.0.x | ✅ Security fixes only, until 4.0 is released |
| 2.x and earlier | ❌ Not supported. The XCFramework mode in 2.x stores the key next to the ciphertext in a prebuilt binary, by design. [Migrate to build-phase mode](README.md#migrating-from-the-xcframework). |

Fixes ship as a new patch release. A published version is never replaced, because RubyGems doesn't allow it.

## Reporting a vulnerability

**Please don't open a public issue, pull request or discussion for a vulnerability.**

Report it privately through GitHub: **[Report a vulnerability](https://github.com/derian-cordoba/secure-keys/security/advisories/new)** (the *Security* tab, then *Report a vulnerability*).

Please include:

- the `secure-keys` version (`secure-keys --version`), your Ruby, Xcode and macOS versions;
- what an attacker can do, and what they need to have first (the repository, the app binary, CI logs, a developer machine…);
- steps or a minimal project that reproduces it.

**Never include a real secret in a report.** Use synthetic values such as `demo-api-key-123`.

## What to expect

This is a project maintained by one person, so these are best-effort targets, not guarantees:

- an acknowledgement within **5 business days**;
- a first assessment (accepted, needs more information, or out of scope) within **14 days**;
- for an accepted report, a fix and a GitHub Security Advisory, with a CVE when it applies. You are credited unless you ask not to be.

Please give us up to **90 days** to release a fix before disclosing it publicly. We'll agree on the date with you.

## Scope

[`docs/threat-model.md`](docs/threat-model.md) explains what `secure-keys` protects and from whom. In short:

**In scope**, for example:

- a secret value, or a secret's name, that ends up in the repository, a generated file that isn't git-ignored, CI or build logs, an error message, a scan or lint report, a baseline file, or analytics events;
- a stripped release binary that contains a plaintext value, a secret's name, or a whole AES key as contiguous bytes;
- a way to make two different builds reuse the same AES-GCM key and nonce;
- `validate scan` or `validate lint` printing a credential unmasked;
- a dependency or packaging problem in the published gem.

**Out of scope**, because they are documented limits rather than vulnerabilities:

- recovering a secret from an app you can run, with a debugger, Frida or a jailbroken device. Anything an app can decrypt, its user can decrypt too. Keep high-value secrets on a server (see the [security model](README.md#security-model));
- recovering a secret by fully reverse-engineering the decoder in the binary (static analysis). `secure-keys` raises the cost of this; it can't prevent it;
- an attacker who already controls the developer's macOS session, the CI runner, or the Xcode project;
- 2.x XCFramework mode;
- findings `validate scan` or `lint` misses (false negatives). Please open a regular issue for those.

## Security of this repository

- The gem is published from GitHub Actions only, with RubyGems MFA required (`rubygems_mfa_required`).
- `main` is protected by a ruleset: changes go through a pull request with one approval and a passing `tests` check, and are squash-merged.
- GitHub secret scanning is enabled.
