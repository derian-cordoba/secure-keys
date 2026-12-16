require 'English'
require 'tmpdir'
require 'secure_keys/interfaces/cli/option_handler'

describe(SecureKeys::CLI::OptionHandler) do
  let(:handler) do
    Class.new(described_class) do
      const_set(:DEFAULTS, { output: nil, staged: false, xcframework: {} }.freeze)
    end
  end

  around(:each) do |example|
    names = %w[OUTPUT SECURE_KEYS_OUTPUT STAGED XCFRAMEWORK_ADD SECURE_KEYS_XCFRAMEWORK_ADD]
    saved = names.to_h { |name| [name, ENV.fetch(name, nil)] }
    names.each { |name| ENV.delete(name) }
    example.run
  ensure
    saved.each { |name, value| value.nil? ? ENV.delete(name) : ENV[name] = value }
  end

  it('should prefer the command-line value, then SECURE_KEYS_<NAME>, then the default') do
    expect(handler.fetch(key: :output, default: 'default.json')).to(eq('default.json'))

    ENV['SECURE_KEYS_OUTPUT'] = 'from-variable.json'
    expect(handler.fetch(key: :output)).to(eq('from-variable.json'))

    handler.set(key: :output, value: 'from-flag.json')
    expect(handler.fetch(key: :output)).to(eq('from-flag.json'))
  end

  it('should ignore bare variables such as OUTPUT or STAGED') do
    ENV['OUTPUT'] = 'surprise.json'
    ENV['STAGED'] = 'true'

    expect(handler.fetch(key: :output)).to(be_nil)
    expect(handler.fetch(key: :staged, default: false)).to(be(false))
  end

  it('should treat empty strings as unset') do
    handler.set(key: :output, value: '')
    ENV['SECURE_KEYS_OUTPUT'] = ''

    expect(handler.fetch(key: :output, default: 'default.json')).to(eq('default.json'))
  end

  it('should still read the documented bare XCFRAMEWORK_* names of the deprecated mode') do
    ENV['XCFRAMEWORK_ADD'] = 'true'

    expect(handler.fetch(key: %i[xcframework add])).to(eq('true'))
  end

  it('should keep values set during one invocation out of the next') do
    SecureKeys::CLI::Invocation.new(argv: []).run { handler.set(key: :output, value: 'first.json') }

    SecureKeys::CLI::Invocation.new(argv: []).run do
      expect(handler.fetch(key: :output)).to(be_nil)
    end
  end

  it('should not write a scan report because OUTPUT happens to be set') do
    bin = File.expand_path('../../bin/secure-keys', __dir__)
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'A.swift'), "let x = 1\n")
      `cd #{dir} && OUTPUT=#{dir}/surprise.json #{bin} --no-env-file validate scan . 2>&1`

      expect($CHILD_STATUS.exitstatus).to(eq(0))
      expect(File.exist?(File.join(dir, 'surprise.json'))).to(be(false))
    end
  end
end
