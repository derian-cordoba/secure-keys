require 'secure_keys/domain/diagnostics/check'
require 'secure_keys/interfaces/cli/diagnostic_locations'

describe(SecureKeys::CLI::DiagnosticLocations) do
  let(:files) do
    {
      '.secure-keys-policy.yml' => ['version: 1', 'secrets:', '  forbidden: ["*SecretKey"]', 'extends:', '  path: org/base.yml', 'exceptions:', '  - rule: secrets.forbidden', '    ticket: SEC-1234'],
      '.secure-keys.yml' => ['environments:', '  development:', '    keys: [apiKey, mapsKey]', 'analytics:', '  enabled: true'],
      'App.xcodeproj/project.pbxproj' => ['// !$*UTF8*$!']
    }
  end

  def locations(prefix: '', policy: '.secure-keys-policy.yml', configuration: '.secure-keys.yml', project: 'App.xcodeproj/project.pbxproj')
    described_class.new(prefix:, policy:, configuration:, project:, read: ->(path) { files[path] })
  end

  def locate(id:, subject: nil, **)
    check = SecureKeys::Domain::Diagnostics::Check.new(group: 'Any', status: :fail, label: 'label', id:, subject:)
    locations(**).call(check:).to_h
  end

  it('should point a broken policy rule at its section of the policy') do
    expect(locate(id: 'policy.secrets.forbidden')).to(eq(uri: '.secure-keys-policy.yml', line: 2))
    expect(locate(id: 'policy.central_stale')).to(eq(uri: '.secure-keys-policy.yml', line: 4))
    expect(locate(id: 'policy.exception_expiring', subject: 'SEC-1234')).to(eq(uri: '.secure-keys-policy.yml', line: 8))
    expect(locate(id: 'policy.file_invalid')).to(eq(uri: '.secure-keys-policy.yml', line: 1))
  end

  it('should point a waived violation at the exception that waives it') do
    fix = SecureKeys::Domain::Diagnostics::Fix.new(kind: :policy_exception, details: { ticket: 'SEC-1234', rule: 'secrets.forbidden' })
    check = SecureKeys::Domain::Diagnostics::Check.new(group: 'Organization policy', status: :warn, label: 'secrets', fix:, id: 'policy.secrets.forbidden')

    expect(locations.call(check:).to_h).to(eq(uri: '.secure-keys-policy.yml', line: 7))
  end

  it('should point a secret at its name in .secure-keys.yml, as a whole word') do
    expect(locate(id: 'secrets.missing', subject: 'mapsKey')).to(eq(uri: '.secure-keys.yml', line: 3))
    expect(locate(id: 'rotation.overdue', subject: 'Key')).to(eq(uri: '.secure-keys.yml', line: 1))
    expect(locate(id: 'configuration.analytics_salt')).to(eq(uri: '.secure-keys.yml', line: 4))
  end

  it('should point the project and the toolchain at the Xcode project') do
    expect(locate(id: 'project.phase_order', subject: 'App')).to(eq(uri: 'App.xcodeproj/project.pbxproj', line: 1))
    expect(locate(id: 'toolchain.command_not_found', subject: 'secure-keys')).to(eq(uri: 'App.xcodeproj/project.pbxproj', line: 1))
  end

  it('should point a skipped .env at that file') do
    expect(locate(id: 'configuration.env_file_skipped', subject: '.env')).to(eq(uri: '.env', line: 1))
  end

  it('should fall back on the files that exist, so every result has one') do
    expect(locate(id: 'secrets.missing', subject: 'apiKey', configuration: nil)).to(eq(uri: 'App.xcodeproj/project.pbxproj', line: 1))
    expect(locate(id: 'project.phase_missing', project: nil)).to(eq(uri: '.secure-keys.yml', line: 1))
    expect(locate(id: 'policy.file_invalid', policy: nil, configuration: nil, project: nil)).to(eq(uri: '.secure-keys.yml', line: 1))
  end

  it('should name files from the repository root') do
    expect(locate(id: 'policy.secrets.forbidden', prefix: 'apps/ios/')).to(eq(uri: 'apps/ios/.secure-keys-policy.yml', line: 2))
    expect(locate(id: 'policy.file_invalid', prefix: 'apps/ios/', policy: '../org/policy.yml')).to(eq(uri: 'apps/org/policy.yml', line: 1))
    expect(locate(id: 'policy.file_invalid', prefix: 'apps/ios/', policy: File.join(Dir.pwd, 'org', 'policy.yml'))).to(eq(uri: 'apps/ios/org/policy.yml', line: 1))
  end
end
