require 'xcodeproj'
require_relative '../../errors'

module SecureKeys
  module Infrastructure
    module Generation
      # Opens an .xcodeproj with the xcodeproj gem, turning its failures into one-line errors
      # instead of a stack trace. Every command that reads or edits a project goes through here.
      module XcodeProject
        LEGACY_FILE = 'project.pbxproj'.freeze
        # The project file of Xcode 27's new format, which the xcodeproj gem can't read
        NEW_FILE = 'project.xcproj'.freeze
        MANUAL_SETUP = 'https://github.com/derian-cordoba/secure-keys#adding-the-build-phase-by-hand'.freeze

        # The project only has the Xcode 27 format, so it can't be read or edited
        class UnsupportedFormat < SecureKeys::UsageError; end

        module_function

        # @param path [String] the .xcodeproj folder
        # @return [Xcodeproj::Project]
        # @raise [UnsupportedFormat] when the project only has a project.xcproj
        # @raise [SecureKeys::UsageError] when the xcodeproj gem can't open it
        def open(path)
          name = File.basename(path.to_s)
          if new_format?(path)
            raise UnsupportedFormat,
                  "#{name} uses the Xcode 27 project format (#{NEW_FILE}), which secure-keys can't read or edit yet. " \
                  "Add the build phase by hand: #{MANUAL_SETUP}"
          end

          ::Xcodeproj::Project.open(path)
        rescue ::Xcodeproj::Informative => e
          # The gem colors its messages and prefixes them with [!]
          raise SecureKeys::UsageError, "Can't open #{name}: #{e.message.gsub(/\e\[[\d;]*m/, '').strip.delete_prefix('[!]').strip}"
        end

        # @return [Boolean] whether +path+ has a project.xcproj and no project.pbxproj
        def new_format?(path)
          !File.exist?(File.join(path.to_s, LEGACY_FILE)) && File.exist?(File.join(path.to_s, NEW_FILE))
        end
      end
    end
  end
end
