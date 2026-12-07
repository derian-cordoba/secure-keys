require 'xcodeproj'
require_relative '../../interfaces/cli/runtime_configuration'
require_relative 'swift'
require_relative '../../interfaces/cli/logger'

module SecureKeys
  module Swift
    module Xcodeproj
      module_function

      def xcodeproj
        ::Xcodeproj::Project.open(Globals.xcodeproj_path)
      end

      def xcodeproj_target_by_target_name(xcodeproj:, target_name:)
        xcodeproj.targets.find { |target| target.name == target_name } ||
          Core::Console::Logger.crash!(message: "The target #{target_name} was not found")
      end

      def xcframework_relative_path(xcframework_path: Globals.secure_keys_xcframework_path)
        Pathname.new(xcframework_path).expand_path.relative_path_from(Pathname.new(Globals.xcodeproj_path).expand_path.dirname)
      end

      def add_xcframework_to_build_phases(
        xcodeproj:,
        xcodeproj_target:,
        xcframework_path: Globals.secure_keys_xcframework_path
      )
        absolute = Pathname.new(xcframework_path).expand_path
        phase = xcodeproj_target.frameworks_build_phase
        return if phase.files_references.compact.any? { |ref| ref.real_path.expand_path == absolute }

        reference = xcodeproj.files.find { |ref| ref.real_path.expand_path == absolute }
        relative = absolute.relative_path_from(xcodeproj.path.dirname.expand_path)
        reference ||= xcodeproj.frameworks_group.new_file(relative.to_s, :project)
        phase.add_file_reference(reference, true)
      end

      def xcodeproj_has_secure_keys_xcframework?(
        xcodeproj:,
        xcframework_path: Globals.secure_keys_xcframework_path
      )
        return false unless xcframework_path

        absolute = Pathname.new(xcframework_path).expand_path
        xcodeproj.targets.any? do |target|
          target.frameworks_build_phase.files_references.compact.any? { |ref| ref.real_path.expand_path == absolute }
        end
      end

      def add_framework_search_path(
        xcodeproj_target:,
        configurations: %w[Debug Release],
        xcframework_path: Globals.secure_keys_xcframework_path
      )
        path = "$(SRCROOT)/#{xcframework_relative_path(xcframework_path:).dirname}"
        xcodeproj_target.build_configurations.select { |config| configurations.include?(config.name) }.each do |config|
          paths = Array(config.build_settings['FRAMEWORK_SEARCH_PATHS'] || '$(inherited)')
          config.build_settings['FRAMEWORK_SEARCH_PATHS'] = paths | [path]
        end
      end

      def remove_xcframework(
        xcodeproj:,
        xcodeproj_target:,
        xcframework_path:
      )
        filename = File.basename(xcframework_path)
        remove_xcframework_from_build_phase(xcodeproj_target:, xcframework_filename: filename)
        remove_xcframework_file_references(xcodeproj:, xcframework_filename: filename)
        remove_xcframework_from_search_paths(xcodeproj_target:, xcframework_filename: filename)
      end

      def remove_xcframework_from_build_phase(xcodeproj_target:, xcframework_filename:)
        xcodeproj_target.frameworks_build_phase.files.to_a.each do |file|
          file.remove_from_project if File.basename(file.file_ref&.path.to_s) == xcframework_filename
        end
      end

      def remove_xcframework_file_references(xcodeproj:, xcframework_filename:)
        xcodeproj.files.select { |ref| File.basename(ref.path.to_s) == xcframework_filename }.each do |ref|
          ref.remove_from_project if ref.referrers.all? { |owner| owner.isa == 'PBXGroup' }
        end
      end

      def remove_xcframework_from_groups(xcodeproj:, xcframework_filename:)
        remove_xcframework_file_references(xcodeproj:, xcframework_filename:)
      end

      def remove_xcframework_from_search_paths(xcodeproj_target:, xcframework_filename:)
        xcodeproj_target.build_configurations.each do |config|
          paths = config.build_settings['FRAMEWORK_SEARCH_PATHS']
          retained = Array(paths).reject { |path| File.basename(path.delete('"')) == xcframework_filename }
          config.build_settings['FRAMEWORK_SEARCH_PATHS'] = retained if retained != Array(paths)
        end
      end

      def select_configuration_artifacts(xcodeproj_target:, filenames:)
        xcodeproj_target.build_configurations.each do |config|
          settings = config.build_settings
          previous = Array(settings['EXCLUDED_SOURCE_FILE_NAMES'] || '$(inherited)')
          selected = filenames.fetch(config.name, nil)
          settings['EXCLUDED_SOURCE_FILE_NAMES'] = (previous - filenames.values) | (filenames.values - [selected])
        end
      end
    end
  end
end
