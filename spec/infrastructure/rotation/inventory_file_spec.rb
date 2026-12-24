require 'json'
require 'tmpdir'
require 'secure_keys/infrastructure/rotation/inventory_file'
require 'secure_keys/domain/rotation/schedule'

describe(SecureKeys::Infrastructure::Rotation::InventoryFile) do
  let(:dir) { Dir.mktmpdir('secure_keys_inventory_spec') }
  let(:path) { File.join(dir, '.secure-keys/inventory.json') }
  let(:now) { Time.utc(2026, 12, 24, 9, 30) }
  let(:statuses) do
    schedule = SecureKeys::Domain::Rotation::Schedule.new(default: 90 * 86_400)
    [
      schedule.assess(name: 'apiKey', changed_at: Time.utc(2026, 9, 1), now:),
      schedule.assess(name: 'mapsKey', changed_at: nil, now:)
    ]
  end

  after(:each) do
    FileUtils.rm_rf(dir)
  end

  def inventory(env = {})
    described_class.new(path:, env:, clock: -> { now })
  end

  it('should record the build and each secret\'s age, never a value, privately and git-ignored') do
    env = { 'CONFIGURATION' => 'Release', 'PRODUCT_BUNDLE_IDENTIFIER' => 'com.acme.App', 'MARKETING_VERSION' => '2.4.0', 'CURRENT_PROJECT_VERSION' => '311' }

    expect(inventory(env).write(statuses:, environment: 'production', backend: 'aws')).to(eq(:written))

    expect(JSON.parse(File.read(path))).to(
      eq(
        'schema_version' => 1,
        'generated_at' => '2026-12-24T09:30:00Z',
        'secure_keys' => SecureKeys::VERSION,
        'environment' => 'production',
        'source' => 'aws',
        'configuration' => 'Release',
        'app' => { 'bundle_id' => 'com.acme.App', 'version' => '2.4.0', 'build' => '311' },
        'secrets' => [
          { 'name' => 'apiKey', 'changed_at' => '2026-09-01T00:00:00Z', 'age_seconds' => (114 * 86_400) + 34_200, 'max_age_seconds' => 90 * 86_400, 'status' => 'overdue' },
          { 'name' => 'mapsKey', 'changed_at' => nil, 'age_seconds' => nil, 'max_age_seconds' => 90 * 86_400, 'status' => 'unknown' }
        ]
      )
    )
    expect(File.stat(path).mode & 0o777).to(eq(0o600))
    expect(File.read(File.join(dir, '.secure-keys/.gitignore'))).to(eq("*\n"))
  end

  it('should skip the file in a sandboxed build whose phase does not declare it, and write it when it does') do
    sandboxed = { 'ENABLE_USER_SCRIPT_SANDBOXING' => 'YES', 'SCRIPT_OUTPUT_FILE_COUNT' => '1', 'SCRIPT_OUTPUT_FILE_0' => File.join(dir, 'Generated.swift') }

    expect(inventory(sandboxed).write(statuses:, environment: nil, backend: 'keychain')).to(eq(:blocked))
    expect(File.exist?(path)).to(be(false))

    declared = sandboxed.merge('SCRIPT_OUTPUT_FILE_COUNT' => '2', 'SCRIPT_OUTPUT_FILE_1' => path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(File.join(dir, '.secure-keys/.gitignore'), "*\n")
    expect(inventory(declared).write(statuses:, environment: nil, backend: 'keychain')).to(eq(:written))
  end
end
