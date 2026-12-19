require 'shellwords'
require_relative 'command_runner'
require_relative '../../domain/errors'
require_relative '../../domain/environments/errors'
require_relative '../../domain/environments/environment_configuration'
require_relative '../../domain/secrets/secret_location'
require_relative '../../domain/secrets/secret_source'

module SecureKeys
  module Infrastructure
    module Secrets
      # Reads each secret by running a command that prints its value, such as an external
      # secret manager's CLI: `op read "op://Mobile/iOS/{name}"`. {name} is replaced by the
      # secret's name in each argument, and the program runs without a shell, so a name can't
      # inject anything.
      class CommandSource
        include Domain::SecretSource

        PLACEHOLDER = Domain::Environments::EnvironmentConfig::NAME_PLACEHOLDER
        DEFAULT_TIMEOUT = 30
        # Enough of the program's error output to say why it failed (not signed in, no such item…)
        ERROR_LENGTH = 200

        # @param command [String] the command, with {name} where the secret's name goes
        # @param runner [#call] runs an argv (CommandRunner)
        # @param timeout [Numeric] seconds each run may take
        # @raise [Domain::Environments::ConfigurationError] when the command can't be split into arguments
        def initialize(command:, runner: CommandRunner.new, timeout: DEFAULT_TIMEOUT)
          @template = parse(command)
          @runner = runner
          @timeout = timeout
          @values = {}
        end

        # Runs the command for +key+. Each name runs once per process, so `doctor`, which locates
        # every secret and then inspects the values, doesn't ask the manager twice.
        # @param key [String] the secret name
        # @return [String, nil] what the command printed, without its final newline; nil when it printed nothing
        # @raise [Domain::SecretUnavailable] when the program is missing, fails or times out
        def fetch(key:)
          return @values[key] if @values.key?(key)

          result = run(key)
          unless result.success?
            raise Domain::SecretUnavailable,
                  "Reading '#{key}' with #{program} failed (#{failure(result)})"
          end

          value = result.out.chomp
          @values[key] = value.empty? ? nil : value
        end

        # Whether +name+ can be read. A command can't tell without printing the value, so this
        # runs it; the value stays in memory and is never reported.
        # @return [Domain::SecretLocation]
        def locate(name:)
          found = !fetch(key: name).nil?
          Domain::SecretLocation.new(
            found:,
            where: found ? "command #{program}" : nil,
            tried: found ? [] : ["command #{program} (printed nothing)"]
          )
        rescue Domain::SecretUnavailable => e
          Domain::SecretLocation.new(found: false, where: nil, tried: [e.message])
        end

        # The program's name, for messages: never the whole command, which may carry options
        # that are nobody's business in a build log
        # @return [String]
        def program
          File.basename(@template.first)
        end

        # For headings: "command op"
        # @return [String]
        def label
          "command #{program}"
        end

        private

        def parse(command)
          argv = Shellwords.split(command.to_s)
          raise Domain::Environments::ConfigurationError, 'The secret command is empty' if argv.empty?

          argv
        rescue ArgumentError => e
          raise Domain::Environments::ConfigurationError, "The secret command can't be split into arguments: #{e.message}"
        end

        def run(key)
          argv = @template.map { |argument| argument.gsub(PLACEHOLDER) { key } }
          @runner.call(argv:, timeout: @timeout)
        rescue CommandRunner::NotFound
          raise Domain::SecretUnavailable,
                "#{program} not found. Install it, or use its absolute path in command: " \
                '(Xcode build phases run with a minimal PATH)'
        rescue CommandRunner::TimedOut => e
          raise Domain::SecretUnavailable, "Reading '#{key}': #{e.message}"
        end

        def failure(result)
          message = result.err.strip.lines.first.to_s.strip
          status = result.status ? "exit #{result.status}" : 'killed'
          return status if message.empty?

          "#{status}: #{message[0, ERROR_LENGTH]}"
        end
      end
    end
  end
end
