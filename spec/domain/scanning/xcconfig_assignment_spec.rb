require 'secure_keys/domain/scanning/xcconfig_assignment'

describe(SecureKeys::Domain::Scanning::XcconfigAssignment) do
  def parse(line, file_path: 'Config/Release.xcconfig')
    described_class.parse(file_path:, line:)
  end

  # MARK: matches

  it('should parse a sensitive setting with a literal value') do
    # when
    assignment = parse("STRIPE_SECRET_KEY = 4f9c2b7e1d8a6035\n")

    # then
    expect(assignment.name).to(eq('STRIPE_SECRET_KEY'))
    expect(assignment.value).to(eq('4f9c2b7e1d8a6035'))
    expect(assignment.begin).to(eq(0))
  end

  it('should parse a setting with conditions and a trailing comment') do
    # given
    line = '  API_KEY[config=Release][sdk=iphoneos*] = 4f9c2b7e1d8a6035 // from the dashboard'

    # when
    assignment = parse(line)

    # then
    expect(assignment.value).to(eq('4f9c2b7e1d8a6035'))
    expect(assignment.begin).to(eq(2))
    expect(line[assignment.value_begin...assignment.value_end]).to(eq('4f9c2b7e1d8a6035'))
  end

  it('should parse a quoted value and a setting without spaces around =') do
    expect(parse('AUTH_TOKEN="4f9c2b7e1d8a6035"').value).to(eq('"4f9c2b7e1d8a6035"'))
    expect(parse('DB_PASSWORD=correct-horse-battery').value).to(eq('correct-horse-battery'))
  end

  it('should match sensitive names in any case') do
    expect(parse('apiKey = 4f9c2b7e1d8a6035')).not_to(be_nil)
    expect(parse('SERVICE_CREDENTIAL = 4f9c2b7e1d8a6035')).not_to(be_nil)
  end

  # MARK: skips

  it('should skip a file that is not an xcconfig') do
    expect(parse('API_KEY = 4f9c2b7e1d8a6035', file_path: 'Secrets.swift')).to(be_nil)
    expect(parse('API_KEY = 4f9c2b7e1d8a6035', file_path: nil)).to(be_nil)
  end

  it('should skip a setting whose name is not sensitive') do
    expect(parse('PRODUCT_BUNDLE_IDENTIFIER = com.example.app')).to(be_nil)
    expect(parse('INFOPLIST_KEY_CFBundleDisplayName = Example')).to(be_nil)
  end

  it('should skip a value that refers to another setting') do
    expect(parse('API_KEY = $(inherited)')).to(be_nil)
    expect(parse('API_KEY = ${SECURE_API_KEY}')).to(be_nil)
    expect(parse('API_KEY = prefix_$(SUFFIX)')).to(be_nil)
  end

  it('should skip an empty, short, boolean or multi-word value') do
    expect(parse('API_KEY =')).to(be_nil)
    expect(parse('API_KEY = abc123')).to(be_nil)
    expect(parse('ENABLE_AUTH_LOGGING = YES')).to(be_nil)
    expect(parse('AUTH_PROMPT = Sign in to continue')).to(be_nil)
  end

  it('should read // as the start of a comment, the way Xcode does') do
    expect(parse('AUTH_CALLBACK = myapp://callback')).to(be_nil)
  end

  it('should skip a line that is not an assignment') do
    expect(parse('#include "Shared.xcconfig"')).to(be_nil)
    expect(parse('// API_KEY = 4f9c2b7e1d8a6035')).to(be_nil)
  end

  # MARK: performance

  it('should parse long runs of spaces or comment markers in linear time') do
    # given
    lines = ["A=#{' ' * 50_000}x", "A=#{'//' * 50_000}", "API_KEY = #{'a ' * 50_000}"]

    # when
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    lines.each { |line| parse(line) }
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    # then
    expect(elapsed).to(be < 0.5)
  end
end
