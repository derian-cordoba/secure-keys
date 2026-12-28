@AGENTS.md

## Claude Code notes

- **Commits:** use the maintainer's configured git identity and never add a `Co-Authored-By` trailer. Commit, push, merge or publish only when asked.
- **Releases are irreversible.** Approving the `release` environment in `publish-gem.yml` publishes the gem. Confirm before approving or merging into `main`, and never re-run a publish for a version that is already on RubyGems; finish any skipped steps (tag, Release, formula) by hand instead.
- **Branches:** PRs go to `develop` (the default). Never push to `staging` or `main` directly; follow AGENTS.md, "Branches and releases".
- **This machine may not have full Xcode.** If `xcodebuild` fails with a Command Line Tools error, rely on CI for `script/test-xcode` and say that the Xcode builds were not run locally. `swiftc` with CryptoKit is usually available, so the `:swift` specs still run.
- **Use `gh`** for pull requests, CI runs and releases (`gh pr checks`, `gh run watch`, `gh release`).
- **Before any commit,** run `bundle exec rspec` and `bundle exec rubocop` and report the actual counts.
