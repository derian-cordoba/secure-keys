require 'securerandom'
require 'secure_keys/infrastructure/secrets/security_framework'

# Touches the real login Keychain, so it only runs when asked:
#   SECURE_KEYS_KEYCHAIN_SPECS=1 bundle exec rspec spec/keys/security_framework_spec.rb
describe(SecureKeys::Infrastructure::Secrets::SecurityFramework) do
  let(:framework) { described_class.new }
  let(:service) { "secure-keys-spec-#{SecureRandom.hex(4)}" }
  let(:account) { 'secure-keys-spec' }

  before(:each) do
    skip('set SECURE_KEYS_KEYCHAIN_SPECS=1 to run the real Keychain round trip') unless ENV['SECURE_KEYS_KEYCHAIN_SPECS'] == '1'
  end

  after(:each) do
    framework.delete(service:, account:) if ENV['SECURE_KEYS_KEYCHAIN_SPECS'] == '1'
  end

  it('should add, read, update and delete a generic password') do
    expect([framework.exist?(service:, account:), framework.read(service:, account:)]).to(eq([false, nil]))

    framework.write(service:, account:, value: 'first-välue')
    expect([framework.exist?(service:, account:), framework.read(service:, account:)]).to(eq([true, 'first-välue']))

    framework.write(service:, account:, value: 'second')
    expect(framework.read(service:, account:)).to(eq('second'))

    expect([framework.delete(service:, account:), framework.delete(service:, account:)]).to(eq([true, false]))
  end

  it('should read an item written by the security tool') do
    system('security', 'add-generic-password', '-s', service, '-a', account, '-w', 'from-security', exception: true)

    expect(framework.read(service:, account:)).to(eq('from-security'))
  end

  it('should tell when an item last changed, without its value') do
    expect(framework.modified_at(service:, account:)).to(be_nil)

    before = Time.now - 2
    framework.write(service:, account:, value: 'first')
    changed = framework.modified_at(service:, account:)

    expect(changed).to(be_a(Time))
    expect(changed).to(be_between(before, Time.now + 2))
  end
end
