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
      Facts = Data.define(:backend, :ci, :names, :allow_production, :sandbox_disabled, :redaction, :analytics, :version) do
        def initialize(backend: nil, ci: nil, names: nil, allow_production: nil, sandbox_disabled: nil, redaction: nil, analytics: nil, version: nil)
          super
        end
      end
    end
  end
end

# rubocop:enable Naming/MethodParameterName
