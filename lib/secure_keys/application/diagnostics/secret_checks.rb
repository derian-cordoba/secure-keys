require_relative '../../domain/diagnostics/check'
require_relative '../../domain/secrets/secret_name'
require_relative '../../domain/secrets/secret_location'

module SecureKeys
  module Application
    module Diagnostics
      # The Secrets and Policy groups: the name list, each secret's location, server-only names
      # and live production credentials. Values are read only for the credential check, and
      # never kept or reported.
      class SecretChecks
        Check = Domain::Diagnostics::Check
        Fix = Domain::Diagnostics::Fix

        SECRETS = 'Secrets'.freeze
        POLICY = 'Policy'.freeze

        # Stable ids of the problems these checks find (see Domain::Diagnostics::Check)
        NAME_LIST = 'secrets.name_list'.freeze
        INVALID_NAMES = 'secrets.invalid_names'.freeze
        IDENTIFIER_LISTED = 'secrets.identifier_listed'.freeze
        MISSING = 'secrets.missing'.freeze
        SERVER_ONLY = 'secrets.server_only'.freeze
        LIVE_CREDENTIAL = 'secrets.live_credential'.freeze

        # The fix for a secret a secret manager doesn't have; a command source gets :check_secret_command
        EXTERNAL_FIXES = { '1password' => :check_onepassword_item, 'aws' => :check_aws_secret, 'vault' => :check_vault_secret }.freeze

        # @param source [#fetch, #locate] the secret store; #locate never reads a value
        # @param inspector [#detect_type] live-credential patterns
        # @param name_validator [#validate_names!]
        def initialize(source:, inspector:, name_validator:)
          @source = source
          @inspector = inspector
          @name_validator = name_validator
        end

        # @param request [DiagnoseRequest]
        # @return [Array<Check>]
        def call(request:)
          names = names(request:)
        rescue Domain::SecretUnavailable => e
          [Check.new(group: SECRETS, status: :fail, label: 'Name list', detail: e.message, fix: add_names(request:), id: NAME_LIST, subject: request.identifier)]
        else
          names.empty? ? [missing_names(request:)] : checks(names:, request:)
        end

        # The names doctor checks, read once per request (the organization policy checks them too)
        # @return [Array<String>]
        # @raise [Domain::SecretUnavailable]
        def names(request:)
          @names ||= {}
          @names[request] ||= begin
            resolve_names(request:)
          rescue Domain::SecretUnavailable => e
            e
          end
          raise @names[request] if @names[request].is_a?(Exception)

          @names[request]
        end

        private

        def checks(names:, request:)
          # With the Keychain or variables, the identifier's entry holds the name list; a secret
          # manager has no such entry, so a secret may share the identifier's name
          listed = request.external? ? names : names - [request.identifier]
          locations = listed.to_h { |name| [name, @source.locate(name:)] }

          [
            invalid_names(names:),
            identifier_listed(names:, request:),
            *locations.map { |name, location| secret(name:, location:, request:) },
            server_only(names:, request:),
            production(names: locations.select { |_, location| location.found }.keys, request:)
          ].compact
        end

        def resolve_names(request:)
          raw = request.names || @source.fetch(key: request.identifier).to_s.split(request.delimiter)
          raw.map { |name| name.to_s.strip }.reject(&:empty?).uniq
        end

        def missing_names(request:)
          detail = request.ci ? "No secret names in #{request.identifier}" : "No name list in the Keychain under '#{request.identifier}'"
          Check.new(group: SECRETS, status: :fail, label: 'Name list', detail:, fix: add_names(request:), id: NAME_LIST, subject: request.identifier)
        end

        def add_names(request:)
          return Fix.new(kind: :list_ci_secret_names) if request.ci

          Fix.new(kind: :add_keychain_secret, details: scope(request).merge(name: nil))
        end

        def scope(request)
          { environment: request.environment, identifier: request.identifier }
        end

        def invalid_names(names:)
          @name_validator.validate_names!(names.map { |name| Domain::SecretName.new(value: name).swift_name })
          nil
        rescue Domain::InvalidSecretName => e
          Check.new(group: SECRETS, status: :fail, label: 'Secret names', detail: e.message, fix: Fix.new(kind: :rename_secrets), id: INVALID_NAMES)
        end

        # Left behind by a manual edit (or secure-keys 2.1.0 before the fix): the list entry
        # would be embedded as a secret holding the name list itself
        def identifier_listed(names:, request:)
          return if !request.keychain? || !names.include?(request.identifier)

          Check.new(
            group: SECRETS,
            status: :fail,
            label: request.identifier,
            detail: 'is the identifier, not a secret: its entry holds the name list',
            fix: Fix.new(kind: :recreate_name_list, details: scope(request)),
            id: IDENTIFIER_LISTED,
            subject: request.identifier
          )
        end

        def secret(name:, location:, request:)
          return Check.new(group: SECRETS, status: :pass, label: name, detail: location.where) if location.found

          if request.external?
            Check.new(
              group: SECRETS,
              status: :fail,
              label: name,
              detail: location.tried.join(', '),
              fix: Fix.new(
                kind: EXTERNAL_FIXES.fetch(request.backend, :check_secret_command),
                details: { environment: request.environment }
              ),
              id: MISSING,
              subject: name
            )
          elsif request.ci
            Check.new(
              group: SECRETS,
              status: :fail,
              label: name,
              detail: "missing (tried #{location.tried.join(', ')})",
              fix: Fix.new(kind: :export_variable, details: { variable: location.tried[1] || location.tried.first }),
              id: MISSING,
              subject: name
            )
          else
            Check.new(
              group: SECRETS,
              status: :fail,
              label: name,
              detail: 'missing from the Keychain',
              fix: Fix.new(kind: :add_keychain_secret, details: scope(request).merge(name:)),
              id: MISSING,
              subject: name
            )
          end
        end

        def server_only(names:, request:)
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
            fix: Fix.new(kind: :remove_server_only),
            id: SERVER_ONLY
          )
        end

        def production(names:, request:)
          flagged = names.filter_map do |name|
            detected = @inspector.detect_type(value: @source.fetch(key: name).to_s)
            "#{name} (#{detected[:description]})" if detected && detected[:severity] == :critical
          rescue Domain::SecretUnavailable
            nil
          end
          return Check.new(group: POLICY, status: :pass, label: 'No live production credentials') if flagged.empty?

          if request.allow_production
            Check.new(
              group: POLICY,
              status: :warn,
              label: 'Live production credentials will be embedded (--allow-production)',
              detail: flagged.join(', '),
              id: LIVE_CREDENTIAL
            )
          else
            Check.new(
              group: POLICY,
              status: :fail,
              label: 'Values look like live production credentials',
              detail: flagged.join(', '),
              fix: Fix.new(kind: :keep_on_server),
              id: LIVE_CREDENTIAL
            )
          end
        end
      end
    end
  end
end
