require 'fileutils'
require_relative 'package'
require_relative 'writer'

module SecureKeys
  module Swift
    class Workspace
      def prepare
        clean
      end

      def write(secrets:, key_bytes:)
        Package.new.generate
        Writer.new(mapped_keys: secrets, secure_key_bytes: key_bytes).write
      end

      def clean
        FileUtils.rm_rf(SWIFT_PACKAGE_DIRECTORY)
        FileUtils.rm_rf(File.join(KEYS_DIRECTORY, BUILD_DIRECTORY))
      end
    end
  end
end
