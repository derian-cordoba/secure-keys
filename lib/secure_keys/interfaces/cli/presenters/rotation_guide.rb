module SecureKeys
  module CLI
    module Presenters
      # Where to change a secret that secure-keys reads but doesn't write: a secret manager, a CI
      # variable or a command. Each way keeps the new value out of shell history.
      module RotationGuide
        module_function

        # @param name [String] the secret
        # @param environment [Domain::Environments::EnvironmentConfig, nil]
        # @param backend [String]
        # @return [String]
        def text(name:, environment:, backend:)
          case backend
          when 'aws' then aws(name, environment.aws)
          when 'vault' then vault(name, environment.vault)
          when '1password' then onepassword(name, environment.onepassword)
          when 'command' then "secure-keys reads '#{name}' with the command in .secure-keys.yml: change it where that command reads it, then build again."
          else "secure-keys reads '#{name}' from a CI variable: change #{name} (or SECURE_KEYS_#{name.upcase}) in your CI provider's settings, then build again."
          end
        end

        def aws(name, settings)
          "secure-keys reads '#{name}' from the AWS secret #{settings.secret}, and doesn't write to it. Change '#{name}' there:\n  " \
            "- in the AWS console: Secrets Manager > #{settings.secret} > Retrieve secret value > Edit;\n  " \
            "- or put a new version of the whole JSON object from a file, so the values stay out of your shell history:\n    " \
            "aws secretsmanager put-secret-value --secret-id #{settings.secret} --secret-string file://secret.json\n" \
            'The next build reads the new version, and doctor shows its age.'
        end

        def vault(name, settings)
          return "secure-keys reads '#{name}' from the Vault secret #{settings.location}, and doesn't write to it. Change '#{name}' there with vault kv put." if settings.kv_version == 1

          "secure-keys reads '#{name}' from the Vault secret #{settings.location}, and doesn't write to it. Change '#{name}' there; " \
            "with '=-', vault reads the value from stdin, so it stays out of your shell history:\n  " \
            "vault kv patch -mount=#{settings.mount} #{settings.path} #{name}=-\n" \
            'The next build reads the new version, and doctor shows its age.'
        end

        def onepassword(name, settings)
          "secure-keys reads '#{name}' from the 1Password item '#{settings.item}' (vault #{settings.vault}), and doesn't write to it. " \
            "Change the field '#{name}' in the 1Password app. The next build reads it, and doctor shows the item's age."
        end
      end
    end
  end
end
