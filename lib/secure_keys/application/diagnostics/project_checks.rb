require_relative '../../domain/diagnostics/check'

module SecureKeys
  module Application
    module Diagnostics
      # One group per target: the build phase runs first, the generated file is compiled and
      # git-ignored, script sandboxing, and SECURE_KEYS_ENV values defined in .secure-keys.yml.
      class ProjectChecks
        Check = Domain::Diagnostics::Check
        Fix = Domain::Diagnostics::Fix

        # Where the build phase reads the organization policy, relative to the project folder
        POLICY_FILE = '.secure-keys-policy.yml'.freeze

        # @param targets [Array<#name, #phase_position, ...>] TargetFacts for the targets with the phase
        # @param project [String] project file name, for the group heading
        # @param defined_environments [Array<String>, nil] environments in .secure-keys.yml, nil without the file
        # @param keychain [Boolean] whether the phase reads the Keychain or runs a secret manager's CLI,
        #   which user script sandboxing can block
        # @param policy [Domain::Policy::OrganizationPolicy, nil] the organization policy, if any
        # @param base_policy_inputs [Array<String>] the files of the central policy it extends, which
        #   the phase must list too
        # @return [Array<Check>]
        def call(targets:, project:, defined_environments:, keychain:, policy: nil, base_policy_inputs: [])
          if targets.empty?
            return [Check.new(
              group: "Project (#{project})",
              status: :fail,
              label: 'No target has the secure-keys build phase',
              fix: Fix.new(kind: :install_build_phase, details: { target: nil })
            )]
          end

          targets.flat_map { |target| target_checks(target:, project:, defined_environments:, keychain:, policy:, base_policy_inputs:) }
        end

        # A project that couldn't be inspected
        def skipped(reason:, status: :skip, fix: nil)
          [Check.new(group: 'Project', status:, label: reason, fix:)]
        end

        private

        def target_checks(target:, project:, defined_environments:, keychain:, policy:, base_policy_inputs:)
          group = "Project (#{project}, target #{target.name})"
          reinstall = Fix.new(kind: :install_build_phase, details: { target: target.name })
          return [Check.new(group:, status: :fail, label: 'The secure-keys build phase is not installed', fix: reinstall)] if target.phase_position.nil?

          [
            phase_order(group:, target:),
            (outdated_path(group:, reinstall:) if target.legacy_path),
            compiled(group:, target:, reinstall:),
            ignored(group:, target:),
            (policy_input(group:, target:, reinstall:, files: [POLICY_FILE, *base_policy_inputs]) if policy),
            (sandboxing(group:, target:, required: policy&.sandbox_required?) if keychain),
            environments(group:, target:, defined_environments:)
          ].compact
        end

        def phase_order(group:, target:)
          return Check.new(group:, status: :pass, label: 'Build phase runs first') if target.phase_position.zero?

          Check.new(
            group:,
            status: :fail,
            label: "Build phase runs after '#{target.phase_before}'",
            detail: 'sources may compile before the secrets are generated',
            fix: Fix.new(kind: :install_build_phase, details: { target: target.name, moves_first: true })
          )
        end

        # Up to 3.4, `install` always put the Ruby managers' folders last on the phase's PATH. A
        # build started from Xcode then runs macOS's /usr/bin/bundle, on Ruby 2.6, for
        # `bundle exec secure-keys`. Builds from fastlane or CI pass their own PATH and aren't affected.
        def outdated_path(group:, reinstall:)
          Check.new(
            group:,
            status: :warn,
            label: 'The build phase puts Ruby version managers after /usr/bin',
            detail: 'builds from Xcode may run macOS\'s Ruby 2.6; install the phase again to update it',
            fix: reinstall
          )
        end

        def compiled(group:, target:, reinstall:)
          return Check.new(group:, status: :pass, label: "#{target.output} is in Compile Sources") if target.output_compiled

          Check.new(group:, status: :fail, label: "#{target.output || 'The generated file'} is not in Compile Sources", fix: reinstall)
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
              fix: Fix.new(kind: :gitignore, details: { path: target.output })
            )
          else
            Check.new(group:, status: :skip, label: 'Not a git repository; skipped the .gitignore check')
          end
        end

        # The sandbox denies the phase a file it doesn't list, so a build would fail to read the policy
        def policy_input(group:, target:, reinstall:, files:)
          missing = files - target.inputs
          return if missing.empty? || target.sandboxed_configurations.empty?

          Check.new(
            group:,
            status: :fail,
            label: "The build phase doesn't list #{missing.join(' and ')} as #{missing.one? ? 'an input' : 'inputs'}",
            detail: "Xcode's user script sandbox will stop the build from reading the organization policy",
            fix: reinstall
          )
        end

        def sandboxing(group:, target:, required:)
          return if target.sandboxed_configurations.empty?

          if required
            return Check.new(
              group:,
              status: :pass,
              label: "User script sandboxing is on (#{target.sandboxed_configurations.join(', ')})",
              detail: 'the organization policy requires it'
            )
          end

          Check.new(
            group:,
            status: :warn,
            label: "User script sandboxing is on (#{target.sandboxed_configurations.join(', ')})",
            detail: "it can stop the phase from reading the Keychain or running your secret manager's CLI",
            fix: Fix.new(kind: :disable_sandboxing, details: { target: target.name })
          )
        end

        def environments(group:, target:, defined_environments:)
          return if target.environments.empty?

          mapping = target.environments.map { |configuration, name| "#{configuration}=#{name}" }.join(', ')
          undefined = target.environments.reject { |_, name| Array(defined_environments).include?(name) }
          return Check.new(group:, status: :pass, label: "SECURE_KEYS_ENV: #{mapping}") if undefined.empty?

          Check.new(
            group:,
            status: :fail,
            label: 'SECURE_KEYS_ENV names environments missing from .secure-keys.yml',
            detail: undefined.map { |configuration, name| "#{configuration}=#{name}" }.join(', '),
            fix: Fix.new(kind: :define_environments, details: { config_exists: !defined_environments.nil? })
          )
        end
      end
    end
  end
end
