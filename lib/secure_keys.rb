#!/usr/bin/env ruby

require_relative 'secure_keys/version'
require_relative 'secure_keys/support/extensions/kernel'
require_relative 'secure_keys/bootstrap/generator'
require_relative 'secure_keys/interfaces/cli/runtime_configuration'
require_relative 'secure_keys/interfaces/cli/logger'
require_relative 'secure_keys/interfaces/cli/env_file'
require_relative 'secure_keys/interfaces/cli/generation/parser'
require_relative 'secure_keys/infrastructure/generation/xcframework'

require_relative 'secure_keys/interfaces/ruby_api/scanner'
require_relative 'secure_keys/interfaces/ruby_api/validator'

module SecureKeys
  def self.run(argv = ARGV)
    CLI::Invocation.new(argv:).run do
      # Before any command reads ENV; --env-file and --no-env-file are global
      CLI::EnvFile.new.prepare!(argv: CLI::Invocation.argv)
      Core::Console::Argument::Parser.new
      Core::Generator.new.generate
    end
  end
end
