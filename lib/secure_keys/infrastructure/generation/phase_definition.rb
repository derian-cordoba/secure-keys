require_relative '../analytics/id_map'
require_relative '../policy/policy_file'
require_relative '../rotation/inventory_file'
require_relative 'paths'
require_relative 'strict_flags'

module SecureKeys
  module Infrastructure
    module Generation
      # Everything that makes up the secure-keys build phase, whoever adds it to the project:
      # `source install` writes it into an .xcodeproj (BuildPhaseInstaller), and `source phase`
      # prints it for project generators such as Tuist and XcodeGen, which rewrite the .xcodeproj
      # and would drop a phase added by `install`. Builds no files and touches no project.
      class PhaseDefinition
        NAME = '[secure-keys] Generate secrets'.freeze
        CONFIG_FILE = '.secure-keys.yml'.freeze
        POLICY_FILE = Policy::PolicyFile::DEFAULT_PATH
        DEFAULT_COMMAND = 'secure-keys'.freeze

        # Other files the phase writes. Xcode's user script sandbox (on by default) lets a phase
        # create only the files it declares as outputs; SCRIPT_OUTPUT_FILE_0 stays the generated file.
        IGNORE_OUTPUT = "#{KEYS_DIRECTORY}/.gitignore".freeze
        ANALYTICS_OUTPUT = Analytics::IdMap::DEFAULT_PATH
        INVENTORY_OUTPUT = Rotation::InventoryFile::DEFAULT_PATH

        # Xcode does not load the user's shell profile, so make common Ruby version
        # managers and Homebrew visible to the script.
        PATH_ENTRIES = %w[
          $HOME/.rbenv/shims $HOME/.asdf/shims $HOME/.local/share/mise/shims /opt/homebrew/bin /usr/local/bin
        ].freeze

        # They go first when the only Ruby the phase would find is macOS's own (/usr/bin/ruby, Ruby
        # 2.6, which can't run secure-keys) or none: that is a build started from Xcode, whose PATH
        # puts /usr/bin first, so `bundle exec secure-keys` would otherwise run /usr/bin/bundle. When
        # the caller already chose a Ruby (fastlane, CI, xcodebuild from a shell), they go last, so
        # that Ruby keeps precedence. One line, so both project formats store it the same way.
        SCRIPT_PATH = [
          'case "$(command -v ruby)" in',
          "\"\"|/usr/bin/ruby) export PATH=\"#{PATH_ENTRIES.join(':')}:$PATH\" ;;",
          "*) export PATH=\"$PATH:#{PATH_ENTRIES.join(':')}\" ;;",
          'esac'
        ].join(' ').freeze

        # What `install` wrote up to 3.4: the entries always last, so a build from Xcode ran macOS's
        # /usr/bin/bundle. doctor asks to install the phase again when it finds this line.
        LEGACY_SCRIPT_PATH = "export PATH=\"$PATH:#{PATH_ENTRIES.join(':')}\"".freeze

        # The generated file, relative to the project folder: the file the target compiles
        attr_reader :output

        # @param output [String] generated file, relative to the project folder
        # @param command [String] what the phase runs when SECURE_KEYS_COMMAND isn't set
        # @param redacted [Boolean] generate `SecureKeys.Secret` values (`source --redacted`)
        # @param analytics [Boolean] analytics is on in .secure-keys.yml, so the phase writes the ID map
        # @param inventory [Boolean] a secret has a maximum age, so the phase writes the inventory
        # @param config_file [Boolean] .secure-keys.yml exists, so it is an input of the phase
        # @param policy_file [Boolean] .secure-keys-policy.yml exists, so it is an input of the phase:
        #   Xcode's user script sandbox denies reading a file the phase doesn't declare
        # @param base_policy_inputs [Array<String>] the files of the central policy it extends, read too
        #   (PolicyFile#base_policy_inputs); only with policy_file
        # @param environments [Hash{String => String}] build configuration => environment name
        # @param strict [Boolean] fail the build when a secret is printed or logged
        # @param disable_sandboxing [Boolean] turn off ENABLE_USER_SCRIPT_SANDBOXING
        def initialize(
          output:,
          command: DEFAULT_COMMAND,
          redacted: false,
          analytics: false,
          inventory: false,
          config_file: false,
          policy_file: false,
          base_policy_inputs: [],
          environments: {},
          strict: false,
          disable_sandboxing: false
        )
          @output = output
          @command = command
          @redacted = redacted || strict
          @analytics = analytics
          @inventory = inventory
          @config_file = config_file
          @policy_file = policy_file
          @base_policy_inputs = policy_file ? base_policy_inputs : []
          @environments = environments
          @strict = strict
          @disable_sandboxing = disable_sandboxing
        end

        def name
          NAME
        end

        def script
          <<~SH
            set -e
            #{SCRIPT_PATH}
            cd "$SRCROOT"
            # Set SECURE_KEYS_COMMAND (e.g. "bundle exec secure-keys") to override the command.
            # SECURE_KEYS_ENV selects an environment from #{CONFIG_FILE}; set it per build configuration.
            ${SECURE_KEYS_COMMAND:-#{@command}} source --output "$SCRIPT_OUTPUT_FILE_0"#{' --redacted' if @redacted}
          SH
        end

        # @return [Array<String>] relative to the project folder
        def input_paths
          [(CONFIG_FILE if @config_file), (POLICY_FILE if @policy_file), *@base_policy_inputs].compact
        end

        # The generated file comes first: the script writes it to SCRIPT_OUTPUT_FILE_0
        # @return [Array<String>] relative to the project folder
        def output_paths
          [@output, IGNORE_OUTPUT, (ANALYTICS_OUTPUT if @analytics), (INVENTORY_OUTPUT if @inventory)].compact
        end

        # Settings for every configuration of the target
        # @return [Hash{String => String}]
        def base_settings
          settings = {}
          settings['ENABLE_USER_SCRIPT_SANDBOXING'] = 'NO' if @disable_sandboxing
          settings['OTHER_SWIFT_FLAGS'] = StrictFlags.add(nil) if @strict
          settings
        end

        # @return [Hash{String => Hash{String => String}}] configuration => settings
        def configuration_settings
          @environments.transform_values { |environment| { 'SECURE_KEYS_ENV' => environment } }
        end
      end
    end
  end
end
