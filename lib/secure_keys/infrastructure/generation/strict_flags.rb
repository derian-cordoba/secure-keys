module SecureKeys
  module Infrastructure
    module Generation
      # The OTHER_SWIFT_FLAGS that `source install --strict` adds, in either project format.
      module StrictFlags
        # Turns the deprecation guards of redacted mode into build errors (SE-0443, Swift 6.1)
        FLAGS = '-Werror DeprecatedDeclaration'.freeze

        module_function

        # Appends FLAGS once, keeping existing flags (string or array form)
        # @return [String]
        def add(value)
          flags = Array(value).join(' ').strip
          flags = '$(inherited)' if flags.empty?

          flags.include?(FLAGS) ? flags : "#{flags} #{FLAGS}"
        end

        # Drops FLAGS, and the whole value when only the "$(inherited)" that #add put there is left
        # @return [Object, nil] the value to keep, or nil to remove the setting
        def remove(value)
          flags = Array(value).join(' ')
          return value unless flags.include?(FLAGS)

          remaining = flags.sub(FLAGS, '').split.join(' ')
          remaining.empty? || remaining == '$(inherited)' ? nil : remaining
        end

        # @return [Boolean] whether +value+ has FLAGS
        def present?(value)
          Array(value).join(' ').include?(FLAGS)
        end
      end
    end
  end
end
