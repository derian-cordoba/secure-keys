require_relative '../domain/diagnostics/check'
require_relative '../domain/secrets/secret_name'

module SecureKeys
  module Application
    # found: whether the value is available; where: a description of where it was found;
    # tried: the places looked at when it was not
    SecretLocation = Data.define(:found, :where, :tried)

    # environment: the selected environment name, or nil
    # ci: true when values come from environment variables
    # identifier / delimiter / names / server_only: as in SourceRequest
    # keys_flags: the --env / --identifier flags to repeat in `secure-keys keys add` hints
    DiagnoseRequest = Data.define(
      :environment, :ci, :identifier, :delimiter, :names, :server_only, :allow_production, :keys_flags
    )

    # Turns what `secure-keys doctor` finds into checks. Performs no I/O: secrets come
    # through the source and locator ports, project and toolchain facts are passed in.
    # Values are read only to run the live-credential check, and are never kept or reported.
    class Diagnose
      Check = Domain::Diagnostics::Check

      SECRETS = 'Secrets'.freeze
      POLICY = 'Policy'.freeze
      TOOLCHAIN = 'Toolchain'.freeze
      MINIMUM_KEY_PATH_SWIFT = Gem::Version.new('6.1')

      # @param source [#fetch] secret source used by generation
      # @param locator [#locate] reports where each secret is found, without reading it
      # @param inspector [#detect_type] live-credential patterns
      # @param name_validator [#validate_names!]
      def initialize(source:, locator:, inspector:, name_validator:)
        @source = source
        @locator = locator
        @inspector = inspector
        @name_validator = name_validator
      end

      # @return [Array<Check>] the Secrets and Policy groups
      def secrets(request:)
        names = resolve_names(request:)
      rescue Domain::SecretUnavailable => e
        [Check.new(
          group: SECRETS,
          status: :fail,
          label: 'Name list',
          detail: e.message,
          hint: list_hint(request:)
        )]
      else
        names.empty? ? [missing_names(request:)] : secret_checks(names:, request:)
      end

      # @return [Array<Check>] the Secrets and Policy groups for a resolved name list
      def secret_checks(names:, request:)
        checks = []
        checks << invalid_names(names:)
        checks << identifier_listed(names:, request:)
        locations = (names - [request.identifier]).to_h { |name| [name, @locator.locate(name:)] }
        checks.concat(locations.map { |name, location| secret_check(name:, location:, request:) })
        checks << server_only_check(names:, request:)
        checks << production_check(names: locations.select { |_, location| location.found }.keys, request:)
        checks.compact
      end
      private :secret_checks

      # @param targets [Array<#name, #phase_position, ...>] TargetFacts for the targets with the phase
      # @param project [String] project file name, for the group heading
      # @param defined_environments [Array<String>, nil] environments in .secure-keys.yml, nil without the file
      # @param keychain [Boolean] whether secrets come from the Keychain
      def project(targets:, project:, defined_environments:, keychain:)
        if targets.empty?
          return [Check.new(
            group: "Project (#{project})",
            status: :fail,
            label: 'No target has the secure-keys build phase',
            hint: 'secure-keys source install --target <YourApp>'
          )]
        end

        targets.flat_map { |target| target_checks(target:, project:, defined_environments:, keychain:) }
      end

      # A project that couldn't be inspected
      def project_skipped(reason:, status: :skip, hint: nil)
        [Check.new(group: 'Project', status:, label: reason, hint:)]
      end

      # @param loaded [#path, #mode] the env file this run loaded (CLI::EnvFile::Loaded), or nil
      # @return [Array<Check>] empty when no file was loaded
      def env_file(loaded:)
        case loaded&.mode
        when :explicit
          [Check.new(group: 'Configuration', status: :pass, label: "Loaded #{loaded.path} (--env-file or SECURE_KEYS_ENV_FILE)")]
        when :implicit
          [Check.new(
            group: 'Configuration',
            status: :warn,
            label: "Loaded #{loaded.path} implicitly (deprecated, removed in 3.0)",
            detail: 'values in it are used unless the environment already sets them',
            hint: "Pass --env-file #{loaded.path} (or set SECURE_KEYS_ENV_FILE) to keep it, or --no-env-file to skip it"
          )]
        else
          []
        end
      end

      # @param resolution [#program, #phase_path, #shell_path]
      # @param swift_version [String, nil]
      def toolchain(resolution:, swift_version:)
        [command_check(resolution:), swift_check(version: swift_version)]
      end

      private

      # MARK: secrets

      def resolve_names(request:)
        raw = request.names || @source.fetch(key: request.identifier).to_s.split(request.delimiter)
        raw.map { |name| name.to_s.strip }.reject(&:empty?).uniq
      end

      def missing_names(request:)
        detail = request.ci ? "No secret names in #{request.identifier}" : "No name list in the Keychain under '#{request.identifier}'"
        Check.new(group: SECRETS, status: :fail, label: 'Name list', detail:, hint: list_hint(request:))
      end

      def list_hint(request:)
        return 'Set SECURE_KEYS_IDENTIFIER=apiKey,mapsKey or list keys: in .secure-keys.yml' if request.ci

        "secure-keys keys add <name>#{request.keys_flags}"
      end

      def invalid_names(names:)
        @name_validator.validate_names!(names.map { |name| Domain::SecretName.new(value: name).swift_name })
        nil
      rescue Domain::InvalidSecretName => e
        Check.new(group: SECRETS, status: :fail, label: 'Secret names', detail: e.message, hint: 'Rename them to valid, distinct Swift identifiers')
      end

      # Left behind by a manual edit (or secure-keys 2.1.0 before the fix): the list entry
      # would be embedded as a secret holding the name list itself
      def identifier_listed(names:, request:)
        return if request.ci || !names.include?(request.identifier)

        id = request.identifier
        Check.new(
          group: SECRETS,
          status: :fail,
          label: id,
          detail: 'is the identifier, not a secret: its entry holds the name list',
          hint: "Recreate the list: security delete-generic-password -s #{id} -a #{id}, then secure-keys keys add each secret"
        )
      end

      def secret_check(name:, location:, request:)
        return Check.new(group: SECRETS, status: :pass, label: name, detail: location.where) if location.found

        if request.ci
          Check.new(
            group: SECRETS,
            status: :fail,
            label: name,
            detail: "missing (tried #{location.tried.join(', ')})",
            hint: "Export #{location.tried[1] || location.tried.first} in the CI job"
          )
        else
          Check.new(
            group: SECRETS,
            status: :fail,
            label: name,
            detail: 'missing from the Keychain',
            hint: "secure-keys keys add #{name}#{request.keys_flags}"
          )
        end
      end

      def server_only_check(names:, request:)
        blocked = names & Array(request.server_only)
        if blocked.empty?
          return Check.new(group: POLICY, status: :pass, label: 'No server_only keys requested') unless Array(request.server_only).empty?

          return nil
        end

        Check.new(
          group: POLICY,
          status: :fail,
          label: 'Server-only keys would be embedded',
          detail: blocked.join(', '),
          hint: 'Remove them from the name list; generation refuses them'
        )
      end

      def production_check(names:, request:)
        flagged = names.filter_map do |name|
          detected = @inspector.detect_type(value: @source.fetch(key: name).to_s)
          "#{name} (#{detected[:description]})" if detected && detected[:severity] == :critical
        rescue Domain::SecretUnavailable
          nil
        end
        return Check.new(group: POLICY, status: :pass, label: 'No live production credentials') if flagged.empty?

        if request.allow_production
          Check.new(group: POLICY, status: :warn, label: 'Live production credentials will be embedded (--allow-production)', detail: flagged.join(', '))
        else
          Check.new(
            group: POLICY,
            status: :fail,
            label: 'Values look like live production credentials',
            detail: flagged.join(', '),
            hint: 'Keep them on a server, or pass --allow-production to embed them anyway'
          )
        end
      end

      # MARK: project

      def target_checks(target:, project:, defined_environments:, keychain:)
        group = "Project (#{project}, target #{target.name})"
        reinstall = "secure-keys source install --target #{target.name}"
        return [Check.new(group:, status: :fail, label: 'The secure-keys build phase is not installed', hint: reinstall)] if target.phase_position.nil?

        [
          phase_order(group:, target:, reinstall:),
          compiled(group:, target:, reinstall:),
          ignored(group:, target:),
          (sandboxing(group:, target:) if keychain),
          environments(group:, target:, defined_environments:)
        ].compact
      end

      def phase_order(group:, target:, reinstall:)
        return Check.new(group:, status: :pass, label: 'Build phase runs first') if target.phase_position.zero?

        Check.new(
          group:,
          status: :fail,
          label: "Build phase runs after '#{target.phase_before}'",
          detail: 'sources may compile before the secrets are generated',
          hint: "#{reinstall} (moves it first)"
        )
      end

      def compiled(group:, target:, reinstall:)
        return Check.new(group:, status: :pass, label: "#{target.output} is in Compile Sources") if target.output_compiled

        Check.new(group:, status: :fail, label: "#{target.output || 'The generated file'} is not in Compile Sources", hint: reinstall)
      end

      def ignored(group:, target:)
        case target.output_ignored
        when true then Check.new(group:, status: :pass, label: "#{target.output} is git-ignored")
        when false
          Check.new(
            group:,
            status: :fail,
            label: "#{target.output} is not git-ignored",
            detail: 'it would let encrypted secrets reach the repository',
            hint: "Add #{target.output} to .gitignore"
          )
        else
          Check.new(group:, status: :skip, label: 'Not a git repository; skipped the .gitignore check')
        end
      end

      def sandboxing(group:, target:)
        return if target.sandboxed_configurations.empty?

        Check.new(
          group:,
          status: :warn,
          label: "User script sandboxing is on (#{target.sandboxed_configurations.join(', ')})",
          detail: 'it can stop the phase from reading the Keychain',
          hint: "If the build fails to read secrets: secure-keys source install --target #{target.name} --disable-script-sandboxing"
        )
      end

      def environments(group:, target:, defined_environments:)
        return if target.environments.empty?

        mapping = target.environments.map { |configuration, name| "#{configuration}=#{name}" }.join(', ')
        undefined = target.environments.reject { |_, name| Array(defined_environments).include?(name) }
        return Check.new(group:, status: :pass, label: "SECURE_KEYS_ENV: #{mapping}") if undefined.empty?

        detail = undefined.map { |configuration, name| "#{configuration}=#{name}" }.join(', ')
        hint = defined_environments.nil? ? 'secure-keys env init, then define them' : 'Define them in .secure-keys.yml (secure-keys env list)'
        Check.new(group:, status: :fail, label: 'SECURE_KEYS_ENV names environments missing from .secure-keys.yml', detail:, hint:)
      end

      # MARK: toolchain

      def command_check(resolution:)
        program = resolution.program
        return Check.new(group: TOOLCHAIN, status: :pass, label: "#{program} is on the build phase's PATH", detail: resolution.phase_path) if resolution.phase_path

        if resolution.shell_path
          return Check.new(
            group: TOOLCHAIN,
            status: :fail,
            label: "#{program} is on your shell's PATH but not the build phase's",
            detail: resolution.shell_path,
            hint: "Set the SECURE_KEYS_COMMAND build setting to an absolute path, e.g. #{resolution.shell_path}"
          )
        end

        Check.new(
          group: TOOLCHAIN,
          status: :fail,
          label: "#{program} was not found",
          hint: 'Install secure-keys (brew or gem), or set SECURE_KEYS_COMMAND to its absolute path'
        )
      end

      def swift_check(version:)
        return Check.new(group: TOOLCHAIN, status: :skip, label: 'Swift not found; skipped the version check') if version.nil?
        return Check.new(group: TOOLCHAIN, status: :pass, label: "Swift #{version}: key-path helpers and --strict are available") if Gem::Version.new(version) >= MINIMUM_KEY_PATH_SWIFT

        Check.new(
          group: TOOLCHAIN,
          status: :warn,
          label: "Swift #{version}: key(for: \\.name) and --strict need Swift 6.1 (Xcode 16.3+)",
          hint: 'Use SecureKeys.name on this toolchain'
        )
      end
    end
  end
end
