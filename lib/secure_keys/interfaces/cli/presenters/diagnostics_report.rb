require_relative '../../../support/logger'
require_relative '../../../domain/diagnostics/check'
require_relative 'fixes'

module SecureKeys
  module CLI
    module Presenters
      # Renders a Diagnostics::Report as grouped, aligned lines with a summary. Colors only on a
      # terminal (see Support::Logger.paint). Never shows a secret value: checks don't carry any.
      class DiagnosticsReport
        SYMBOLS = { pass: '✓', warn: '!', fail: '✗', skip: '-' }.freeze
        COLORS = { pass: :green, warn: :yellow, fail: :red, skip: :light_black }.freeze

        def initialize(out:)
          @out = out
        end

        # @param heading [String] first line, e.g. "secure-keys doctor (Keychain, identifier: …)"
        # @param report [Domain::Diagnostics::Report]
        def render(heading:, report:)
          @out.puts(heading)
          report.groups.each do |group, checks|
            @out.puts
            @out.puts(paint(group, :bold))
            width = checks.select(&:detail).map { |check| check.label.length }.max.to_i.clamp(0, 28)
            checks.each { |check| render_check(check, width:) }
          end
          @out.puts
          @out.puts(summary(report))
        end

        private

        def render_check(check, width:)
          line = "  #{paint(SYMBOLS[check.status], COLORS[check.status])} #{check.detail ? check.label.ljust(width) : check.label}"
          line += "  #{paint(check.detail, :light_black)}" if check.detail
          @out.puts(line)
          @out.puts("      → #{Fixes.text(check.fix)}") if check.fix && check.status != :pass
        end

        def summary(report)
          return paint('All checks passed', :green) if report.failures.empty? && report.warnings.empty?

          parts = []
          parts << pluralize(report.failures.length, 'problem') unless report.failures.empty?
          parts << pluralize(report.warnings.length, 'warning') unless report.warnings.empty?
          paint(parts.join(', '), report.ok? ? :yellow : :red)
        end

        def paint(text, style)
          Support::Logger.paint(text, style, @out)
        end

        def pluralize(count, word)
          "#{count} #{word}#{'s' unless count == 1}"
        end
      end
    end
  end
end
