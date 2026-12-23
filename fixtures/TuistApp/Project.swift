// Tuist manifest for the TuistApp fixture. Requires Tuist 4 (`mise install`, with this folder's
// mise.toml, or `brew install tuist`).
//
// The secure-keys parts (the generated source, the .pre script and the SECURE_KEYS_ENV settings)
// were printed by:
//   secure-keys source phase --format tuist --environments Debug=development,Release=development
// Print them again after upgrading secure-keys: the script can change between releases.
//
// Tuist adds only files that exist when it generates the project, and .secure-keys/ is
// git-ignored, so run `secure-keys source phase --placeholder` before every `tuist generate`
// (`make generate` does both).
import ProjectDescription

let project = Project(
    name: "TuistApp",
    targets: [
        .target(
            name: "TuistApp",
            destinations: .iOS,
            product: .app,
            bundleId: "com.secure-keys.TuistApp",
            deploymentTargets: .iOS("18.0"),
            infoPlist: .default,
            sources: ["TuistApp/**", ".secure-keys/Generated/SecureKeys.swift"],
            resources: ["TuistApp/Assets.xcassets"],
            scripts: [
                .pre(
                    script: """
                    set -e
                    case "$(command -v ruby)" in ""|/usr/bin/ruby) export PATH="$HOME/.rbenv/shims:$HOME/.asdf/shims:$HOME/.local/share/mise/shims:/opt/homebrew/bin:/usr/local/bin:$PATH" ;; *) export PATH="$PATH:$HOME/.rbenv/shims:$HOME/.asdf/shims:$HOME/.local/share/mise/shims:/opt/homebrew/bin:/usr/local/bin" ;; esac
                    cd "$SRCROOT"
                    # Set SECURE_KEYS_COMMAND (e.g. "bundle exec secure-keys") to override the command.
                    # SECURE_KEYS_ENV selects an environment from .secure-keys.yml; set it per build configuration.
                    ${SECURE_KEYS_COMMAND:-secure-keys} source --output "$SCRIPT_OUTPUT_FILE_0"
                    """,
                    name: "[secure-keys] Generate secrets",
                    inputPaths: [".secure-keys.yml"],
                    outputPaths: [".secure-keys/Generated/SecureKeys.swift", ".secure-keys/.gitignore"],
                    basedOnDependencyAnalysis: false
                ),
            ],
            settings: .settings(
                base: [
                    "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
                    "INFOPLIST_KEY_UILaunchScreen_Generation": "YES",
                ],
                configurations: [
                    .debug(name: "Debug", settings: ["SECURE_KEYS_ENV": "development"]),
                    .release(name: "Release", settings: ["SECURE_KEYS_ENV": "development"]),
                ]
            )
        ),
    ]
)
