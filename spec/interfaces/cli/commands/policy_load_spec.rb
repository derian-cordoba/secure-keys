require 'open3'
require 'rbconfig'

# The policy command names PolicyFile and PolicyCache when its class is defined, so it must
# require them itself rather than rely on another command loading them first
describe('secure_keys/interfaces/cli/commands/policy') do
  it('should load on its own') do
    lib = File.expand_path('../../../../lib', __dir__)
    _, error, status = Open3.capture3(RbConfig.ruby, '-I', lib, '-e', "require 'secure_keys/interfaces/cli/commands/policy'")

    expect(status).to(be_success, error)
  end
end
