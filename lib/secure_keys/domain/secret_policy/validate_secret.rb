require_relative 'entropy'
require_relative 'patterns'
require_relative 'weak_secrets'
require_relative 'validation_issue'
require_relative 'validation_result'

module SecureKeys
  module Domain
    module SecretPolicy
      class ValidateSecret
        def initialize(minimum_lengths:, entropy_threshold:)
          @minimum_lengths = minimum_lengths
          @entropy_threshold = entropy_threshold
        end

        # Validate a single secret value against all configured rules
        # @param key [Symbol] The key identifier for the secret
        # @param value [String] The value to validate
        # @param options [Hash] Additional validation options
        # @option options [Boolean] :check_entropy Enable Shannon entropy checking (default: false)
        # @option options [Boolean] :allow_production Skip production key warnings (default: false)
        # @option options [Boolean] :warn_on_pattern Emit informational notices for matched patterns (default: false)
        # @return [ValidationResult] The result of the validation
        def validate(
          key:,
          value:,
          options: {}
        )
          issues = []

          # Accept non-String values (e.g. numbers parsed from YAML) without crashing the string checks
          value = value.to_s unless value.nil? || value.is_a?(String)

          check_empty(
            issues:,
            key:,
            value:
          )
          check_weak_secret(
            issues:,
            key:,
            value:
          )
          check_minimum_length(
            issues:,
            key:,
            value:
          )
          check_pattern_match(
            issues:,
            key:,
            value:,
            options:
          )
          if options[:check_entropy]
            check_entropy(
              issues:,
              key:,
              value:
            )
          end

          ValidationResult.new(
            key:,
            value:,
            issues:,
            detected_type: detect_type(value:)
          )
        end

        # Detect the secret type of a value by matching against known patterns
        # @param value [String] The value to analyze
        # @return [Hash, nil] The matching pattern config merged with :type key, or nil if no match
        def detect_type(value:)
          PATTERNS.each do |type, config|
            return config.merge(type:) if value.to_s.match?(config[:pattern])
          end

          nil
        end

        private

        # Check if the value is empty
        # @param key [Symbol] The key identifier
        # @param value [String] The value to check
        def check_empty(
          issues:,
          key:,
          value:
        )
          return unless value.to_s.empty?

          issues << ValidationIssue.new(
            severity: :error,
            type: :empty_value,
            message: "Key '#{key}' has an empty value",
            recommendation: 'Provide a non-empty secret value'
          )
        end

        # Check if the value is a known weak or placeholder secret
        # @param key [Symbol] The key identifier
        # @param value [String] The value to check
        def check_weak_secret(
          issues:,
          key:,
          value:
        )
          return unless value

          formatted_value = value.downcase

          # Report one issue per value, naming the most specific (longest) weak match
          weak = WEAK_SECRETS.select { |candidate| formatted_value.include?(candidate) }.max_by(&:length)
          return unless weak

          issues << ValidationIssue.new(
            severity: :critical,
            type: :weak_secret,
            message: "Key '#{key}' uses a weak or placeholder value matching '#{weak}'",
            recommendation: 'Replace with a strong, randomly generated secret'
          )
        end

        # Check if the value meets the minimum length requirement for its inferred key type
        # @param key [Symbol] The key identifier
        # @param value [String] The value to check
        def check_minimum_length(
          issues:,
          key:,
          value:
        )
          return unless value

          key_type = determine_key_type(key:)
          min_length = @minimum_lengths[key_type] || @minimum_lengths[:key]

          return unless value.length < min_length

          issues << ValidationIssue.new(
            severity: :warning,
            type: :too_short,
            message: "Key '#{key}' is too short (#{value.length} chars, minimum is #{min_length})",
            recommendation: "Use a longer secret (recommended: #{min_length * 2}+ characters)"
          )
        end

        # Check if the value matches a known production secret pattern
        # @param key [Symbol] The key identifier
        # @param value [String] The value to check
        # @param options [Hash] Validation options controlling severity behaviour
        def check_pattern_match(
          issues:,
          key:,
          value:,
          options:
        )
          return unless value

          detected = detect_type(value:)
          return unless detected

          if detected[:severity] == :critical && !options[:allow_production]
            issues << ValidationIssue.new(
              severity: :critical,
              type: :production_key_detected,
              message: "Key '#{key}' appears to be a live #{detected[:description]}",
              recommendation: 'Use test or development keys locally. Store production keys in your CI/CD secrets manager.'
            )
          elsif options[:warn_on_pattern]
            issues << ValidationIssue.new(
              severity: :info,
              type: :pattern_detected,
              message: "Key '#{key}' matches the pattern for: #{detected[:description]}",
              recommendation: nil
            )
          end
        end

        # Check if the value has sufficient Shannon entropy to be a strong secret
        # @param key [Symbol] The key identifier
        # @param value [String] The value to check
        def check_entropy(
          issues:,
          key:,
          value:
        )
          return unless value

          entropy = Entropy.calculate(string: value)
          return unless entropy < @entropy_threshold

          issues << ValidationIssue.new(
            severity: :warning,
            type: :low_entropy,
            message: "Key '#{key}' has low entropy (#{entropy.round(2)})",
            recommendation: 'Use a more random secret with a wider variety of characters'
          )
        end

        # Infer the semantic key type from the key name for minimum-length lookup
        # @param key [Symbol] The key identifier
        # @return [Symbol] One of :api_key, :token, :secret, :password, or :key
        def determine_key_type(key:)
          formatted_key = key.to_s.downcase

          return :api_key if formatted_key.include?('api') && formatted_key.include?('key')
          return :token if formatted_key.include?('token')
          return :secret if formatted_key.include?('secret')
          return :password if formatted_key.include?('password') || formatted_key.include?('pwd')

          :key
        end
      end
    end
  end
end
