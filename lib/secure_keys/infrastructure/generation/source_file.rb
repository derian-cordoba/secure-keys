require 'fileutils'
require 'tempfile'
require_relative 'paths'

module SecureKeys
  module Infrastructure
    module Generation
      # Writes the generated Swift source atomically, so Xcode never compiles a
      # half-written file, and keeps the default output folder out of git.
      class SourceFile
        DEFAULT_PATH = File.join(KEYS_DIRECTORY, 'Generated', 'SecureKeys.swift').freeze

        # A generated file read back: its exact content, and per secret (in file order) the
        # Swift name, key, nonce and key shares needed to reproduce it.
        Previous = Data.define(:content, :entries)

        # name: Swift name; key: the whole key (first XOR second); nonce; shares: [first, second]
        Entry = Data.define(:name, :key, :nonce, :shares)

        BYTES = /\[[^\]]*\]/
        PROPERTY = /static var `(?<name>[^`]+)`: \w+ \{.*?_secureKeysOpen\(\s*(?<value>#{BYTES}),\s*(?<iv>#{BYTES}),\s*(?<tag>#{BYTES}),\s*_sk(?<index>\d+)a,\s*_sk\k<index>b\s*\)/m
        SHARE = /private let _sk(?<index>\d+)(?<half>[ab]): \[UInt8\] = (?<bytes>#{BYTES})/m
        KEY_BYTES = 32
        NONCE_BYTES = 12

        # @return [Previous, nil] nil when there is no file or it isn't one this version can reproduce
        def read(path:)
          return unless File.file?(path)

          content = File.read(path, encoding: 'UTF-8')
          shares = content.scan(SHARE).each_with_object({}) { |(index, half, bytes), all| all[[index, half]] = parse_bytes(bytes) }
          entries = content.scan(PROPERTY).map do |name, _value, iv, _tag, index|
            first = shares[[index, 'a']]
            second = shares[[index, 'b']]
            return nil unless first && second && first.length == KEY_BYTES && second.length == KEY_BYTES

            Entry.new(name:, key: first.zip(second).map { |a, b| a ^ b }, nonce: parse_bytes(iv), shares: [first, second])
          end
          return if entries.empty? || entries.any? { |entry| entry.nonce.length != NONCE_BYTES }

          Previous.new(content:, entries:)
        rescue SystemCallError, ArgumentError, EncodingError
          nil
        end

        def write(path:, content:)
          directory = File.dirname(File.expand_path(path))
          FileUtils.mkdir_p(directory)
          ignore_keys_directory(path:)

          Tempfile.create(['.SecureKeys', '.swift'], directory) do |file|
            file.write(content)
            file.close
            File.chmod(0o600, file.path)
            File.rename(file.path, path)
          end
          path
        end

        private

        def parse_bytes(literal)
          literal.scan(/0x(\h{2})/).map { |(hex)| hex.to_i(16) }
        end

        # When writing inside .secure-keys/, make sure git ignores it even if the
        # project's own .gitignore does not list it.
        def ignore_keys_directory(path:)
          expanded = File.expand_path(path)
          keys_directory = File.expand_path(KEYS_DIRECTORY)
          return unless expanded.start_with?("#{keys_directory}#{File::SEPARATOR}")

          ignore = File.join(keys_directory, '.gitignore')
          File.write(ignore, "*\n") unless File.exist?(ignore)
        end
      end
    end
  end
end
