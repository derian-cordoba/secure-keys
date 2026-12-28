require_relative '../../../application/diagnose'

module SecureKeys
  module CLI
    module Presenters
      # What each problem `doctor` reports is, by its stable id: a one-line description, its level
      # when nothing else says, and the page that explains it. SARIF lists these as the tool's rules.
      # A broken policy rule (policy.<rule id>) has no entry of its own: #rule describes it.
      module DiagnosticRules
        Diagnostics = Application::Diagnostics
        DOCS_URI = 'https://derian-cordoba.github.io/secure-keys/'.freeze
        DOCTOR_HELP = "#{DOCS_URI}reference.html#doctor".freeze
        POLICY_HELP = "#{DOCS_URI}policy.html#doctor".freeze
        ROTATION_HELP = "#{DOCS_URI}rotation.html".freeze

        Rule = Data.define(:description, :level, :help_uri)

        RULES = {
          Diagnostics::SecretChecks::NAME_LIST => Rule.new(description: 'The list of secret names is missing or unreadable', level: :error, help_uri: DOCTOR_HELP),
          Diagnostics::SecretChecks::INVALID_NAMES => Rule.new(description: "Secret names that aren't valid Swift identifiers", level: :error, help_uri: DOCTOR_HELP),
          Diagnostics::SecretChecks::IDENTIFIER_LISTED => Rule.new(description: 'The identifier is listed as a secret', level: :error, help_uri: DOCTOR_HELP),
          Diagnostics::SecretChecks::MISSING => Rule.new(description: "A secret the source doesn't have", level: :error, help_uri: DOCTOR_HELP),
          Diagnostics::SecretChecks::SERVER_ONLY => Rule.new(description: 'Server-only secrets would be embedded in the app', level: :error, help_uri: DOCTOR_HELP),
          Diagnostics::SecretChecks::LIVE_CREDENTIAL => Rule.new(description: 'Values that look like live production credentials', level: :error, help_uri: DOCTOR_HELP),
          Diagnostics::ConfigurationChecks::ENV_FILE_SKIPPED => Rule.new(description: 'A .env file was found but not loaded', level: :warning, help_uri: DOCTOR_HELP),
          Diagnostics::ConfigurationChecks::ANALYTICS_SALT => Rule.new(description: "Access analytics is on and there's no salt", level: :error, help_uri: DOCTOR_HELP),
          Diagnostics::ProjectChecks::UNREADABLE => Rule.new(description: "The Xcode project can't be read", level: :error, help_uri: DOCTOR_HELP),
          Diagnostics::ProjectChecks::PHASE_MISSING => Rule.new(description: 'The secure-keys build phase is missing', level: :error, help_uri: DOCTOR_HELP),
          Diagnostics::ProjectChecks::PHASE_ORDER => Rule.new(description: "The secure-keys build phase doesn't run first", level: :error, help_uri: DOCTOR_HELP),
          Diagnostics::ProjectChecks::PHASE_OUTDATED => Rule.new(description: 'The build phase was installed by secure-keys 3.4 or earlier', level: :warning, help_uri: DOCTOR_HELP),
          Diagnostics::ProjectChecks::OUTPUT_NOT_COMPILED => Rule.new(description: "The generated file isn't compiled by the target", level: :error, help_uri: DOCTOR_HELP),
          Diagnostics::ProjectChecks::OUTPUT_NOT_IGNORED => Rule.new(description: "The generated file isn't git-ignored", level: :error, help_uri: DOCTOR_HELP),
          Diagnostics::ProjectChecks::SANDBOX_INPUT_MISSING => Rule.new(description: "The build phase doesn't list the policy files as inputs", level: :error, help_uri: DOCTOR_HELP),
          Diagnostics::ProjectChecks::SANDBOXING => Rule.new(description: 'The script sandbox can block the secret source', level: :warning, help_uri: DOCTOR_HELP),
          Diagnostics::ProjectChecks::ENVIRONMENTS_UNDEFINED => Rule.new(description: 'SECURE_KEYS_ENV names environments missing from .secure-keys.yml', level: :error, help_uri: DOCTOR_HELP),
          Diagnostics::ToolchainChecks::COMMAND_NOT_ON_PHASE_PATH => Rule.new(description: "The command is on the shell's PATH but not the build phase's", level: :error, help_uri: DOCTOR_HELP),
          Diagnostics::ToolchainChecks::COMMAND_NOT_FOUND => Rule.new(description: "The build phase's command isn't installed", level: :error, help_uri: DOCTOR_HELP),
          Diagnostics::ToolchainChecks::RUBY_TOO_OLD => Rule.new(description: 'The command runs on a Ruby older than 3.3', level: :error, help_uri: DOCTOR_HELP),
          Diagnostics::ToolchainChecks::SWIFT_VERSION => Rule.new(description: 'Swift is older than 6.1', level: :warning, help_uri: DOCTOR_HELP),
          Diagnostics::RotationChecks::OVERDUE => Rule.new(description: 'A secret is older than its maximum age', level: :error, help_uri: ROTATION_HELP),
          Diagnostics::RotationChecks::DUE_SOON => Rule.new(description: 'A secret is close to its maximum age', level: :warning, help_uri: ROTATION_HELP),
          Diagnostics::RotationChecks::UNKNOWN_AGE => Rule.new(description: "The source doesn't keep the date a secret changed", level: :error, help_uri: ROTATION_HELP),
          Diagnostics::PolicyChecks::FILE_INVALID => Rule.new(description: "The organization policy can't be read", level: :error, help_uri: POLICY_HELP),
          Diagnostics::CentralPolicyChecks::STALE => Rule.new(description: 'The pulled copy of the central policy is old', level: :warning, help_uri: POLICY_HELP),
          Diagnostics::PolicyExceptionChecks::EXPIRING => Rule.new(description: 'A policy exception ends soon', level: :warning, help_uri: POLICY_HELP),
          Diagnostics::PolicyExceptionChecks::EXPIRED => Rule.new(description: 'An expired policy exception is still in the file', level: :warning, help_uri: POLICY_HELP)
        }.freeze

        module_function

        # @param id [String]
        # @return [Rule]
        def rule(id:)
          RULES.fetch(id) do
            rule_id = id.delete_prefix(Diagnostics::PolicyChecks::RULE_PREFIX)
            Rule.new(description: "Breaks the organization policy rule #{rule_id}", level: :error, help_uri: POLICY_HELP)
          end
        end
      end
    end
  end
end
