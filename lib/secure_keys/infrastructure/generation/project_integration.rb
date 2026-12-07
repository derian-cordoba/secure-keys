require_relative 'xcodeproj'

module SecureKeys
  module Swift
    class ProjectIntegration
      FRAMEWORK_FILENAME = /\ASecureKeys(?:-.+)?\.xcframework\z/

      def configure_xcframework_to_xcodeproj
        target_name = Core::Console::Argument::Handler.fetch(key: %i[xcframework target])
        replace = Globals.replace_xcframework?
        return if target_name.to_s.empty? || !(replace || Globals.add_xcframework?)

        project = Xcodeproj.xcodeproj
        target = Xcodeproj.xcodeproj_target_by_target_name(xcodeproj: project, target_name:)
        filenames = configuration_filenames
        paths = framework_paths(filenames:)

        remove_previous_links(target:, paths:) if replace
        link_frameworks(target:, paths:)
        unless filenames.empty?
          Xcodeproj.select_configuration_artifacts(
            xcodeproj_target: target,
            filenames:
          )
        end
        project.save
      end

      private

      def configuration_filenames
        Globals.xcframework_configurations.to_h do |configuration|
          [configuration, Swift.xcframework_directory_for(configuration:)]
        end
      end

      def framework_paths(filenames:)
        names = filenames.empty? ? [XCFRAMEWORK_DIRECTORY] : filenames.values
        names.map do |filename|
          path = File.expand_path(filename, KEYS_DIRECTORY)
          raise ArgumentError, "Missing framework at #{path}" unless File.directory?(path)

          path
        end
      end

      def remove_previous_links(target:, paths:)
        linked_names = target.frameworks_build_phase.files_references.compact.map { |ref| File.basename(ref.path.to_s) }
        requested_names = paths.map { |path| File.basename(path) }
        (linked_names.grep(FRAMEWORK_FILENAME) | requested_names).each do |filename|
          Xcodeproj.remove_xcframework(
            xcodeproj: target.project,
            xcodeproj_target: target,
            xcframework_path: filename
          )
        end
      end

      def link_frameworks(target:, paths:)
        paths.each do |path|
          Xcodeproj.add_xcframework_to_build_phases(
            xcodeproj: target.project,
            xcodeproj_target: target,
            xcframework_path: path
          )
        end

        # All generated variants share the same parent directory.
        Xcodeproj.add_framework_search_path(
          xcodeproj_target: target,
          xcframework_path: paths.first,
          configurations: target.build_configurations.map(&:name)
        )
      end
    end
  end
end
