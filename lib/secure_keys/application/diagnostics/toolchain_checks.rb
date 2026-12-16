require_relative '../../domain/diagnostics/check'

module SecureKeys
  module Application
    module Diagnostics
      # The Toolchain group: the phase command is on the build phase's PATH, and Swift is new
      # enough for the key-path helpers and --strict.
      class ToolchainChecks
        Check = Domain::Diagnostics::Check
        Fix = Domain::Diagnostics::Fix

        TOOLCHAIN = 'Toolchain'.freeze
        MINIMUM_KEY_PATH_SWIFT = Gem::Version.new('6.1')

        # @param resolution [#program, #phase_path, #shell_path]
        # @param swift_version [String, nil]
        # @return [Array<Check>]
        def call(resolution:, swift_version:)
          [command(resolution:), swift(version: swift_version)]
        end

        private

        def command(resolution:)
          program = resolution.program
          return Check.new(group: TOOLCHAIN, status: :pass, label: "#{program} is on the build phase's PATH", detail: resolution.phase_path) if resolution.phase_path

          if resolution.shell_path
            return Check.new(
              group: TOOLCHAIN,
              status: :fail,
              label: "#{program} is on your shell's PATH but not the build phase's",
              detail: resolution.shell_path,
              fix: Fix.new(kind: :set_phase_command, details: { example: resolution.shell_path })
            )
          end

          Check.new(group: TOOLCHAIN, status: :fail, label: "#{program} was not found", fix: Fix.new(kind: :install_secure_keys))
        end

        def swift(version:)
          return Check.new(group: TOOLCHAIN, status: :skip, label: 'Swift not found; skipped the version check') if version.nil?
          return Check.new(group: TOOLCHAIN, status: :pass, label: "Swift #{version}: key-path helpers and --strict are available") if Gem::Version.new(version) >= MINIMUM_KEY_PATH_SWIFT

          Check.new(
            group: TOOLCHAIN,
            status: :warn,
            label: "Swift #{version}: key(for: \\.name) and --strict need Swift 6.1 (Xcode 16.3+)",
            fix: Fix.new(kind: :use_static_accessor)
          )
        end
      end
    end
  end
end
