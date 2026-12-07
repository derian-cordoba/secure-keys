require 'fileutils'
require_relative 'swift'

module SecureKeys
  module Swift
    class Package
      TEMPLATES = File.expand_path('templates', __dir__)
      SOURCES = File.join(SWIFT_PACKAGE_DIRECTORY, 'Sources', SWIFT_PACKAGE_NAME)

      def generate
        FileUtils.mkdir_p(SOURCES)
        FileUtils.cp(File.join(TEMPLATES, 'Package.swift'), SWIFT_PACKAGE_DIRECTORY)
        %w[KeyAccess.swift SecretDecoder.swift].each do |source|
          FileUtils.cp(File.join(TEMPLATES, source), SOURCES)
        end
      end
    end
  end
end
