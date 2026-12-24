require_relative '../domain/secrets/secret_name'

module SecureKeys
  module Application
    # identifier: Keychain account of every entry, and service of the name list entry
    # delimiter: separator of the name list entry
    # names: fixed names from `keys:` in .secure-keys.yml, or nil when the name list entry is the source of truth
    KeychainScope = Data.define(:identifier, :delimiter, :names)

    # Adds, lists and removes secrets in the layout that `secure-keys source` reads:
    # - the name list: service = identifier, account = identifier, value = "apiKey,githubToken"
    # - each value: service = secret name, account = identifier
    class ManageKeychainSecrets
      # name: the secret name; stored: whether its value entry exists;
      # changed_at: when its value last changed, nil when there is none (or no date)
      Entry = Data.define(:name, :stored, :changed_at) do
        def initialize(changed_at: nil, **)
          super
        end
      end

      # @param store [#read, #exist?, #write, #delete, #modified_at] Keychain port (service:, account:), e.g. Infrastructure::Secrets::SecurityFramework
      # @param scope [KeychainScope]
      # @param name_validator [#validate_names!] rejects names that are not valid Swift identifiers
      def initialize(store:, scope:, name_validator:)
        @store = store
        @scope = scope
        @name_validator = name_validator
      end

      # @return [Symbol] :added or :updated
      def add(name:, value:, update: false)
        secret = parse_name(name)
        names = current_names
        validate_new_name!(secret:, names:)
        raise Domain::SecretRejected, "The value for '#{secret.value}' is empty" if value.to_s.empty?

        exists = @store.exist?(service: secret.value, account: @scope.identifier)
        raise Domain::SecretConflict, "'#{secret.value}' already exists in the Keychain; pass --update to replace its value" if exists && !update

        @store.write(service: secret.value, account: @scope.identifier, value: value.to_s)
        write_names(names + [secret.value]) unless names.include?(secret.value)
        exists ? :updated : :added
      end

      # Replaces the value of a secret that is listed and stored, with a different one
      # @return [Time, nil] when the previous value was set
      # @raise [Domain::SecretUnavailable] when there is no value to rotate yet
      # @raise [Domain::SecretRejected] when the new value is empty or the same as the current one
      def rotate(name:, value:)
        secret = parse_name(name)
        raise Domain::SecretRejected, "The value for '#{secret.value}' is empty" if value.to_s.empty?

        current = @store.read(service: secret.value, account: @scope.identifier)
        if current.nil?
          raise Domain::SecretUnavailable,
                "There is no Keychain value for '#{secret.value}' under '#{@scope.identifier}' to rotate; add it with `secure-keys keys add #{secret.value}`"
        end
        raise Domain::SecretRejected, "The new value for '#{secret.value}' is the same as the current one; get a new value from its provider first" if current == value.to_s

        previous = @store.modified_at(service: secret.value, account: @scope.identifier)
        @store.write(service: secret.value, account: @scope.identifier, value: value.to_s)
        previous
      end

      # @return [Array<Entry>] every listed name, in list order
      def list
        current_names.map do |name|
          stored = @store.exist?(service: name, account: @scope.identifier)
          Entry.new(name:, stored:, changed_at: stored ? @store.modified_at(service: name, account: @scope.identifier) : nil)
        end
      end

      # Deletes the value entry and drops the name from the name list.
      def remove(name:)
        secret = parse_name(name)
        names = current_names
        deleted = @store.delete(service: secret.value, account: @scope.identifier)
        # With `keys:` in .secure-keys.yml the name list is not ours to edit
        listed = !fixed_names? && names.include?(secret.value)
        raise Domain::SecretUnavailable, "No Keychain secret named '#{secret.value}' under '#{@scope.identifier}'" unless deleted || listed

        write_names(names - [secret.value]) if listed
        nil
      end

      # The Keychain account (and name-list service) this use case works under
      def identifier
        @scope.identifier
      end

      # Whether the names come from `keys:` in .secure-keys.yml rather than the name list entry
      def fixed_names?
        !@scope.names.nil?
      end

      # True when generation would include +name+
      def listed?(name:)
        current_names.include?(parse_name(name).value)
      end

      private

      def parse_name(name)
        secret = Domain::SecretName.new(value: name)
        raise Domain::InvalidSecretName, 'Missing secret name' if secret.value.empty?
        raise Domain::InvalidSecretName, "Secret names cannot contain the delimiter '#{@scope.delimiter}'" if secret.value.include?(@scope.delimiter)

        # The value entry would be the name list entry itself (service = account = identifier)
        if secret.value == @scope.identifier
          raise Domain::InvalidSecretName,
                "'#{secret.value}' is the identifier: its Keychain entry holds the name list, which `keys add` maintains for you. " \
                'Add each secret by its own name, e.g. `secure-keys keys add apiKey`'
        end

        secret
      end

      def validate_new_name!(secret:, names:)
        @name_validator.validate_names!([secret.swift_name])

        clash = names.find { |other| other != secret.value && Domain::SecretName.new(value: other).swift_name == secret.swift_name }
        return unless clash

        raise Domain::InvalidSecretName, "'#{secret.value}' and '#{clash}' map to the same Swift property"
      end

      def current_names
        return Array(@scope.names) if fixed_names?

        @store.read(service: @scope.identifier, account: @scope.identifier)
              .to_s.split(@scope.delimiter).map(&:strip).reject(&:empty?)
      end

      # The name list belongs to .secure-keys.yml when it has `keys:`; never touch the entry then.
      def write_names(names)
        return if fixed_names?

        if names.empty?
          @store.delete(service: @scope.identifier, account: @scope.identifier)
        else
          @store.write(service: @scope.identifier, account: @scope.identifier, value: names.join(@scope.delimiter))
        end
      end
    end
  end
end
