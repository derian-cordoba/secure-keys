require_relative 'finding'

module SecureKeys
  module Domain
    module BinaryAudit
      # B4: files that must never be copied into an app. They hold values (.env), the setup a
      # reader could map back to names (.secure-keys.yml, the analytics ID map) or build settings
      # that may hold values (.xcconfig).
      class BundledFileRule
        TYPE = :bundled_config_file
        SEVERITY = :high
        CONFIGURATION_FILES = %w[.secure-keys.yml .secure-keys-policy.yml].freeze
        KEYS_DIRECTORY = '.secure-keys'.freeze
        ENV_FILE = /\A\.env(\..+)?\z/
        XCCONFIG = '.xcconfig'.freeze

        # @param file [String] a path inside the audited bundle, with / separators
        # @return [Finding, nil]
        def call(file:)
          Finding.new(type: TYPE, severity: SEVERITY, file:) if forbidden?(file)
        end

        private

        def forbidden?(file)
          parts = file.split('/')
          name = parts.last.to_s
          CONFIGURATION_FILES.include?(name) || name.match?(ENV_FILE) || File.extname(name) == XCCONFIG ||
            parts[0...-1].include?(KEYS_DIRECTORY)
        end
      end
    end
  end
end
