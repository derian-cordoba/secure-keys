require 'open3'
require 'tmpdir'
require_relative 'json_project/document'

module SecureKeys
  module Infrastructure
    module Generation
      module Projects
        # Formats a project.xcproj the way Xcode writes it, by asking Xcode to convert a copy of the
        # project to its own format. It needs Xcode 27.2 or later; without it JSONProject still
        # writes valid JSON, which Xcode reformats the next time it saves the project.
        module XcodebuildFormatter
          FORMAT = 'Xcode Project'.freeze

          module_function

          # @param content [String] a project.xcproj document
          # @param directory [String] where to make the temporary project: next to the real one, so
          #   relative paths resolve the same way
          # @return [String, nil] the formatted document, or nil when Xcode couldn't format it
          def call(content, directory:)
            # The leading dot keeps the temporary project out of *.xcodeproj globs
            Dir.mktmpdir(['.secure-keys-format-', '.xcodeproj'], File.writable?(directory) ? directory : Dir.tmpdir) do |project|
              file = File.join(project, JSONProject::Document::FILE_NAME)
              File.write(file, content)
              _, status = Open3.capture2e('xcodebuild', '-convert-project', FORMAT, '-project', project)
              status.success? && File.file?(file) ? File.read(file) : nil
            end
          rescue SystemCallError
            nil
          end
        end
      end
    end
  end
end
