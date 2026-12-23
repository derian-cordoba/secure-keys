require 'json'
require_relative 'credentials'
require_relative '../command_runner'
require_relative '../../../domain/errors'

module SecureKeys
  module Infrastructure
    module Secrets
      module Aws
        # Credentials from the AWS CLI, for a Mac: `aws configure export-credentials` resolves
        # whatever the profile uses (IAM Identity Center/SSO, keys, a role) and prints them.
        # Needs AWS CLI 2.9 or later.
        class CliCredentials
          TIMEOUT = 30
          # Where Homebrew and the AWS installer put `aws`. A build started from Xcode runs its phases
          # with a minimal PATH that has none of them.
          SEARCH_PATH = %w[/opt/homebrew/bin /usr/local/bin].freeze
          ERROR_LENGTH = 200

          # @param profile [String, nil] the profile to use; nil uses AWS_PROFILE or the default one
          # @param runner [#call] CommandRunner
          # @param env [Hash] for PATH
          def initialize(profile:, runner: CommandRunner.new, env: ENV, search_path: SEARCH_PATH)
            @profile = profile
            @runner = runner
            @env = env
            @search_path = search_path
          end

          # @return [Credentials]
          # @raise [Domain::SecretUnavailable] when the CLI is missing, signed out or too old
          def fetch
            result = @runner.call(argv:, timeout: TIMEOUT)
            raise Domain::SecretUnavailable, "The AWS CLI has no credentials for #{describe} (#{failure(result)})" unless result.success?

            data = JSON.parse(result.out)
            raise JSON::ParserError unless data.is_a?(Hash)

            credentials = Credentials.new(
              access_key_id: data['AccessKeyId'],
              secret_access_key: data['SecretAccessKey'],
              session_token: data['SessionToken'],
              origin: "the AWS CLI (#{describe})"
            )
            raise JSON::ParserError unless credentials.complete?

            credentials
          rescue JSON::ParserError
            # The parser's message would quote the output, which holds the keys
            raise Domain::SecretUnavailable, 'aws configure export-credentials printed something other than credentials'
          rescue CommandRunner::NotFound
            raise Domain::SecretUnavailable, 'aws not found. Install the AWS CLI 2 (brew install awscli) and sign in, or set AWS_ACCESS_KEY_ID'
          rescue CommandRunner::TimedOut => e
            raise Domain::SecretUnavailable, "Getting AWS credentials: #{e.message}"
          end

          private

          def describe
            @profile ? "profile #{@profile}" : 'the default profile'
          end

          def argv
            command = [executable, 'configure', 'export-credentials', '--format', 'process']
            @profile ? command + ['--profile', @profile] : command
          end

          def executable
            folders = @env.fetch('PATH', '').split(File::PATH_SEPARATOR) + @search_path
            folders.lazy.map { |folder| File.join(folder, 'aws') }.find { |path| File.file?(path) && File.executable?(path) } || 'aws'
          end

          # The CLI's own message, such as "The SSO session associated with this profile has expired"
          def failure(result)
            message = result.err.strip.lines.reject { |line| line.strip.empty? }.first.to_s.strip
            status = result.status ? "exit #{result.status}" : 'killed'
            message.empty? ? status : "#{status}: #{message[0, ERROR_LENGTH]}"
          end
        end
      end
    end
  end
end
