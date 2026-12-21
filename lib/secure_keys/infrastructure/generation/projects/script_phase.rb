module SecureKeys
  module Infrastructure
    module Generation
      # Adapters that read and edit an .xcodeproj in each project format, behind the same
      # operations: PbxprojProject (project.pbxproj) and JSONProject (Xcode 27's project.xcproj).
      # Targets are named by their name, and paths are relative to the folder of the .xcodeproj.
      module Projects
        # A Run Script phase, as both formats describe it. The adapters always install it to
        # run on every build, with /bin/sh, and without logging the environment.
        # script: the whole script, lines separated by "\n"
        ScriptPhase = Data.define(:name, :script, :input_paths, :output_paths) do
          # @return [String, nil] the first output, relative to the project folder ($(SRCROOT))
          def output
            output_paths.first&.sub(%r{\A\$\(SRCROOT\)/}, '')
          end
        end
      end
    end
  end
end
