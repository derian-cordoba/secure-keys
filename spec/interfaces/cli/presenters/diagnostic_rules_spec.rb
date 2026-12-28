require 'secure_keys/interfaces/cli/presenters/diagnostic_rules'

describe(SecureKeys::CLI::Presenters::DiagnosticRules) do
  # Every id a check class declares (a frozen String constant shaped like group.name)
  let(:ids) do
    diagnostics = SecureKeys::Application::Diagnostics
    diagnostics.constants.map { |name| diagnostics.const_get(name) }.grep(Class).flat_map do |klass|
      klass.constants(false).map { |name| klass.const_get(name) }.grep(String).grep(/\A[a-z]+\.[a-z_]+\z/)
    end
  end

  it('should describe every id the checks declare') do
    expect(ids.length).to(be >= 28)
    expect(ids - described_class::RULES.keys).to(eq([]))
    expect(described_class::RULES.keys - ids).to(eq([]))
  end

  it('should describe a broken policy rule by its id') do
    expect(described_class.rule(id: 'policy.sources.ci')).to(
      eq(described_class::Rule.new(description: 'Breaks the organization policy rule sources.ci', level: :error, help_uri: described_class::POLICY_HELP))
    )
  end

  it('should give a warning level only to what the checks report as a warning') do
    expect(described_class::RULES.select { |_, rule| rule.level == :warning }.keys).to(
      contain_exactly(
        'configuration.env_file_skipped',
        'project.phase_outdated',
        'project.sandboxing',
        'toolchain.swift_version',
        'rotation.due_soon',
        'policy.central_stale',
        'policy.exception_expiring',
        'policy.exception_expired'
      )
    )
  end
end
