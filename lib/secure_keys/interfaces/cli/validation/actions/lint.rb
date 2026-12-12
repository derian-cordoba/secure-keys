require_relative 'scan'
require_relative '../lint/handler'
require_relative '../../../../domain/scanning/sink_rule'

module SecureKeys
  module Validation
    module Actions
      # Executes `validate lint`: looks for secrets passed to print or logging calls
      # and for hard-coded secrets in Swift and Objective-C sources. Exits 1 on findings.
      class Lint < Scan
        EXTENSIONS = %w[.swift .m .mm].freeze

        private

        def handler
          Console::Argument::Lint::Handler
        end

        def scanner_options
          { extensions: EXTENSIONS }.merge(super)
        end

        def execute_scan
          rule = CompositeRule.new(
            SinkRule.new(
              type_name: handler.fetch(key: :type_name, default: 'SecureKeys')
            ),
            LineRule.new
          )
          scanner = Scanner.new(options: scanner_options, rule:)

          if handler.fetch(key: :staged, default: false)
            Core::Console::Logger.important(message: 'Linting staged git changes...')
            scanner.scan_git_diff(staged_only: true)
          else
            path = handler.fetch(key: :path, default: '.')
            Core::Console::Logger.important(message: "Linting: #{path}")
            scanner.scan_directory(path:)
          end
        end
      end
    end
  end
end
