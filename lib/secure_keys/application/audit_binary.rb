require_relative '../domain/binary_audit/needles'
require_relative '../domain/binary_audit/bundled_file_rule'
require_relative '../domain/binary_audit/audit_result'

module SecureKeys
  module Application
    # `secure-keys validate binary`: looks through a built app for what secure-keys keeps out of
    # it. B1, each secret's value (UTF-8, UTF-16LE, Base64); B2, each whole AES key of the generated
    # file that built it; B3, the analytics salt; B4, configuration files copied into the bundle.
    # Values are read from the same source as the build, kept in memory and never reported: a
    # finding names the secret and the encoding.
    class AuditBinary
      SEVERITY = :critical

      # A secret the audit couldn't search for, and why
      MISSING_VALUE = 'no value in the source'.freeze

      # @param search [#call] finds needles in a file: call(path:, needles:) => [#needle, #offset, #count]
      # @param needles [Domain::BinaryAudit::Needles]
      # @param bundled_files [Domain::BinaryAudit::BundledFileRule]
      def initialize(search:, needles: Domain::BinaryAudit::Needles.new, bundled_files: Domain::BinaryAudit::BundledFileRule.new)
        @search = search
        @needles = needles
        @bundled_files = bundled_files
      end

      # @param files [Enumerable] each with #path (inside the bundle) and #absolute (to read it)
      # @param source [Domain::SecretSource, nil] where the build read its values; nil skips B1
      # @param names [Array<String>] the secret names, to read from +source+
      # @param keys [Hash{String => Array<Integer>}, nil] the generated file's keys; nil skips B2
      # @param salt [String, nil] the analytics salt, when analytics is on
      # @param skipped [Array<String>] the checks the caller couldn't run, and why
      # @return [Domain::BinaryAudit::Result]
      def call(files:, source:, names:, keys:, salt: nil, skipped: [])
        values, missing = read_values(source:, names:)
        set = @needles.build(values:, keys: keys || {}, salt:)
        findings = []
        count = 0

        files.each do |file|
          count += 1
          bundled = @bundled_files.call(file: file.path)
          findings << bundled if bundled
          findings.concat(found_in(file:, needles: set.needles))
        end

        notes = skipped + missing.map { |name| "#{name}: #{MISSING_VALUE}" }
        Domain::BinaryAudit::Result.new(
          findings:,
          files_count: count,
          skipped: notes,
          too_short: set.too_short
        )
      end

      private

      # @return [Array(Hash, Array<String>)] the values found, and the names without one
      def read_values(source:, names:)
        return [{}, []] if source.nil?

        values = names.to_h { |name| [name, source.fetch(key: name)] }
        missing = values.select { |_, value| value.nil? || value.to_s.empty? }.keys
        [values.except(*missing), missing]
      end

      def found_in(file:, needles:)
        return [] if needles.empty?

        @search.call(path: file.absolute, needles:).map do |hit|
          needle = hit.needle
          Domain::BinaryAudit::Finding.new(
            type: needle.kind,
            severity: SEVERITY,
            file: file.path,
            offset: hit.offset,
            count: hit.count,
            name: needle.name,
            encoding: needle.encoding
          )
        end
      end
    end
  end
end
