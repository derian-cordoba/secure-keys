require 'json'
require 'stringio'
require 'secure_keys/domain/diagnostics/check'
require 'secure_keys/interfaces/cli/presenters/diagnostics_json'

describe(SecureKeys::CLI::Presenters::DiagnosticsJson) do
  def check(**)
    SecureKeys::Domain::Diagnostics::Check.new(**)
  end

  def fix(kind, **details)
    SecureKeys::Domain::Diagnostics::Fix.new(kind:, details:)
  end

  let(:report) do
    SecureKeys::Domain::Diagnostics::Report.new(
      checks: [
        check(group: 'Secrets', status: :pass, label: 'apiKey', detail: 'Keychain', fix: fix(:add_keychain_secret, name: 'apiKey')),
        check(group: 'Secrets', status: :fail, label: 'mapsKey', detail: 'missing', fix: fix(:add_keychain_secret, name: 'mapsKey'), id: 'secrets.missing', subject: 'mapsKey'),
        check(group: 'Project', status: :warn, label: 'Script sandboxing is on', id: 'project.sandboxing', subject: 'App'),
        check(group: 'Toolchain', status: :skip, label: 'Swift not found; skipped the version check')
      ]
    )
  end
  let(:context) { { environment: 'development', source: 'keychain', identifier: 'my-app', label: nil, ci: false } }

  def render
    out = StringIO.new
    described_class.new(out:).render(context:, report:)
    JSON.parse(out.string)
  end

  it('should describe the tool, what was checked and the result') do
    json = render

    expect(json.slice('schema_version', 'tool', 'ok', 'summary')).to(
      eq(
        'schema_version' => 1,
        'tool' => { 'name' => 'secure-keys', 'version' => SecureKeys::VERSION },
        'ok' => false,
        'summary' => { 'passed' => 1, 'warnings' => 1, 'failures' => 1, 'skipped' => 1 }
      )
    )
    expect(json['context']).to(eq('environment' => 'development', 'source' => 'keychain', 'identifier' => 'my-app', 'label' => nil, 'ci' => false))
  end

  it('should list every check in order, with a fix as data and as text only when it is not a pass') do
    checks = render['checks']

    expect(checks.map { |check| check.values_at('group', 'status', 'label') }).to(
      eq([%w[Secrets pass apiKey], %w[Secrets fail mapsKey], ['Project', 'warn', 'Script sandboxing is on'], ['Toolchain', 'skip', 'Swift not found; skipped the version check']])
    )
    expect(checks.first['fix']).to(be_nil)
    expect(checks[1]['fix']).to(eq('kind' => 'add_keychain_secret', 'details' => { 'name' => 'mapsKey' }, 'text' => 'secure-keys keys add mapsKey'))
    expect(checks.map(&:keys).uniq).to(eq([%w[group status label detail fix id subject]]))
  end

  it('should give each problem its stable id and subject, and none to a pass') do
    checks = render['checks']

    expect(checks.map { |check| check.values_at('id', 'subject') }).to(eq([[nil, nil], %w[secrets.missing mapsKey], %w[project.sandboxing App], [nil, nil]]))
  end

  it('should be ok when nothing failed, warnings included') do
    passing = SecureKeys::Domain::Diagnostics::Report.new(checks: report.checks.reject(&:failed?))
    out = StringIO.new
    described_class.new(out:).render(context:, report: passing)

    expect(JSON.parse(out.string)['ok']).to(be(true))
  end
end
