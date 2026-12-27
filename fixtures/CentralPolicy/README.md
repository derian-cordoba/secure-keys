# CentralPolicy

One organization policy that every app follows: Acme's security team serves `org/base.yml` from one place, and the payments app's `.secure-keys-policy.yml` extends it:

```yaml
# app/.secure-keys-policy.yml
version: 1
extends:
  url: https://security.acme.example/secure-keys/base.yml
  token_env: ORG_POLICY_TOKEN

secrets:
  forbidden: ["legacy*"]   # adds to the central list
```

| Path | What it is |
|---|---|
| `org/base.yml` | The central policy: sources, forbidden names, generation, analytics, rotation, the minimum version, and the rules for exceptions |
| `org/broken/` | Central policies a host might serve by mistake: invalid YAML, an unknown key, one that extends another, one that lists exceptions |
| `app/` | The app: its policy, and a `.secure-keys.yml` reading two secrets with a wrapper script (`source: command`), so no Keychain is needed |
| `scripts/policy-server` | A stand-in for the host, on `127.0.0.1`. It serves `org/` only with the right bearer token, and some paths answer as a misconfigured host would (403, 500, a redirect, a body over 64 KiB) |
| `scripts/central-check` | Every scenario below, each in a throwaway copy of `app/` |

## Run it

You need secure-keys and Ruby. Xcode, the Keychain, a network and a Mac aren't needed: it runs on Linux too.

```bash
make central-check
# or, from a source checkout:
make central-check SECURE_KEYS="$PWD/../../bin/secure-keys"
```

The token and the secret values are random, and the script checks that no output contains them. It covers:

- **Pulling.**
  - `policy pull` keeps the copy and `lock.json` in the git-ignored `.secure-keys/policy/`, and sends the bearer token.
  - Builds and `doctor` then read only the copy, and make no request.
  - A build before any pull fails and says to run `policy pull`.
  - A token that isn't set fails before any request. A wrong one (401), or one without access (403), fails with a hint.
  - A host that answers 404 or 500, redirects, sends more than 64 KiB, or is down fails with its own message, and leaves the earlier copy as it was.
- **Pins and tampering.**
  - A download that matches `sha256:` is kept, and one that doesn't is refused and nothing is saved.
  - A copy edited by hand fails, pinned or not.
  - So does a copy pulled from another URL, a corrupt or deleted `lock.json`, and a deleted copy.
- **Central policies that are wrong.**
  - `pull` keeps none of the `org/broken/` files.
  - URLs that aren't HTTPS, `file://`, credentials in the URL and invalid URLs are refused.
  - A query string is sent, but kept out of messages and the lock.
- **`extends: path:`.**
  - A central policy inside the project, or in a checkout beside it, is read in place, and the phase lists it as an input.
  - A missing one fails, and `pull` has nothing to do.
  - With `SECURE_KEYS_POLICY` or `--policy`, the path is relative to that file.
- **The build phase, `doctor` and `policy show`.**
  - The phase lists the copy and its lock as inputs, for Xcode's script sandbox.
  - `doctor` passes a copy pulled today, and warns about one 8 days old, unless it is pinned.
  - `policy show` prints both files, the copy and the rules (`--format json` too).
- **Merging.**
  - Each setting takes the stricter value of the two files, and every permissive value in the app's file is ignored, so the build still refuses what the central policy refuses.
  - Two files with no source in common, or analytics forbidden in one and required in the other, are an error that names both files.
  - A minimum version above this secure-keys fails from either file.

Inside Xcode's script sandbox, see [`CentralPolicyApp`](../CentralPolicyApp). For exceptions, see [`PolicyExceptions`](../PolicyExceptions).
