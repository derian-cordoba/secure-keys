require_relative 'errors'

module SecureKeys
  module Domain
    module Policy
      # Helpers the rules share to read their part of the policy document strictly
      module Schema
        module_function

        # @param data [Object] the section, nil when absent
        # @param section [String] its name, for messages
        # @param keys [Array<String>] the keys it may have
        # @return [Hash]
        # @raise [InvalidPolicy] for a section that isn't a mapping, or an unknown key
        def mapping(data, section:, keys:)
          return {} if data.nil?
          raise InvalidPolicy, "#{section}: must be a mapping" unless data.is_a?(Hash)

          unknown = data.keys.map(&:to_s) - keys
          raise InvalidPolicy, "#{section}: unknown key#{'s' if unknown.length > 1} #{unknown.join(', ')} (expected #{keys.join(', ')})" unless unknown.empty?

          data.transform_keys(&:to_s)
        end

        # @return [Array<String>, nil] nil when absent
        # @raise [InvalidPolicy] unless a list of strings
        def strings(value, key:)
          return if value.nil?
          raise InvalidPolicy, "#{key}: must be a list" unless value.is_a?(Array)

          value.map { |item| item.to_s.strip }.reject(&:empty?).freeze
        end

        # @param known [Array<String>] the ids a rule may have
        # @return [Array<String>, nil] the rule ids listed, nil when absent
        # @raise [InvalidPolicy] unless a list of known rule ids
        def rule_ids(value, key:, known:)
          ids = strings(value, key:)
          unknown = Array(ids) - known
          raise InvalidPolicy, "#{key}: unknown rule #{unknown.join(', ')} (expected #{known.join(', ')})" unless unknown.empty?

          ids
        end

        # @return [String] the value, or +default+ when absent
        # @raise [InvalidPolicy] unless one of +allowed+
        def choice(value, key:, allowed:, default:)
          return default if value.nil?

          text = value.to_s.strip.downcase
          raise InvalidPolicy, "#{key}: must be #{allowed.join(', ')}, not '#{value}'" unless allowed.include?(text)

          text.freeze
        end
      end
    end
  end
end
