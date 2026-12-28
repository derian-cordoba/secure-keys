require 'json'
require_relative '../command'
require_relative '../presenters/scan_report'
require_relative 'validate_binary'
require_relative '../../../domain/scanning/sink_rule'
require_relative '../../../domain/scanning/line_rule'

module SecureKeys
  module CLI
    module Commands
      # `secure-keys validate scan|lint [path]`: find exposed credentials, or secrets passed to
      # print/logging calls (`binary` is Commands::ValidateBinary). Exits 1 when it finds something the baseline doesn't accept.
      class Validate < Command
        LINT_EXTENSIONS = %w[.swift .m .mm].freeze

        def call(argv)
          subcommand = argv.shift
          case subcommand
          when 'scan' then run_check(argv, kind: :scan)
          when 'lint' then run_check(argv, kind: :lint)
          when 'binary' then ValidateBinary.new(context: @context).call(argv)
          else
            option_parser, = parser('Usage: secure-keys validate [subcommand] [--options]') { |parser, values| define(parser, values) }
            return help(option_parser) if subcommand.nil? || %w[-h --help].include?(subcommand)

            raise UsageError, "Unknown validate subcommand: '#{subcommand}'"
          end
        end

        private

        def run_check(argv, kind:)
          banner = "Usage: secure-keys validate #{kind} [path] [--options]"
          option_parser, options = parser(banner) { |parser, values| kind == :scan ? define_scan(parser, values) : define_lint(parser, values) }
          parse!(option_parser, options, argv)
          return help(option_parser) if options.given?(:help)

          options[:path] = argv.shift unless argv.empty?
          result = scan(options, kind:)
          return accept_all(result:, options:) if options.given?(:update_baseline)

          baseline = baseline_file(options)
          result = result.excluding(baseline: baseline.read)
          Presenters::ScanReport.new.render(result:, baseline_path: baseline.path)
          save_report(result:, options:) if options[:output]
          result.clean? ? 0 : 1
        end

        def scan(options, kind:)
          scanner_options = {}
          scanner_options[:extensions] = LINT_EXTENSIONS if kind == :lint
          scanner_options[:extensions] = list(options[:extensions]) if options[:extensions]
          scanner_options[:excludes] = list(options[:excludes]) if options[:excludes]
          rule = kind == :lint ? CompositeRuleFactory.lint(type_name: options.fetch(:type_name, 'SecureKeys')) : nil
          scanner = container.scanner(options: scanner_options, rule:)

          if options.flag?(:staged)
            logger.important(message: kind == :lint ? 'Linting staged git changes...' : 'Scanning staged git changes...')
            scanner.scan_git_diff(staged_only: true)
          else
            path = options.fetch(:path, '.')
            logger.important(message: kind == :lint ? "Linting: #{path}" : "Scanning directory: #{path}")
            scanner.scan_directory(path:)
          end
        rescue Errno::ENOENT => e
          raise UsageError, "Scan path not found: #{e.message}"
        end

        def list(value)
          value.split(',').map(&:strip)
        end

        # --baseline FILE must exist; the default file is used only when present
        def baseline_file(options)
          path = options[:baseline]
          file = container.baseline_file(path: path || Infrastructure::Scanning::BaselineFile::DEFAULT_PATH)
          raise Infrastructure::Scanning::BaselineFile::Error, "Baseline file not found: #{path}" if path && !file.exist?

          file
        end

        # `--update-baseline`: accept every current finding, so only new ones fail later
        def accept_all(result:, options:)
          file = container.baseline_file(path: options[:baseline] || Infrastructure::Scanning::BaselineFile::DEFAULT_PATH)
          file.write(findings: result.findings)
          logger.success(message: "Accepted #{result.findings.length} finding(s) in #{file.path}. Review and commit it.")
          0
        end

        def save_report(result:, options:)
          output = options[:output]
          sarif = options.fetch(:format, File.extname(output.to_s) == '.sarif' ? 'sarif' : 'json') == 'sarif'
          report = sarif ? container.sarif_report.render(result:) : result.to_h
          File.write(output, JSON.pretty_generate(report))
          logger.success(message: "Report saved to: #{output}")
        end

        # Lint runs the logging-sink rule and the credential patterns over the same lines
        module CompositeRuleFactory
          def self.lint(type_name:)
            Domain::Scanning::CompositeRule.new(Domain::Scanning::SinkRule.new(type_name:), Domain::Scanning::LineRule.new)
          end
        end

        def define(parser, values)
          parser.on('-h', '--help', 'Show help for the validate command') { values[:help] = true }
          parser.separator('')
          parser.separator('Subcommands:')
          parser.separator("\tscan [path]   Scan a directory or staged git changes for exposed secrets")
          parser.separator("\tlint [path]   Find secrets passed to print/logging calls in Swift and Objective-C")
          parser.separator("\tbinary <app>  Audit a built app for secret values, keys and configuration files")
          parser.separator('')
          parser.separator('Examples:')
          parser.separator("\tsecure-keys validate scan")
          parser.separator("\tsecure-keys validate scan ./src")
          parser.separator("\tsecure-keys validate scan --staged")
          parser.separator("\tsecure-keys validate scan --output report.json")
          parser.separator("\tsecure-keys validate lint Sources")
          parser.separator("\tsecure-keys validate binary MyApp.app --env production")
        end

        def define_scan(parser, values)
          parser.on('-h', '--help', 'Show help for the scan subcommand') { values[:help] = true }
          parser.on('--staged', 'Scan staged git changes instead of a directory (default: false)') do
            values[:staged] = true
          end
          parser.on(
            '-o',
            '--output FILE',
            String,
            'Save the scan report to FILE (JSON, or SARIF with --format sarif)'
          ) { |value| values[:output] = value }
          parser.on(
            '--extensions EXTENSIONS',
            String,
            'Comma-separated file extensions to scan (e.g. .rb,.swift)'
          ) { |value| values[:extensions] = value }
          parser.on(
            '--excludes EXCLUDES',
            String,
            'Comma-separated directory names to exclude from the scan'
          ) { |value| values[:excludes] = value }
          parser.on('--format FORMAT', %w[json sarif], 'Report format for --output: json or sarif (default: json, or sarif for a .sarif file)') { |value| values[:format] = value }
          parser.on('--baseline FILE', String, "Accepted findings to leave out (default: #{Infrastructure::Scanning::BaselineFile::DEFAULT_PATH} when it exists)") { |value| values[:baseline] = value }
          parser.on('--update-baseline', 'Accept every current finding into the baseline and exit 0') do
            values[:update_baseline] = true
          end
          parser.on('--verbose', 'Enable verbose output (default: false)') do
            values[:verbose] = true
          end
        end

        def define_lint(parser, values)
          parser.on('-h', '--help', 'Show help for the lint subcommand') { values[:help] = true }
          parser.on('--staged', 'Lint staged git changes instead of a directory (default: false)') do
            values[:staged] = true
          end
          parser.on('-o', '--output FILE', String, 'Save the lint report to FILE (JSON, or SARIF with --format sarif)') { |value| values[:output] = value }
          parser.on('--extensions EXTENSIONS', String, 'Comma-separated file extensions to lint (default: .swift,.m,.mm)') { |value| values[:extensions] = value }
          parser.on('--excludes EXCLUDES', String, 'Comma-separated directory names to exclude') { |value| values[:excludes] = value }
          parser.on('--type-name NAME', String, 'Name of the generated Swift namespace (default: SecureKeys)') do |value|
            values[:type_name] = value
          end
          parser.on('--format FORMAT', %w[json sarif], 'Report format for --output: json or sarif (default: json, or sarif for a .sarif file)') { |value| values[:format] = value }
          parser.on('--baseline FILE', String, "Accepted findings to leave out (default: #{Infrastructure::Scanning::BaselineFile::DEFAULT_PATH} when it exists)") { |value| values[:baseline] = value }
          parser.on('--update-baseline', 'Accept every current finding into the baseline and exit 0') do
            values[:update_baseline] = true
          end
          parser.on('--verbose', 'Enable verbose output (default: false)') do
            values[:verbose] = true
          end
        end
      end
    end
  end
end
