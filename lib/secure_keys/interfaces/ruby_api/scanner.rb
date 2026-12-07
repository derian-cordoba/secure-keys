require_relative '../../domain/scanning/line_rule'
require_relative '../../infrastructure/scanning/directory_source'
require_relative '../../infrastructure/scanning/git_source'
require_relative '../../infrastructure/configuration/validation_defaults'
require_relative '../../application/scan_source'

module SecureKeys
  module Validation
    class Scanner
      def initialize(options: {}, rule: LineRule.new)
        @options = default_options.merge(options)
        @rule = rule
        @handler = ScanSource.new(rule:)
      end

      def scan_directory(path: '.', options: {})
        @handler.call(source: DirectorySource.new(options: @options.merge(options)), path:)
      end

      def scan_git_diff(staged_only: true)
        @handler.call(source: GitSource.new, staged_only:)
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
          extensions: Globals.default_scan_extensions,
          excludes: Globals.default_scan_excludes,
          max_depth: Globals.max_scan_depth,
          follow_symlinks: false,
        }
      end
    end
  end
end
