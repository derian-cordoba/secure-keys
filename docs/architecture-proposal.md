# SecureKeys Architecture Refactor Proposal

## Decision

Refactor the application around explicit bounded contexts and inward-facing dependency boundaries. The current `lib/core`, `lib/environment`, `lib/validation`, and `lib/services` tree is migration input; it is not the target layout. Preserve user-visible CLI behavior and documented Ruby APIs through adapters while moving business rules into domain and application layers.

This proposal applies to the complete Ruby project: framework generation, environment management, secret validation and scanning, CLI parsing and reporting, and the public Ruby API. Fixture applications and generated Swift output remain examples/output formats, not parts of the Ruby domain model.

## Design principles

1. **Domain first.** Domain objects express concepts and invariants without depending on RubyGems integrations, the filesystem, the process environment, the terminal, or Xcode.
2. **Use cases coordinate.** Application use cases depend on ports (interfaces expressed as Ruby modules or documented duck types), and return results rather than printing or exiting.
3. **Infrastructure implements ports.** Keychain, ENV, YAML, filesystem, OpenSSL, Swift/Xcode commands, git, and console output live at the edge.
4. **Composition happens once.** The executable builds dependencies and invokes a use case. Domain and application code do not read global arguments or environment variables.
5. **Data shapes are explicit.** Commands, queries, results, and serialized reports use named immutable DTOs/value objects rather than cross-layer hashes.
6. **Patterns solve specific variation.** Use Strategy for secret sources and scan rules, Repository for environment configuration, Adapter for external tools, and Factory/Composition Root for wiring. Avoid adding patterns where one concrete implementation has no meaningful variation.

## Proposed code layout

```text
lib/
  secure_keys.rb                     # stable public Ruby API
  secure_keys/
    bootstrap.rb                     # composition root / dependency wiring
    domain/
      secrets/
        secret_name.rb
        secret_value.rb
        encrypted_secret.rb
        encryption_result.rb
        secret_source.rb              # port
        encryptor.rb                  # port
      environments/
        environment.rb                # aggregate root
        environment_name.rb
        environment_configuration.rb  # value object and invariants
        environment_repository.rb     # port
      scanning/
        finding.rb
        scan_result.rb
        severity.rb
        scan_rule.rb                  # rule contract
        validation_issue.rb
        validation_result.rb
      generation/
        framework_artifact.rb
        generation_result.rb
    application/
      commands/
        generate_framework.rb         # request DTO
        generate_framework_handler.rb
        generate_environment.rb
        initialize_environment_config.rb
      queries/
        list_environments.rb
        compare_environments.rb
        scan_directory.rb
        scan_git_changes.rb
        validate_secret.rb
      services/
        secret_encryption_service.rb
        source_scanning_service.rb
      ports/
        framework_builder.rb
        source_file_reader.rb
        diff_provider.rb
        report_writer.rb
        output_presenter.rb
    infrastructure/
      secrets/
        keychain_secret_source.rb
        environment_secret_source.rb
        secret_source_factory.rb
      encryption/
        openssl_aes_gcm_encryptor.rb
      environments/
        yaml_environment_repository.rb
      scanning/
        filesystem_file_collector.rb
        git_diff_provider.rb
        pattern_scan_rule.rb
        suspicious_assignment_rule.rb
      generation/
        swift_package_writer.rb
        xcode_framework_builder.rb
        xcode_project_integrator.rb
        process_runner.rb
        filesystem_artifact_store.rb
      reporting/
        json_report_writer.rb
        console_presenter.rb
    interfaces/
      cli/
        parser.rb
        commands/
        presenters/
      ruby_api/
        validator.rb
        scanner.rb
        generator.rb
    support/
      configuration.rb
      errors.rb
bin/
  secure-keys
```

Names can be adjusted during implementation, but the boundaries and dependency direction below are the architectural contract. Keep the layout cohesive; do not create a class for every method or a generic framework for dependency injection.

## Bounded contexts and ownership

### Secret generation

Owns resolving named secret values, encrypting them, generating the Swift representation, building the XCFramework, and optionally integrating the artifact into an Xcode project. Its domain model includes `SecretName`, `SecretValue`, `EncryptedSecret`, and `FrameworkArtifact`. The `GenerateFramework` use case coordinates the workflow and returns a `GenerationResult`.

The encryptor owns cryptographic operations and key material. Swift source generation consumes an `EncryptionResult` DTO; it does not know about Keychain, CI, or CLI arguments. Framework building and Xcode project integration are separate ports so each can be replaced or exercised independently.

### Environment configuration

Owns environment names, validation of each environment's source, key list, delimiter, and output configuration, plus list/compare/init/generate use cases. `EnvironmentConfiguration` is a value object with normalized immutable fields. `EnvironmentRepository` is a port; the YAML implementation handles parsing, safe loading, and writing only in infrastructure.

Generation receives an explicit environment configuration. It must not temporarily mutate process-wide argument handlers to change identifier, delimiter, or CI mode.

### Secret scanning and validation

