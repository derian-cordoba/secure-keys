require 'stringio'
require 'secure_keys/interfaces/cli/logger'

describe(SecureKeys::Core::Console::Logger) do
  let(:stdout) { StringIO.new }
  let(:stderr) { StringIO.new }

  # Real loggers over captured streams; the spec helper's null loggers come back afterwards
  around(:each) do |example|
    saved = %i[@logger @error_logger].to_h { |name| [name, described_class.instance_variable_get(name)] }
    original = [$stdout, $stderr]
    $stdout = stdout
    $stderr = stderr
    described_class.instance_variable_set(:@logger, nil)
    described_class.instance_variable_set(:@error_logger, nil)
    example.run
  ensure
    $stdout, $stderr = original
    saved.each { |name, value| described_class.instance_variable_set(name, value) }
  end

  def terminal(io)
    allow(io).to(receive(:tty?).and_return(true))
  end

  it('should keep information on stdout and send errors, warnings and deprecations to stderr') do
    described_class.success(message: 'done')
    described_class.message(message: 'plain')
    described_class.error(message: 'broken')
    described_class.warning(message: 'careful')
    described_class.deprecated(message: 'old')

    expect(stdout.string).to(include('done', 'plain'))
    expect(stdout.string).not_to(include('broken', 'careful', 'old'))
    expect(stderr.string).to(include('broken', 'careful', '[DEPRECATED] old'))
  end

  it('should not color output that is redirected to a file or pipe') do
    described_class.success(message: 'done')
    described_class.error(message: 'broken')

    expect(stdout.string + stderr.string).not_to(include("\e["))
  end

  it('should color output on a terminal, unless NO_COLOR is set') do
    terminal(stdout)
    terminal(stderr)
    described_class.error(message: 'broken')
    expect(stderr.string).to(include("\e[", 'broken'))

    stderr.truncate(0)
    stderr.rewind
    ENV['NO_COLOR'] = '1'
    described_class.error(message: 'broken')
    expect(stderr.string).not_to(include("\e["))
  ensure
    ENV.delete('NO_COLOR')
  end
end
