$LOAD_PATH << './lib'
require 'bundler/setup'
require 'secure_keys/support/extensions/kernel'
require 'secure_keys/support/logger'
require_relative 'helpers/simplecov_env'

SimpleCovEnv.start!

RSpec.configure do |rspec|
  rspec.expect_with :rspec do |config|
    # Remove the max formatted output length
    config.max_formatted_output_length = nil
  end

  rspec.before(:suite) do
    null_logger = Logger.new(File::NULL)
    SecureKeys::Support::Logger.instance_variable_set(:@logger, null_logger)
    SecureKeys::Support::Logger.instance_variable_set(:@error_logger, null_logger)
  end
end
