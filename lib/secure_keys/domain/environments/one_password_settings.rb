require_relative 'errors'

module SecureKeys
  module Domain
    module Environments
      # Where a `1password` source reads: one item, with one field per secret, labeled like the
      # secret's name. +section+ narrows the fields to one section of the item; +account+ picks an
      # account when the CLI is signed in to several; +cli+ is the `op` program (a name looked up on
      # PATH and in the Homebrew folders, or a path).
      OnePasswordSettings = Data.define(:vault, :item, :section, :account, :cli) do
        # @param environment [String] the environment's name, for messages
        # @param data [Hash, nil] the `1password:` mapping of .secure-keys.yml
        # @return [OnePasswordSettings]
        # @raise [ConfigurationError] without vault: and item:
        def self.from_hash(environment:, data:)
          data = {} if data.nil?
          raise ConfigurationError, "Environment '#{environment}': 1password: must be a mapping with vault: and item:" unless data.is_a?(Hash)

          settings = new(vault: data['vault'], item: data['item'], section: data['section'], account: data['account'], cli: data['cli'])
          missing = %i[vault item].select { |field| settings.public_send(field).nil? }
          return settings if missing.empty?

          raise ConfigurationError,
                "Environment '#{environment}' reads secrets from 1Password, so 1password: needs #{missing.map { |field| "#{field}:" }.join(' and ')} " \
                '(e.g. vault: Mobile, item: iOS Production)'
        end

        def initialize(vault:, item:, section: nil, account: nil, cli: nil)
          blank = ->(value) { value.to_s.strip.empty? ? nil : value.to_s.strip.freeze }
          super(vault: blank.call(vault), item: blank.call(item), section: blank.call(section), account: blank.call(account), cli: blank.call(cli) || 'op')
        end

        # "Mobile/iOS Production", or "Mobile/iOS Production/Keys" with a section
        # @return [String]
        def path
          [vault, item, section].compact.join('/')
        end
      end
    end
  end
end
