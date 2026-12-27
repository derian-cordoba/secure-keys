# CentralPolicyApp

A minimal SwiftUI app built with real `xcodebuild` and Xcode's user script sandbox on, as Xcode ships it, while its policy extends Acme's central one (`org/base.yml`: no server keys, and the build phase stays in the sandbox).

The sandbox lets the build phase read only the files it declares as inputs, so this is where a missing input would show: no spec can prove it. `make sandbox-check` builds copies of the app, made inside this folder rather than in the system's temporary folder, which the sandbox allows and which would hide a denied read:

- **A pulled central policy.**
  - `source install` declares the copy (`.secure-keys/policy/base.yml`) and its `lock.json` as inputs.
  - Sandboxed Debug and Release builds read the copy without a request to the host (`../CentralPolicy/scripts/policy-server`).
  - `doctor` passes.
- **A phase installed before the policy extended one.**
  - The build fails with the sandbox message that names the missing input.
  - `doctor` lists the missing inputs.
  - `source install` again fixes it.
- **A central policy by path.**
  - One inside the project builds sandboxed.
  - So does one beside it (`../org/base.yml`), which the phase declares as `$(SRCROOT)/../org/base.yml`.
- **An exception.**
  - `generation.script_sandboxing` waived for Debug lets Debug build without the sandbox, with a `warning: policy exception …` line in Xcode's build log.
  - Release is still refused.

## Run it

You need full Xcode 16.3 or later and Ruby. The secrets are random, read from the environment as on CI, and no build log may contain them or the token.

```bash
make sandbox-check SECURE_KEYS="$PWD/../../bin/secure-keys"
```

The build phase runs the same command, through `SECURE_KEYS_COMMAND`. `CentralPolicyApp.xcodeproj` is in the `project.pbxproj` format, so it opens in every Xcode that secure-keys supports. Without Xcode, see [`CentralPolicy`](../CentralPolicy) and [`PolicyExceptions`](../PolicyExceptions), which run on Linux.
