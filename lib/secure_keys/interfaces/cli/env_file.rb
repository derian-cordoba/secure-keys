require_relative '../../errors'
require_relative '../../support/logger'

module SecureKeys
  module CLI
    # Loads a dotenv file before any command reads ENV.
    #
    # - `--env-file PATH` (or SECURE_KEYS_ENV_FILE) loads that file; a missing file is an error.
    # - `--no-env-file` loads nothing.
    # - Otherwise a `.env` in the current folder is still loaded, with a deprecation warning:
    #   the build phase runs from $SRCROOT, so a stray .env there could supply secret values.
    #   Implicit loading goes away in 3.0.
    #
    # Variables already set in the environment always win over the file.
    class EnvFile
      OPTION = '--env-file'.freeze
      DISABLE = '--no-env-file'.freeze
      IMPLICIT = '.env'.freeze

      class Error < SecureKeys::Error; end

      # path: the file loaded, or nil; mode: :explicit, :implicit or :none
      Loaded = Data.define(:path, :mode)

      class << self
        # What the current process loaded, for `secure-keys doctor`
        attr_accessor :loaded
      end

      # @param loader [#call] (path, ignore:) loads a dotenv file without overriding ENV
      def initialize(variables: ENV, loader: nil)
        @variables = variables
        @loader = loader || lambda { |path, ignore:|
          require 'dotenv'
          Dotenv.load(path, ignore:)
        }
      end

      # Removes --env-file / --no-env-file from +argv+ (they are global), then loads.
      # @return [Loaded]
      # @raise [Error] when an explicit file is missing or unreadable, or --env-file has no path
      def prepare!(argv:)
        path, disabled = extract!(argv)
        path ||= @variables['SECURE_KEYS_ENV_FILE'].then { |value| value.to_s.empty? ? nil : value } unless disabled
        self.class.loaded = load(path:, disabled:)
      end

      private

      def extract!(argv)
        path = nil
        disabled = false
        index = 0
        while index < argv.length
          argument = argv[index]
          if argument == DISABLE
            disabled = true
            argv.delete_at(index)
          elsif argument == OPTION
            raise Error, "#{OPTION} needs a path" if argv[index + 1].nil? || argv[index + 1].start_with?('-')

            path = argv.delete_at(index + 1)
            argv.delete_at(index)
          elsif argument.start_with?("#{OPTION}=")
            path = argv.delete_at(index).delete_prefix("#{OPTION}=")
            raise Error, "#{OPTION} needs a path" if path.empty?
          else
            index += 1
          end
        end
        [path, disabled]
      end

      def load(path:, disabled:)
        return Loaded.new(path: nil, mode: :none) if disabled
        return explicit(path) if path

        implicit
      end

      def explicit(path)
        @loader.call(path, ignore: false)
        Loaded.new(path:, mode: :explicit)
      rescue SystemCallError => e
        raise Error, "Couldn't read the env file #{path} (#{e.class.name.split('::').last})"
      end

      def implicit
        return Loaded.new(path: nil, mode: :none) unless File.file?(IMPLICIT)

        @loader.call(IMPLICIT, ignore: true)
        Support::Logger.deprecated(
          message: "Loaded #{IMPLICIT} from #{Dir.pwd} implicitly. Pass #{OPTION} #{IMPLICIT} or set SECURE_KEYS_ENV_FILE " \
                   "to keep loading it, or #{DISABLE} to skip it. Implicit loading will be removed in 3.0."
        )
        Loaded.new(path: IMPLICIT, mode: :implicit)
      rescue SystemCallError
        # .env can be unreadable inside Xcode's sandboxed script phases; secrets come from the Keychain or ENV there
        Loaded.new(path: nil, mode: :none)
      end
    end
  end
end