Owns secret validation, scan rules, findings, and scan results. Individual checks implement a small `ScanRule`/`ValidationRule` contract; a scanning service runs the configured rules and aggregates domain results. Pattern definitions are data owned by rule implementations. Directory traversal, git diff parsing, masking for presentation, and JSON serialization have distinct boundaries.

`Finding` is the domain result with location, rule identity, severity, and redacted evidence. DTOs serialize it; raw secret text must not enter results or logs.

### CLI and public Ruby API

These are input/output adapters. The CLI parses arguments into command DTOs, calls application handlers, and formats returned results. Only the executable maps results/errors to process exit codes. The Ruby API wraps the same use cases with stable method signatures and does not duplicate business logic.

## Dependency direction

```text
CLI / Ruby API  ->  Application  ->  Domain
Infrastructure  ->  Application ports + Domain contracts
Bootstrap        ->  all layers (wires implementations)
```

Domain imports only the Ruby standard library where appropriate. Application may depend on domain. Infrastructure may depend on domain and implement application/domain ports. No domain or application class may require a CLI parser, global state, concrete infrastructure adapter, or process-exit behavior.

## DTO and error contracts

- Command DTOs are immutable keyword-initialized objects, e.g. `GenerateFramework` with secret names, source choice, output directory, and Xcode integration options.
- Result DTOs are explicit objects such as `GenerationResult`, `ScanResult`, and `EnvironmentComparison`; serializers own JSON/hash conversion at the output boundary.
- Domain value objects validate their own invariants and expose stable readers. Keep secret values out of `to_s`, inspection output, and generic serialization.
- Expected failures use typed errors (`ConfigurationNotFound`, `EnvironmentNotFound`, `SecretUnavailable`, `BuildFailed`, `InvalidConfiguration`). Application handlers return or raise these consistently; CLI maps them to messages and exit codes.
- Logging and presentation accept redacted metadata only. Adapters may attach command diagnostics, but must not print secret values.

## Replace global state with explicit configuration

Replace `Globals`, static argument handler state, and direct `ENV` reads with an immutable `RuntimeConfiguration` assembled by the CLI/bootstrap. It contains parsed CLI settings and environment-derived defaults. Pass relevant configuration to use cases and adapters. A `SecretSourceFactory` chooses Keychain or ENV once based on an explicit source policy; individual source adapters receive their identifier, delimiter, and environment mapping at construction.

This makes repeated calls in one Ruby process independent and allows environment generation to run multiple configurations without leaking state between runs.

## Migration plan

Migrate in small vertical slices while keeping the executable usable after each slice:

1. **Inventory and characterize behavior.** Capture CLI commands, options, exit codes, Ruby API entry points, output formats, and generation side effects. Add/retain focused characterization specs before moving behavior.
2. **Establish contracts and DTOs.** Introduce command/result objects and typed errors for generation, environment, scanning, and validation. Keep temporary adapters around old classes where needed.
3. **Extract generation use case.** Move orchestration from `Core::Generator` into the application handler. Inject secret-source, encryptor, Swift writer, framework builder, artifact store, and Xcode integration ports. Replace shell command strings with an argument-array process runner and explicit working directories.
4. **Extract environment context.** Introduce immutable configuration validation and a repository port. Move YAML and filesystem behavior behind the adapter. Route `env` commands to use cases without mutating shared handlers or exiting inside actions.
5. **Extract scanning and validation.** Separate domain rules from traversal and git adapters. Convert current scanner pattern checks into rule implementations and make both CLI and Ruby API call the same application services.
6. **Rebuild the CLI as an adapter.** Make parsing produce DTOs, inject presenters, and centralize exit-code mapping in `bin/secure-keys`. Preserve current command syntax and report content unless an intentional API change is approved.
7. **Remove legacy seams.** Delete `Globals`, old static handlers, and compatibility wrappers only after all consumers have moved. Update the gem entry point and packaging globs for the new layout.
8. **Validate and document.** Run specs at each slice, add adapter contract specs and end-to-end CLI coverage, verify gem contents and generated framework behavior, and document the new public architecture.

## Completion criteria

- All application behavior is reachable through explicit use cases; CLI actions do not contain business rules.
- No domain/application code reads `ENV`, `ARGV`, current working directory, YAML, files, git, Keychain, or invokes subprocesses.
- No application/domain code calls `exit`, prints to the terminal, or changes process-wide state.
- Infrastructure dependencies are injected behind named ports; tests can run use cases using in-memory fakes without macOS Keychain or Xcode.
- Secret-bearing objects never serialize or log raw values.
- Existing CLI commands, exit codes, documented API methods, and generated Swift behavior are covered and preserved or have deliberate migration notes.
- Gem packaging includes the complete new `lib/secure_keys` tree and executable requires the documented public entry point.

## Scope guard

This is a modular monolith, not a service decomposition. Keep one gem, one process, and ordinary Ruby objects. DDD here means clear domain language, invariants, and bounded contexts; SOLID means dependencies point inward and classes have focused responsibilities. Do not add a DI container gem, persistence layer, event bus, or abstraction with only one caller unless implementation evidence shows a real need.
