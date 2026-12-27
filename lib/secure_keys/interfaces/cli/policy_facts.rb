# rubocop:disable Naming/MethodParameterName

require_relative '../../domain/policy/facts'
require_relative '../../infrastructure/generation/strict_flags'
require_relative '../../../version'

module SecureKeys
  module CLI
    # What each command knows for the organization policy (Domain::Policy::Facts). A build reads
    # the target's settings from the variables Xcode gives the phase; outside Xcode they're unknown.
    module PolicyFacts
      module_function

      # `secure-keys source`, as the build phase runs it
      # @param selection [SecretSelection]
      # @param options [Options]
      # @param env [Hash]
      # @param analytics [Boolean] .secure-keys.yml turns analytics on
      # @param ci [Boolean] the build runs on CI (Settings#ci?). Not SecretSelection#ci?, which for an
      #   environment means it reads environment variables: sources.ci applies to every CI build
      def build(selection:, options:, env:, analytics:, ci:)
        xcode = !env.fetch('SRCROOT', '').to_s.empty?
        redacted = options.flag?(:redacted)
        Domain::Policy::Facts.new(
          backend: selection.backend,
          ci:,
          allow_production: options.flag?(:allow_production),
          sandbox_disabled: xcode ? unsandboxed(env) : nil,
          redaction: xcode ? redaction(redacted:, strict: Infrastructure::Generation::StrictFlags.present?(env['OTHER_SWIFT_FLAGS'])) : (:none unless redacted),
          analytics:,
          version: SecureKeys::VERSION,
          target: xcode ? env['TARGET_NAME'] : nil
        )
      end

      # `source install` and `source phase`, from their options
      def install(options:, analytics:)
        strict = options.flag?(:strict)
        Domain::Policy::Facts.new(
          sandbox_disabled: options.flag?(:disable_script_sandboxing) ? ['every configuration (--disable-script-sandboxing)'] : [],
          redaction: redaction(redacted: strict || options.flag?(:redacted), strict:),
          analytics:,
          version: SecureKeys::VERSION
        )
      end

      # `doctor`: the project-wide facts, then each inspected target's build settings
      # @param targets [Array<Infrastructure::Diagnostics::TargetFacts>]
      # @return [Hash{String, nil => Domain::Policy::Facts}]
      # @param rotation_limits [Hash{String => Integer}, nil] the project's max age per secret
      # @param ci [Boolean] doctor checks a CI build (Settings#ci?: on CI, or --ci)
      def doctor(selection:, names:, analytics:, targets:, ci:, rotation_limits: nil)
        project = Domain::Policy::Facts.new(
          backend: selection.backend,
          ci:,
          names:,
          analytics:,
          version: SecureKeys::VERSION,
          rotation_limits:
        )

        { nil => project }.merge(
          targets.to_h do |target|
            [
              target.name,
              Domain::Policy::Facts.new(
                sandbox_disabled: target.unsandboxed_configurations,
                redaction: target.redaction,
                target: target.name
              )
            ]
          end
        )
      end

      def redaction(redacted:, strict:)
        return :strict if redacted && strict

        redacted ? :redacted : :none
      end

      def unsandboxed(env)
        env['ENABLE_USER_SCRIPT_SANDBOXING'].to_s.upcase == 'NO' ? [env.fetch('CONFIGURATION', 'this build')] : []
      end
    end
  end
end

# rubocop:enable Naming/MethodParameterName
