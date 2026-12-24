require 'secure_keys/interfaces/cli/options'
require 'secure_keys/interfaces/cli/policy_facts'
require 'secure_keys/infrastructure/diagnostics/project_inspector'

describe(SecureKeys::CLI::PolicyFacts) do
  let(:selection) { double('selection', backend: 'aws', ci?: true) }

  def options(values = {})
    SecureKeys::CLI::Options.new(values, env: {})
  end

  def build(env:, **values)
    described_class.build(selection:, options: options(values), env:, analytics: false)
  end

  it("should read the target's sandbox and --strict flags from Xcode's variables in a build") do
    xcode = { 'SRCROOT' => '/app', 'CONFIGURATION' => 'Release', 'ENABLE_USER_SCRIPT_SANDBOXING' => 'NO', 'OTHER_SWIFT_FLAGS' => '$(inherited) -Werror DeprecatedDeclaration' }

    facts = build(env: xcode, redacted: true, allow_production: true)

    expect(facts.to_h).to(
      eq(backend: 'aws', ci: true, names: nil, allow_production: true, sandbox_disabled: ['Release'], redaction: :strict, analytics: false, version: SecureKeys::VERSION, rotation_limits: nil, rotation: nil)
    )
    expect(build(env: xcode.merge('ENABLE_USER_SCRIPT_SANDBOXING' => 'YES', 'OTHER_SWIFT_FLAGS' => '')).to_h).to(include(sandbox_disabled: [], redaction: :none))
  end

  it('should leave what only Xcode knows unknown in a build started by hand') do
    expect(build(env: {}).to_h).to(include(sandbox_disabled: nil, redaction: :none))
    expect(build(env: {}, redacted: true).redaction).to(be_nil)
  end

  it('should take an install from its options') do
    expect(described_class.install(options: options(strict: true, disable_script_sandboxing: true), analytics: true).to_h).to(
      include(redaction: :strict, sandbox_disabled: ['every configuration (--disable-script-sandboxing)'], analytics: true, backend: nil)
    )
    expect(described_class.install(options: options(redacted: true), analytics: false).to_h).to(include(redaction: :redacted, sandbox_disabled: []))
  end

  it("should give doctor the project's facts and each target's") do
    target = SecureKeys::Infrastructure::Diagnostics::TargetFacts.new(
      name: 'App',
      phase_position: 0,
      phase_before: nil,
      output: 'x',
      output_compiled: true,
      output_ignored: true,
      command: 'secure-keys',
      sandboxed_configurations: [],
      environments: {},
      configurations: %w[Debug Release],
      unsandboxed_configurations: ['Debug'],
      redacted: true,
      strict_configurations: ['Release']
    )

    facts = described_class.doctor(selection:, names: %w[apiKey], analytics: true, targets: [target])

    expect(facts.keys).to(eq([nil, 'App']))
    expect(facts[nil].to_h).to(include(backend: 'aws', names: %w[apiKey], analytics: true, sandbox_disabled: nil))
    expect(facts['App'].to_h).to(include(sandbox_disabled: ['Debug'], redaction: :redacted, backend: nil))
  end
end
