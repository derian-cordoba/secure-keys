require 'json'
require 'time'
require_relative 'command_runner'
require_relative '../../domain/errors'
require_relative '../../domain/secrets/secret_location'
require_relative '../../domain/secrets/secret_source'

module SecureKeys
  module Infrastructure
    module Secrets
      # Reads every secret from one 1Password item with a single `op item get` call: each secret is
      # the field labeled like its name (in +section+, when one is set). The item is read once per
      # process and kept in memory, so a build asks 1Password once, however many secrets it embeds.
      class OnePasswordSource
        include Domain::SecretSource

        DEFAULT_TIMEOUT = 30
        # Where Homebrew installs `op` on Apple silicon and Intel. A build started from Xcode runs
        # its phases with a minimal PATH that has neither.
        SEARCH_PATH = %w[/opt/homebrew/bin /usr/local/bin].freeze
        ERROR_LENGTH = 200

        # @param settings [Domain::Environments::OnePasswordSettings]
        # @param runner [#call] runs an argv (CommandRunner)
        # @param timeout [Numeric] seconds the `op` call may take, including a Touch ID prompt
        # @param env [Hash] for PATH
        def initialize(settings:, runner: CommandRunner.new, timeout: DEFAULT_TIMEOUT, search_path: SEARCH_PATH, env: ENV)
          @settings = settings
          @runner = runner
          @timeout = timeout
          @search_path = search_path
          @env = env
        end

        # @param key [String] the secret name, which is the field's label
        # @return [String, nil] the field's value; nil when it is empty
        # @raise [Domain::SecretUnavailable] when `op` is missing or fails, or the item has no such field
        def fetch(key:)
          matches = fields.select { |field| field['label'] == key }
          raise Domain::SecretUnavailable, "#{describe} has no field labeled '#{key}'" if matches.empty?
          raise Domain::SecretUnavailable, ambiguous(key, matches) if matches.length > 1

          value = matches.first['value'].to_s
          value.empty? ? nil : value
        end

        # Whether +name+ can be read. The item is read with its values (in memory only), so `doctor`
        # needs one call for every secret and the credential check.
        # @return [Domain::SecretLocation]
        def locate(name:)
          found = !fetch(key: name).nil?
          Domain::SecretLocation.new(
            found:,
            where: found ? describe : nil,
            tried: found ? [] : ["#{describe} (the field '#{name}' is empty)"]
          )
        rescue Domain::SecretUnavailable => e
          Domain::SecretLocation.new(found: false, where: nil, tried: [e.message])
        end

        # When the item last changed (its updated_at); every field in it shares that date
        # @return [Time, nil] nil when the item can't be read or has no date
        def changed_at(name: nil) # rubocop:disable Lint/UnusedMethodArgument -- one date for every name
          updated = item['updated_at']
          updated.is_a?(String) ? Time.iso8601(updated).utc : nil
        rescue Domain::SecretUnavailable, ArgumentError
          nil
        end

        # For headings: "1Password Mobile/iOS Production"
        # @return [String]
        def label
          "1Password #{@settings.path}"
        end

        private

        def describe
          "1Password item '#{@settings.item}' (vault #{@settings.vault}#{", section #{@settings.section}" if @settings.section})"
        end

        # The item's fields, narrowed to the section when one is set
        def fields
          @fields ||= begin
            all = item.fetch('fields', [])
            @settings.section ? all.select { |field| field.dig('section', 'label') == @settings.section } : all
          end
        end

        def item
          @item ||= read_item
        end

        def read_item
          result = run
          raise Domain::SecretUnavailable, "Reading #{describe} failed (#{failure(result)})" unless result.success?

          parsed = JSON.parse(result.out)
          raise JSON::ParserError unless parsed.is_a?(Hash)

          parsed
        rescue JSON::ParserError
          # The parser's message quotes the output, which holds the values
          raise Domain::SecretUnavailable, "Reading #{describe}: op printed something other than an item in JSON"
        end

        def run
          @runner.call(argv:, timeout: @timeout)
        rescue CommandRunner::NotFound
          raise Domain::SecretUnavailable,
                "#{@settings.cli} not found. Install the 1Password CLI (brew install 1password-cli), " \
                'or set cli: under 1password: to its path'
        rescue CommandRunner::TimedOut => e
          raise Domain::SecretUnavailable, "Reading #{describe}: #{e.message} (waiting for Touch ID or a sign-in?)"
        end

        # --reveal: newer `op` versions leave concealed values out of the JSON without it
        def argv
          command = [executable, 'item', 'get', @settings.item, '--vault', @settings.vault, '--format', 'json', '--reveal']
          @settings.account ? command + ['--account', @settings.account] : command
        end

        # A bare name is looked up on PATH, then in the Homebrew folders; a path is used as is
        def executable
          cli = @settings.cli
          return cli if cli.include?('/')

          folders = @env.fetch('PATH', '').split(File::PATH_SEPARATOR) + @search_path
          folders.lazy.map { |folder| File.join(folder, cli) }.find { |path| File.file?(path) && File.executable?(path) } || cli
        end

        def ambiguous(key, matches)
          sections = matches.map { |field| field.dig('section', 'label') || '(no section)' }.uniq
          "#{describe} has #{matches.length} fields labeled '#{key}' (#{sections.join(', ')}); " \
            'set section: under 1password:, or rename them'
        end

        def failure(result)
          message = result.err.strip.lines.first.to_s.strip
          status = result.status ? "exit #{result.status}" : 'killed'
          message.empty? ? status : "#{status}: #{message[0, ERROR_LENGTH]}"
        end
      end
    end
  end
end
