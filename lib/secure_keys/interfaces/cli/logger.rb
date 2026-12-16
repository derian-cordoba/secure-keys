require 'colorize'
require 'logger'
require 'tty-screen'
require_relative 'runtime_configuration'

module SecureKeys
  module Core
    module Console
      # Informational output goes to stdout; errors, warnings and deprecations go to stderr,
      # so output meant for scripts (`keys list`, reports) stays clean. Colors are only used
      # when the receiving stream is a terminal and NO_COLOR is not set.
      module Logger
        module_function

        # Log a success message
        # @param message [String] the message to log
        def success(message:)
          logger.info(paint(message, :green, $stdout))
        end

        # Log an error message
        # @param message [String] the message to log
        def error(message:)
          error_logger.error(paint(message, :red, $stderr))
        end

        # Log an important message
        # @param message [String] the message to log
        def important(message:)
          logger.info(paint(message, :blue, $stdout))
        end

        # Log a warning message
        # @param message [String] the message to log
        def warning(message:)
          error_logger.warn(paint(message, :yellow, $stderr))
        end

        # Log a message without any formatting
        # @param message [String] the message to log
        def message(message:)
          logger.info(message.to_s)
        end

        # Log a deprecated message
        # @param message [String] the message to log
        def deprecated(message:)
          error_logger.warn(paint("[DEPRECATED] #{message}", :yellow, $stderr))
        end

        # Log a command message
        # @param command [String] the command to log
        def command(command:)
          logger.info(paint("$ #{command}", :cyan, $stdout))
        end

        # Log a verbose message
        # @param message [String] the message to log
        def verbose(message:)
          logger.debug(message.to_s) if Globals.verbose?
        end

        # Crash the terminal with a message
        # @param message [String] the message to log
        def crash!(message:)
          raise(StandardError.new, message)
        end

        # Kill the terminal with a message
        # @param message [String] the message to log
        def kill!(message:)
          error(message:)
          exit(1)
        end

        # Log a command output
        # @param command [String] the command to log
        def command_output(command:)
          actual = encode_as_utf_8_if_possible(message: command).split("\r")
                                                                .last || ''
          actual.split("\n").each do |cmd|
            prefix = cmd.include?('▸') ? '' : '▸ '
            logger.info("#{prefix} #{paint(cmd, :magenta, $stdout)}")
          end
        end

        # The stdout logger, created on first use
        # @return [Logger] the logger instance
        def logger
          @logger ||= build_logger($stdout)
        end

        # The stderr logger for errors, warnings and deprecations, created on first use
        # @return [Logger] the logger instance
        def error_logger
          @error_logger ||= build_logger($stderr)
        end

        def build_logger(stream)
          stream.sync = true
          ::Logger.new(stream).tap do |log|
            log.formatter = proc do |severity, datetime, _, message|
              "#{format_string(datetime:, severity:)} #{message}\n"
            end
          end
        end

        # @param color [Symbol] a colorize color, or :bold
        def paint(text, color, stream)
          return text.to_s unless color?(stream)

          color == :bold ? text.to_s.bold : text.to_s.colorize(color)
        end

        # https://no-color.org: any non-empty NO_COLOR disables colors
        def color?(stream)
          stream.respond_to?(:tty?) && stream.tty? && ENV.fetch('NO_COLOR', '').empty?
        end

        # Format the log string
        # @param datetime [Time] the datetime to format
        # @param severity [String] the severity of the log
        # @return [String] the formatted string
        def format_string(datetime: Time.now, severity: '')
          return "#{severity} [#{datetime.strftime('%Y-%m-%d %H:%M:%S.%2N')}]: " if Globals.verbose?

          "[#{datetime.strftime('%H:%M:%S')}]: "
        end

        # Encode a message as UTF-8 if possible
        # @param message [String] the message to encode
        # @return [String] the encoded message
        def encode_as_utf_8_if_possible(message:)
          return message if message.valid_encoding?

          return message.encode(Encoding::UTF_8, Encoding::UTF_16) if message.dup
                                                                             .force_encoding(Encoding::UTF_16)
                                                                             .valid_encoding?

          message.encode(Encoding::UTF_8, invalid: :replace)
        end
      end
    end
  end
end
