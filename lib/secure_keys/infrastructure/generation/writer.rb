require_relative 'writer_templates'

module SecureKeys
  module Swift
    class Writer
      include WriterTemplates

      private

      attr_reader :mapped_keys, :secure_key_bytes

      public

      def initialize(mapped_keys:, secure_key_bytes:)
        @mapped_keys = mapped_keys.map(&:to_h)
        @secure_key_bytes = secure_key_bytes
        @key_directory = Package::SOURCES
        @key_file = 'SecureKeys.swift'
      end

      def write
        names = @mapped_keys.map { |entry| entry.fetch(:name) }
        raise ArgumentError, 'Secret names must map to unique Swift cases distinct from unknown, decryptedValue and rawValue' unless names.uniq == names && names.all? { |name| name.match?(/\A(?:[a-zA-Z_]|[^\x00-\x7f])(?:[a-zA-Z0-9_]|[^\x00-\x7f])*\z/) && !%w[unknown decryptedValue rawValue].include?(name) }

        File.write(
          File.join(
            @key_directory,
            @key_file
          ),
          render_template(filename: 'SecureKeys.swift')
        )
      end
    end
  end
end
