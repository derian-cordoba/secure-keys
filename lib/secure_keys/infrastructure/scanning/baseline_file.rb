require_relative '../../errors'
require 'json'
require_relative '../../domain/scanning/baseline'

module SecureKeys
  module Infrastructure
    module Scanning
      # Reads and writes the baseline as JSON. Entries keep the file, line and type next to
      # each fingerprint so the file can be reviewed; only the fingerprint is used to match.
      class BaselineFile
        DEFAULT_PATH = '.secure-keys-baseline.json'.freeze

        class Error < SecureKeys::Error; end

        def initialize(path: DEFAULT_PATH)
          @path = path
        end

        attr_reader :path

        def exist?
          File.file?(@path)
        end

        # @return [Baseline] an empty baseline when the file doesn't exist
        # @raise [Error] when the file isn't a baseline
        def read
          return Domain::Scanning::Baseline.new unless exist?

          data = JSON.parse(File.read(@path))
          entries = data.fetch('findings')
          raise Error, "#{@path} is not a secure-keys baseline" unless entries.is_a?(Array)

          Domain::Scanning::Baseline.new(fingerprints: entries.map { |entry| entry.fetch('fingerprint') })
        rescue JSON::ParserError, KeyError, TypeError, NoMethodError
          raise Error, "#{@path} is not a secure-keys baseline"
        end

        # @param findings [Array<Finding>] every finding to accept
        def write(findings:)
          entries = findings.map do |finding|
            { fingerprint: Domain::Scanning::Baseline.fingerprint(finding), file: finding.file.to_s.delete_prefix('./'), line: finding.line, type: finding.type }
          end
          entries = entries.uniq { |entry| entry[:fingerprint] }.sort_by { |entry| [entry[:file], entry[:line]] }
          File.write(@path, "#{JSON.pretty_generate(version: Domain::Scanning::Baseline::VERSION, findings: entries)}\n")
        end
      end
    end
  end
end
