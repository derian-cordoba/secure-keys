require_relative '../../domain/scanning/line_rule'
require_relative '../../infrastructure/scanning/directory_source'
require_relative '../../infrastructure/scanning/git_source'
require_relative '../../infrastructure/configuration/validation_defaults'
require_relative '../../application/scan_source'

module SecureKeys
  module Validation
    class Scanner
      def initialize(options: {}, rule: Domain::Scanning::LineRule.new)
        @options = default_options.merge(options)
        @rule = rule
        @handler = Application::ScanSource.new(rule:)
      end

      def scan_directory(path: '.', options: {})
        @handler.call(source: Infrastructure::Scanning::DirectorySource.new(options: @options.merge(options)), path:)
      end

      def scan_git_diff(staged_only: true)
        @handler.call(source: Infrastructure::Scanning::GitSource.new, staged_only:)
      end

      private

      def file_extensions
        @options.fetch(:extensions)
      end

      def exclude_patterns
        @options.fetch(:excludes)
      end

      def mask_secret(secret:)
        @rule.mask_secret(secret:)
      end

      def default_options
        {
          extensions: Infrastructure::Configuration::ScannerSettings.default_scan_extensions,
          excludes: Infrastructure::Configuration::ScannerSettings.default_scan_excludes,
          max_depth: Infrastructure::Configuration::ScannerSettings.max_scan_depth,
          follow_symlinks: false,
        }
      end
    end

    # Result types returned by the public API, under the names 2.x documented
    ScanResult = Domain::Scanning::ScanResult
    Finding = Domain::Scanning::Finding
  end
end
