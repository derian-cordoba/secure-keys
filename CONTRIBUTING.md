# Contributing

Thanks for helping. This page covers how changes move from a pull request to a release. For the code
itself (layout, style, tests), see [AGENTS.md](AGENTS.md).

## Branches

```text
feat/*, fix/*, chore/* ──squash──▶ develop ──(release/vX.Y.Z)──merge──▶ staging ──merge──▶ main ──▶ RubyGems
                                      ▲                                    │                │
                                      └──────────── sync ──────────────────┴──── sync ──────┘
```

| Branch | What it holds |
|---|---|
| `develop` | The default branch. Every pull request goes here. |
| `staging` | The next release, frozen and tested in depth: every fixture (macOS included), and the gem itself, built once and tested installed. |
| `main` | What is released. Every version that reaches `main` is published, after the maintainer approves it. |

Open your pull request against **`develop`**, and keep `## Unreleased` in `CHANGELOG.md` up to date with
what users will notice. Pull requests into `develop` are squash-merged, so one PR is one commit.

## Releases (maintainers)

1. **Cut.** Create `release/vX.Y.Z` from the `develop` commit to ship:

   ```bash
   git switch develop && git pull
   git push origin develop:refs/heads/release/vX.Y.Z
   ```

   `bump-version.yml` bumps the version, turns `## Unreleased` into `## X.Y.Z` and opens the pull request
   into `staging`.
2. **Test.** The pull request runs the release candidate checks (`rc`). Merge it with a merge commit.
   The push to `staging` builds the gem once and keeps it in a draft GitHub Release.
3. **Stabilize.** Fix anything found with a `fix/*` branch from `staging`, merged back into `staging`.
4. **Promote.** Open the pull request `staging → main` and merge it with a merge commit. `promotion-guard`
   checks that the draft was built from exactly this code.
5. **Publish.** Approve the `release` environment in the "Publish gem" run. It pushes the gem that was
   tested, publishes the Release and the tag, moves `v3` and updates Homebrew.
6. **Sync.** `sync-branches.yml` brings the release back into `staging` and `develop`; approve its pull
   request into `develop`.

**Hotfix.** For a fix that can't wait: `hotfix/vX.Y.Z` (the next patch) from `main`, with a
`## X.Y.Z` section in `CHANGELOG.md`. Its pull request goes straight to `main` and runs every release
check. After the release, the sync takes it back to `staging` and `develop`.

**Docs.** A fix to the website that can't wait: `docs/*` from `main`, changing only `docs/` and
Markdown. It publishes nothing.

## What enforces this

- Rulesets on `develop`, `staging` and `main`: pull requests only, one code-owner approval, the merge
  method of each branch, and the required checks.
- `promotion-guard` (`script/check-promotion`): which branch may merge into `staging` and `main`, and
  that a release has its version, CHANGELOG section and tested build.
- `rc` (`.github/workflows/rc.yml`): the release candidate checks.
- The `release` environment: only `main` deploys to it, and the maintainer approves each publish.
