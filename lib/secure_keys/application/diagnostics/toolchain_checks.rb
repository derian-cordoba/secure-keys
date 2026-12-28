require_relative '../../domain/diagnostics/check'

module SecureKeys
  module Application
    module Diagnostics
      # The Toolchain group: the phase command is on the build phase's PATH and runs on a Ruby
      # secure-keys supports, and Swift is new enough for the key-path helpers and --strict.
      class ToolchainChecks
        Check = Domain::Diagnostics::Check
        Fix = Domain::Diagnostics::Fix

        TOOLCHAIN = 'Toolchain'.freeze
        MINIMUM_KEY_PATH_SWIFT = Gem::Version.new('6.1')

        # secure-keys' own minimum (required_ruby_version in the gemspec)
        MINIMUM_RUBY = Gem::Version.new('3.3')

        # Stable ids of the problems these checks find (see Domain::Diagnostics::Check)
        COMMAND_NOT_ON_PHASE_PATH = 'toolchain.command_not_on_phase_path'.freeze
        COMMAND_NOT_FOUND = 'toolchain.command_not_found'.freeze
        RUBY_TOO_OLD = 'toolchain.ruby_version'.freeze
        SWIFT_VERSION = 'toolchain.swift_version'.freeze

        # @param resolution [#program, #arguments, #phase_path, #shell_path, #phase_ruby, #candidates]
        # @param swift_version [String, nil]
        # @return [Array<Check>]
        def call(resolution:, swift_version:)
          [command(resolution:), swift(version: swift_version)]
        end

        private

        def command(resolution:)
          program = resolution.program
          return phase_command(resolution:) if resolution.phase_path

          if resolution.shell_path
            return Check.new(
              group: TOOLCHAIN,
              status: :fail,
              label: "#{program} is on your shell's PATH but not the build phase's",
              detail: resolution.shell_path,
              fix: Fix.new(kind: :set_phase_command, details: { example: example(resolution:) }),
              id: COMMAND_NOT_ON_PHASE_PATH,
              subject: program
            )
          end

          Check.new(group: TOOLCHAIN, status: :fail, label: "#{program} was not found", fix: Fix.new(kind: :install_secure_keys), id: COMMAND_NOT_FOUND, subject: program)
        end

        # On macOS, /usr/bin comes first on the build phase's PATH, so `bundle` there is the
        # system's, which runs Ruby 2.6 and can't load secure-keys
        def phase_command(resolution:)
          program = resolution.program
          unless supported_ruby?(resolution.phase_ruby)
            return Check.new(
              group: TOOLCHAIN,
              status: :fail,
              label: "#{program} on the build phase's PATH runs Ruby #{resolution.phase_ruby}; secure-keys needs #{MINIMUM_RUBY}+",
              detail: resolution.phase_path,
              fix: Fix.new(kind: :set_phase_command, details: { example: example(resolution:) }),
              id: RUBY_TOO_OLD,
              subject: program
            )
          end

          Check.new(
            group: TOOLCHAIN,
            status: :pass,
            label: "#{program} is on the build phase's PATH",
            detail: resolution.phase_path
          )
        end

        # An unknown version passes: shims and wrappers choose their Ruby when they run
        def supported_ruby?(version)
          version.nil? || Gem::Version.new(version) >= MINIMUM_RUBY
        end

        # The phase command with the absolute path of the first other copy that runs on a supported
        # Ruby in the phase, such as "/Users/me/.rbenv/shims/bundle exec secure-keys"
        def example(resolution:)
          candidate = resolution.candidates.find { |each| each.path != resolution.phase_path && supported_ruby?(each.ruby) }
          [candidate.path, *resolution.arguments].join(' ') if candidate
        end

        def swift(version:)
          return Check.new(group: TOOLCHAIN, status: :skip, label: 'Swift not found; skipped the version check') if version.nil?
          return Check.new(group: TOOLCHAIN, status: :pass, label: "Swift #{version}: key-path helpers and --strict are available") if Gem::Version.new(version) >= MINIMUM_KEY_PATH_SWIFT

          Check.new(
            group: TOOLCHAIN,
            status: :warn,
            label: "Swift #{version}: key(for: \\.name) and --strict need Swift 6.1 (Xcode 16.3+)",
            fix: Fix.new(kind: :use_static_accessor),
            id: SWIFT_VERSION
          )
        end
      end
    end
  end
end
