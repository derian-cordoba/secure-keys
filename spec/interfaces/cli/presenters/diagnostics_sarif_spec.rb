require 'json'
require 'stringio'
require 'secure_keys/domain/diagnostics/check'
require 'secure_keys/interfaces/cli/diagnostic_locations'
require 'secure_keys/interfaces/cli/presenters/diagnostics_sarif'

describe(SecureKeys::CLI::Presenters::DiagnosticsSarif) do
  def check(**)
    SecureKeys::Domain::Diagnostics::Check.new(**)
  end

  def fix(kind, **details)
    SecureKeys::Domain::Diagnostics::Fix.new(kind:, details:)
  end

  let(:missing) { check(group: 'Secrets', status: :fail, label: 'mapsKey', detail: 'missing', fix: fix(:add_keychain_secret, name: 'mapsKey'), id: 'secrets.missing', subject: 'mapsKey') }
  let(:sandboxing) { check(group: 'Project', status: :warn, label: 'Script sandboxing is on', id: 'project.sandboxing', subject: 'App') }
  let(:waived) do
    check(
      group: 'Organization policy',
      status: :warn,
      label: 'secrets',
      detail: 'waived by SEC-1234 (payments, until 2027-03-31) for stripeSecretKey (Moving the charge call to the backend)',
      fix: fix(:policy_exception, ticket: 'SEC-1234', expires: '2027-03-31', rule: 'secrets.forbidden'),
      id: 'policy.secrets.forbidden'
    )
  end
  let(:checks) do
    [
      check(group: 'Secrets', status: :pass, label: 'apiKey', detail: 'Keychain'),
      missing,
      sandboxing,
      waived,
      check(group: 'Toolchain', status: :skip, label: 'Swift not found; skipped the version check')
    ]
  end
  let(:locations) { ->(check:) { SecureKeys::CLI::DiagnosticLocations::Location.new(uri: "apps/ios/#{check.group}.yml", line: 3) } }

  def render(checks: self.checks, environment: 'production')
    out = StringIO.new
    report = SecureKeys::Domain::Diagnostics::Report.new(checks:)
    described_class.new(out:).render(context: { environment: }, report:, locations:)
    JSON.parse(out.string)
  end

  def results(**)
    render(**)['runs'].first['results']
  end

  it('should give one result per warning or failure, never one for a pass or a skip') do
    expect(results.map { |result| result.values_at('ruleId', 'level') }).to(
      eq([%w[secure-keys/doctor/secrets.missing error], %w[secure-keys/doctor/project.sandboxing warning], %w[secure-keys/doctor/policy.secrets.forbidden error]])
    )
  end

  it('should list each rule once, sorted, with its description, level and help page') do
    rules = render['runs'].first['tool']['driver']['rules']

    expect(rules.map { |rule| rule['id'] }).to(eq(%w[secure-keys/doctor/policy.secrets.forbidden secure-keys/doctor/project.sandboxing secure-keys/doctor/secrets.missing]))
    expect(rules.last).to(
      eq(
        'id' => 'secure-keys/doctor/secrets.missing',
        'name' => 'secrets.missing',
        'shortDescription' => { 'text' => "A secret the source doesn't have" },
        'helpUri' => 'https://derian-cordoba.github.io/secure-keys/reference.html#doctor',
        'defaultConfiguration' => { 'level' => 'error' }
      )
    )
    expect(rules.first['shortDescription']['text']).to(eq('Breaks the organization policy rule secrets.forbidden'))
  end

  it('should say what the text report says: the label, the detail and the fix') do
    expect(results.first['message']['text']).to(eq('mapsKey: missing. Fix: secure-keys keys add mapsKey'))
    expect(results[1]['message']['text']).to(eq('Script sandboxing is on'))
  end

  it('should point each result at its location') do
    expect(results.first['locations']).to(eq([{ 'physicalLocation' => { 'artifactLocation' => { 'uri' => 'apps/ios/Secrets.yml' }, 'region' => { 'startLine' => 3 } } }]))
  end

  it('should report a waived violation as a suppressed error carrying the exception') do
    expect(results.last['suppressions']).to(eq([{ 'kind' => 'external', 'status' => 'accepted', 'justification' => waived.detail }]))
    expect(results.first(2).map { |result| result.key?('suppressions') }).to(eq([false, false]))
  end

  it('should fingerprint the id and the subject, not the detail, which changes between runs') do
    later = check(**missing.to_h, detail: 'missing since yesterday')
    other = check(**missing.to_h, subject: 'apiKey', label: 'apiKey')
    fingerprints = [missing, later, other].map { |problem| results(checks: [problem]).first['partialFingerprints'] }

    expect(fingerprints.first.keys).to(eq(['secureKeys/doctor/v1']))
    expect(fingerprints.first).to(eq(fingerprints[1]))
    expect(fingerprints.first).not_to(eq(fingerprints.last))
  end

  it('should keep each environment in its own category, so one never closes another one\'s alerts') do
    expect(render['runs'].first['automationDetails']).to(eq('id' => 'secure-keys/doctor/production/'))
    expect(render(environment: nil)['runs'].first['automationDetails']).to(eq('id' => 'secure-keys/doctor/default/'))
  end

  it('should be a SARIF 2.1.0 log, empty when nothing is wrong') do
    document = render(checks: checks.first(1))

    expect(document.slice('$schema', 'version')).to(eq('$schema' => 'https://json.schemastore.org/sarif-2.1.0.json', 'version' => '2.1.0'))
    expect(document['runs'].first.values_at('results', 'tool')).to(eq([[], { 'driver' => { 'name' => 'secure-keys', 'version' => SecureKeys::VERSION, 'informationUri' => SecureKeys::HOMEPAGE_URI, 'rules' => [] } }]))
  end
end
