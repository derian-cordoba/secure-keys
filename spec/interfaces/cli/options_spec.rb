require 'English'
require 'tmpdir'
require 'secure_keys/interfaces/cli/options'

describe(SecureKeys::CLI::Options) do
  it('should prefer the command-line value, then SECURE_KEYS_<NAME>, then the default') do
    env = { 'SECURE_KEYS_OUTPUT' => 'from-variable.json' }

    expect(described_class.new({}, env: {}).fetch(:output, 'default.json')).to(eq('default.json'))
    expect(described_class.new({}, env:)[:output]).to(eq('from-variable.json'))
    expect(described_class.new({ output: 'from-flag.json' }, env:)[:output]).to(eq('from-flag.json'))
  end

  it('should ignore bare variables such as OUTPUT or STAGED') do
    options = described_class.new({}, env: { 'OUTPUT' => 'surprise.json', 'STAGED' => 'true' })

    expect([options[:output], options.flag?(:staged)]).to(eq([nil, false]))
  end

  it('should treat empty strings as unset, and tell given values from environment ones') do
    options = described_class.new({ output: '' }, env: { 'SECURE_KEYS_OUTPUT' => '', 'SECURE_KEYS_HELP' => 'true' })

    expect(options.fetch(:output, 'default.json')).to(eq('default.json'))
    expect(options.given?(:help)).to(be(false))
  end

  it('should not write a scan report because OUTPUT happens to be set') do
    bin = File.expand_path('../../../bin/secure-keys', __dir__)
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'A.swift'), "let x = 1\n")
      `cd #{dir} && OUTPUT=#{dir}/surprise.json #{bin} --no-env-file validate scan . 2>&1`

      expect($CHILD_STATUS.exitstatus).to(eq(0))
      expect(File.exist?(File.join(dir, 'surprise.json'))).to(be(false))
    end
  end
end
