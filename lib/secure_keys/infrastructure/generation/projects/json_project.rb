require_relative '../../../errors'
require_relative 'json_project/document'
require_relative 'json_project/file_tree'
require_relative 'json_project/build_phases'
require_relative 'json_project/build_settings'
require_relative 'xcodebuild_formatter'

module SecureKeys
  module Infrastructure
    module Generation
      module Projects
        # A project saved in Xcode 27's project format, a JSON `project.xcproj`, which the xcodeproj
        # gem can't read. Apple publishes no schema, so this edits the document instead of modeling
        # it: it understands only the keys secure-keys touches, and keeps every other key as it was.
        # Each part of the document has its own class: FileTree, BuildPhases and BuildSettings.
        class JSONProject
          FILE_NAME = Document::FILE_NAME

          # @param path [String] the .xcodeproj folder
          # @param formatter [#call] formats the document the way Xcode writes it (see XcodebuildFormatter)
          # @raise [SecureKeys::UsageError] when project.xcproj can't be read
          def self.open(path, formatter: XcodebuildFormatter)
            new(document: Document.read(path), formatter:)
          end

          def initialize(document:, formatter:)
            @document = document
            @formatter = formatter
            @files = FileTree.new(document.root)
            @settings = BuildSettings.new(document.root)
          end

          # @return [Array<String>]
          def target_names
            targets.map { |target| target['name'] }
          end

          def target?(name)
            !target(name).nil?
          end

          # @return [Array<String>] every configuration: Xcode 27 projects declare them once, for all targets
          def configurations(_name = nil)
            @settings.configurations
          end

          # MARK: Build phases

          def script_phase(name, phase_name) = phases(name).script(phase_name)

          def phase_index(name, phase_name) = phases(name).index(phase_name)

          def phase_names(name) = phases(name).names

          def put_script_phase_first(name, script_phase) = phases(name).put_first(script_phase)

          def remove_script_phase(name, phase_name) = phases(name).remove(phase_name)

          # MARK: Compile Sources

          def compiled?(name, path) = @files.compiled?(name, path)

          def add_compiled_file(name, path) = @files.add_compiled(name, path)

          def remove_compiled_file(name, path) = @files.remove_compiled(name, path)

          # Frameworks can't be unlinked from this format yet; a project that still uses the legacy
          # XCFramework is rare, since 3.0 removed it before Xcode 27 existed
          # @raise [SecureKeys::UsageError] when the target uses a matching file
          def unlink_frameworks(name, pattern)
            names = @files.names_matching(name, pattern)
            return [] if names.empty?

            raise SecureKeys::UsageError, "Target '#{name}' still uses #{names.join(', ')}. Remove it from the target in Xcode, then run install again"
          end

          # MARK: Build settings

          def target_setting(name, key) = @settings.target_value(target(name), key)

          def resolved_setting(name, key) = @settings.resolved(target(name), key)

          def update_target_setting(name, key, &) = @settings.update(target(name), key, &)

          # Writes the document when it changed, formatted by Xcode when it's available
          # @return [Symbol] :unchanged, :formatted or :unformatted
          def save
            @document.save(@formatter)
          end

          private

          def targets
            Array(@document.root['targets'])
          end

          def target(name)
            targets.find { |candidate| candidate['name'] == name }
          end

          def phases(name)
            BuildPhases.new(target(name), project_name: @document.name)
          end
        end
      end
    end
  end
end
