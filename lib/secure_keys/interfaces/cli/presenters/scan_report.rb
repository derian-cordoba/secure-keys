require_relative '../../../support/logger'

module SecureKeys
  module CLI
    module Presenters
      # Renders a scan or lint result. Everything here is report content, so it all goes to
      # stdout (through the logger's info stream); severity lines are colored, not routed to
      # stderr. Findings carry only masked text.
      class ScanReport
        SEPARATOR = ('-' * 70).freeze
        SEVERITIES = %i[critical high medium low].freeze
        LABELS = { critical: '🔴 Critical:  ', high: '🟠 High:      ', medium: '🟡 Medium:    ', low: '🔵 Low:       ' }.freeze
        COLORS = { critical: :red, high: :yellow, medium: :yellow, low: nil }.freeze

        # @param baseline_path [String] shown next to the accepted count
        def render(result:, baseline_path:)
          line(SEPARATOR)
          line("\tFiles scanned:  #{result.files_count}")
          line("\tFindings:       #{result.findings.length}")
          line("\tAccepted:       #{result.accepted.length} (#{baseline_path})") unless result.accepted.empty?
          line(SEPARATOR)

          if result.clean?
            logger.success(message: "\t✅ No secrets found")
          else
            severity_summary(result)
            line(SEPARATOR)
            findings(result)
          end
          line(SEPARATOR)
        end

        private

        def severity_summary(result)
          SEVERITIES.each do |severity|
            count = result.by_severity(severity:).length
            line(paint("\t#{LABELS[severity]}#{count}", COLORS[severity])) if count.positive?
          end
        end

        def findings(result)
          SEVERITIES.each do |severity|
            findings = result.by_severity(severity:)
            next if findings.empty?

            line("\t#{severity.to_s.upcase} (#{findings.length}):")
            findings.each do |finding|
              line("\t\t#{finding}")
              line("\t\t└ #{finding.full_line}")
            end
            line('')
          end
        end

        def line(text)
          logger.message(message: text)
        end

        def paint(text, color)
          color ? Support::Logger.paint(text, color, $stdout) : text
        end

        def logger
          Support::Logger
        end
      end
    end
  end
end
