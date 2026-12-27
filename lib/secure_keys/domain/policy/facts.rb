# rubocop:disable Naming/MethodParameterName

module SecureKeys
  module Domain
    module Policy
      # What a command knows when it checks the policy. A fact left nil is unknown to that command,
      # and the rules about it are skipped: `source install` reads no secrets, and a build started
      # by hand can't see the target's build settings.
      #
      # backend: where values come from ("keychain", "aws"…); ci: running on CI
      # names: the secret names to embed
      # allow_production: --allow-production was passed
      # sandbox_disabled: configurations with ENABLE_USER_SCRIPT_SANDBOXING = NO (empty when none)
      # redaction: :none, :redacted or :strict
      # analytics: .secure-keys.yml turns analytics on
      # version: the running secure-keys version
      # rotation_limits: the max age the project sets for each secret, in days (before the cap)
      # rotation: Rotation::Status of each secret, given only where the policy enforces ages (a build
      #   with rotation.enforce: build); doctor reports ages in its own Rotation group
      # target: the Xcode target these facts are about, for exceptions scoped to targets
      Facts = Data.define(:backend, :ci, :names, :allow_production, :sandbox_disabled, :redaction, :analytics, :version, :rotation_limits, :rotation, :target) do
        def initialize(
          backend: nil,
          ci: nil,
          names: nil,
          allow_production: nil,
          sandbox_disabled: nil,
          redaction: nil,
          analytics: nil,
          version: nil,
          rotation_limits: nil,
          rotation: nil,
          target: nil
        )
          super
        end

        # The same facts without the items exceptions waive, so a rule run on them reports only the
        # rest, with a message that names only the rest
        # @param names [Array<String>]
        # @param configurations [Array<String>]
        # @return [Facts]
        def without(names: [], configurations: [])
          with(
            names: self.names && (self.names - names),
            rotation_limits: rotation_limits&.except(*names),
            rotation: rotation&.reject { |status| names.include?(status.name) },
            sandbox_disabled: sandbox_disabled && (sandbox_disabled - configurations)
          )
        end
      end
    end
  end
end

# rubocop:enable Naming/MethodParameterName
