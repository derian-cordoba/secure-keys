require_relative '../../errors'

module SecureKeys
  module CLI
    # Loads a dotenv file before any command reads ENV.
    #
    # - `--env-file PATH` (or SECURE_KEYS_ENV_FILE) loads that file; a missing file is an error.
    # - `--no-env-file` loads nothing, even with SECURE_KEYS_ENV_FILE set.
    # - Nothing else is loaded. Since 3.0 a `.env` in the current folder is no longer picked up
    #   implicitly: the build phase runs from $SRCROOT, so a stray .env there could supply secret
    #   values. It is reported as :skipped, so `doctor` can point it out.
    #
    # Variables already set in the environment always win over the file.
    class EnvFile
      OPTION = '--env-file'.freeze
      DISABLE = '--no-env-file'.freeze
      DOTENV = '.env'.freeze

      class Error < SecureKeys::Error; end

      # mode: :explicit (path was loaded), :skipped (a ./.env at path exists but nothing asked for it;
      # 3.0 no longer loads it implicitly) or :none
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
        return explicit(path) if path
        return Loaded.new(path: DOTENV, mode: :skipped) if !disabled && File.file?(DOTENV)

        Loaded.new(path: nil, mode: :none)
      end

      def explicit(path)
        @loader.call(path, ignore: false)
        Loaded.new(path:, mode: :explicit)
      rescue SystemCallError => e
        raise Error, "Couldn't read the env file #{path} (#{e.class.name.split('::').last})"
      end
    end
  end
end
