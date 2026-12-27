require 'secure_keys/interfaces/cli/options'
require 'secure_keys/interfaces/cli/policy_facts'
require 'secure_keys/infrastructure/diagnostics/project_inspector'

describe(SecureKeys::CLI::PolicyFacts) do
  # No ci?: for an environment it says whether it reads environment variables, not whether this
  # is a CI build, so the facts must take ci: from the caller
  let(:selection) { double('selection', backend: 'aws') }

  def options(values = {})
    SecureKeys::CLI::Options.new(values, env: {})
  end

  def build(env:, on_ci: true, **values)
    described_class.build(selection:, options: options(values), env:, analytics: false, ci: on_ci)
  end

  it("should read the target's sandbox and --strict flags from Xcode's variables in a build") do
    xcode = { 'SRCROOT' => '/app', 'CONFIGURATION' => 'Release', 'TARGET_NAME' => 'App', 'ENABLE_USER_SCRIPT_SANDBOXING' => 'NO', 'OTHER_SWIFT_FLAGS' => '$(inherited) -Werror DeprecatedDeclaration' }

    facts = build(env: xcode, redacted: true, allow_production: true)

    expect(facts.to_h).to(
      eq(backend: 'aws', ci: true, names: nil, allow_production: true, sandbox_disabled: ['Release'], redaction: :strict, analytics: false, version: SecureKeys::VERSION, rotation_limits: nil, rotation: nil, target: 'App')
    )
    expect(build(env: xcode.merge('ENABLE_USER_SCRIPT_SANDBOXING' => 'YES', 'OTHER_SWIFT_FLAGS' => '')).to_h).to(include(sandbox_disabled: [], redaction: :none))
  end

  it('should say whether the build runs on CI as the caller does, whatever the source') do
    expect([build(env: {}, on_ci: true).ci, build(env: {}, on_ci: false).ci]).to(eq([true, false]))
  end

  it('should leave what only Xcode knows unknown in a build started by hand') do
    expect(build(env: { 'TARGET_NAME' => 'App' }).to_h).to(include(sandbox_disabled: nil, redaction: :none, target: nil))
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

    facts = described_class.doctor(selection:, names: %w[apiKey], analytics: true, targets: [target], ci: true)

    expect(facts.keys).to(eq([nil, 'App']))
    expect(facts[nil].to_h).to(include(backend: 'aws', names: %w[apiKey], analytics: true, sandbox_disabled: nil))
    expect(facts['App'].to_h).to(include(sandbox_disabled: ['Debug'], redaction: :redacted, backend: nil, target: 'App'))
  end
end
