require 'xcodeproj'
require_relative '../../errors'
require_relative 'projects/pbxproj_project'
require_relative 'projects/json_project'

module SecureKeys
  module Infrastructure
    module Generation
      # Opens an .xcodeproj in either project format, behind the same operations (see Projects).
      # Every command that reads or edits a project goes through here.
      module XcodeProject
        LEGACY_FILE = 'project.pbxproj'.freeze
        NEW_FILE = Projects::JSONProject::FILE_NAME

        module_function

        # @param path [String] the .xcodeproj folder
        # @param formatter [#call] formats an Xcode 27 project like Xcode (see Projects::XcodebuildFormatter)
        # @return [Projects::PbxprojProject, Projects::JSONProject]
        # @raise [SecureKeys::UsageError] when the project can't be read
        def open(path, formatter: Projects::XcodebuildFormatter)
          return Projects::JSONProject.open(path, formatter:) if json_format?(path)

          Projects::PbxprojProject.new(::Xcodeproj::Project.open(path))
        rescue ::Xcodeproj::Informative => e
          # The gem colors its messages and prefixes them with [!]
          raise SecureKeys::UsageError, "Can't open #{File.basename(path.to_s)}: #{e.message.gsub(/\e\[[\d;]*m/, '').strip.delete_prefix('[!]').strip}"
        end

        # @return [Boolean] whether +path+ has a project.xcproj and no project.pbxproj. Xcode treats a
        #   project with both as invalid; secure-keys then keeps reading project.pbxproj, as before 3.3.
        def json_format?(path)
          !File.exist?(File.join(path.to_s, LEGACY_FILE)) && File.exist?(File.join(path.to_s, NEW_FILE))
        end
      end
    end
  end
end
