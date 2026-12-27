require_relative '../settings'

module SecureKeys
  module CLI
    module Presenters
      # Turns a Domain::Diagnostics::Fix into what to run or change, in CLI terms. The
      # application layer only says *what* is wrong; the commands to type live here.
      module Fixes
        module_function

        # @param fix [Domain::Diagnostics::Fix, nil]
        # @return [String, nil]
        def text(fix)
          return if fix.nil?

          details = fix.details
          case fix.kind
          when :list_ci_secret_names then 'Set SECURE_KEYS_IDENTIFIER=apiKey,mapsKey or list keys: in .secure-keys.yml'
          when :add_keychain_secret then "secure-keys keys add #{details[:name] || '<name>'}#{keys_flags(details)}"
          when :rename_secrets then 'Rename them to valid, distinct Swift identifiers'
          when :recreate_name_list
            id = details[:identifier]
            "Recreate the list: security delete-generic-password -s #{id} -a #{id}, then secure-keys keys add each secret"
          when :export_variable then "Export #{details[:variable]} in the CI job"
          when :check_onepassword_item
            "Check the environment's 1password: item in a terminal with `op item get \"<item>\" --vault <vault>` " \
            '(signed in, with Touch ID integration on or OP_SERVICE_ACCOUNT_TOKEN in CI? is each field labeled exactly like its name in keys:?)'
          when :check_aws_secret
            "Check the environment's aws: secret in a terminal with `aws secretsmanager get-secret-value --secret-id <secret>` " \
            '(signed in, e.g. aws sso login? in CI, a role: whose trust policy accepts the job\'s OIDC token, or AWS_ACCESS_KEY_ID? ' \
            'is the secret a JSON object with each name in keys:?)'
          when :check_vault_secret
            "Check the environment's vault: secret in a terminal with `vault kv get -mount=<mount> <path>` " \
            '(VAULT_ADDR set and vault login done? in CI, a JWT role: whose bound claims and audience match the job\'s OIDC token, or VAULT_TOKEN? ' \
            'does the token\'s policy allow read on the path? is each name in keys: a key of the secret?)'
          when :policy_file then 'Fix .secure-keys-policy.yml (or the file --policy names); ask whoever owns it'
          when :policy_source then "Read secrets from #{Array(details[:allowed]).join(' or ')} (source: in .secure-keys.yml), as the organization policy requires"
          when :policy_forbidden_names
            names = Array(details[:names])
            "Remove #{names.join(', ')} from the app, and keep #{names.length == 1 ? 'it' : 'them'} on a server"
          when :policy_allow_production then 'Remove --allow-production, and keep live credentials on a server'
          when :policy_sandboxing
            "Turn the sandbox back on: secure-keys source install --target #{details[:target] || '<target>'} (without --disable-script-sandboxing), " \
            'or set ENABLE_USER_SCRIPT_SANDBOXING to YES'
          when :policy_redaction
            "secure-keys source install --target #{details[:target] || '<target>'} #{details[:level] == 'strict' ? '--strict' : '--redacted'}"
          when :policy_analytics_off then 'Turn analytics off: enabled: false under analytics: in .secure-keys.yml'
          when :policy_analytics_on then 'secure-keys analytics init, then enabled: true under analytics: in .secure-keys.yml'
          when :rotate_secret
            "Get a new value from its provider, then secure-keys keys rotate #{details[:name]}#{" --env #{details[:environment]}" if details[:environment]} " \
            '(it shows where to change it for a secret manager); revoke the old value once builds with the new one ship'
          when :rotate_secrets then "Rotate #{Array(details[:names]).join(', ')} (secure-keys doctor shows how), then build again"
          when :policy_rotation_max_age
            "Lower max_age under rotation: in .secure-keys.yml to #{details[:max_age]} or less for #{Array(details[:names]).join(', ')}"
          when :policy_rotation_unknown
            "Read #{Array(details[:names]).join(', ')} from a source that records when a value changes (keychain, aws, vault KV v2 or 1password), " \
            'as the organization policy requires'
          when :policy_pull then 'secure-keys policy pull (CI should run it before every build)'
          when :policy_exception
            "Allowed until #{details[:expires]} by exception #{details[:ticket]} in the organization policy; fix it before then, or the rule applies again"
          when :policy_exception_expiring
            "Fix what #{details[:rule]} reports before the exception ends, or ask #{details[:owner]} to renew #{details[:ticket]} with whoever owns the policy"
          when :policy_exception_expired
            "Remove exception #{details[:ticket]} from the organization policy once #{details[:rule]} passes, or renew it with whoever owns the policy"
          when :policy_upgrade then "Upgrade secure-keys to #{details[:version]} or later (brew upgrade secure-keys, or bundle update secure-keys)"
          when :check_secret_command
            "Run the environment's command: from .secure-keys.yml in a terminal with the secret's name to see why " \
            '(signed in? the right vault or project? an absolute path, since Xcode build phases have a minimal PATH)'
          when :remove_server_only then 'Remove them from the name list; generation refuses them'
          when :keep_on_server then 'Keep them on a server, or pass --allow-production to embed them anyway'
          when :install_build_phase then install(details)
          when :gitignore then "Add #{details[:path]} to .gitignore"
          when :disable_sandboxing
            "If the build fails to read secrets: secure-keys source install --target #{details[:target]} --disable-script-sandboxing"
          when :define_environments
            details[:config_exists] ? 'Define them in .secure-keys.yml (secure-keys env list)' : 'secure-keys env init, then define them'
          when :set_phase_command then phase_command(details)
          when :install_secure_keys then 'Install secure-keys (brew or gem), or set SECURE_KEYS_COMMAND to its absolute path'
          when :use_static_accessor then 'Use SecureKeys.name on this toolchain'
          when :load_env_file then "Pass --env-file #{details[:path]} (or set SECURE_KEYS_ENV_FILE) if its values are meant for secure-keys"
          when :create_analytics_salt then 'secure-keys analytics init'
          when :export_analytics_salt
            'Set SECURE_KEYS_ANALYTICS_SALT in the CI job, e.g. `secure-keys analytics salt | gh secret set SECURE_KEYS_ANALYTICS_SALT` on a machine that has it'
          when :open_project_folder then 'Run from the folder with your .xcodeproj, or pass --xcodeproj PATH'
          else raise ArgumentError, "No text for fix #{fix.kind.inspect}"
          end
        end

        def phase_command(details)
          return "Set the SECURE_KEYS_COMMAND build setting to an absolute path, e.g. #{details[:example]}" if details[:example]

          'Set the SECURE_KEYS_COMMAND build setting to an absolute path to a secure-keys that runs on Ruby 3.3+, ' \
            'or install it with Homebrew: brew install derian-cordoba/secure-keys/secure-keys'
        end

        def install(details)
          command = "secure-keys source install --target #{details[:target] || '<YourApp>'}"
          details[:moves_first] ? "#{command} (moves it first)" : command
        end

        # The flags that make `secure-keys keys add` write where doctor looked
        def keys_flags(details)
          return " --env #{details[:environment]}" if details[:environment]
          return '' if details[:identifier].nil? || details[:identifier] == Settings::DEFAULT_IDENTIFIER

          " --identifier #{details[:identifier]}"
        end
      end
    end
  end
end
