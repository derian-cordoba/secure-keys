require 'secure_keys/interfaces/cli/presenters/fixes'
require 'secure_keys/domain/diagnostics/check'

describe(SecureKeys::CLI::Presenters::Fixes) do
  def text(kind, **details)
    described_class.text(SecureKeys::Domain::Diagnostics::Fix.new(kind:, details:))
  end

  it('should repeat the scope doctor looked at in the keys add command') do
    expect(text(:add_keychain_secret, name: 'mapsKey', environment: 'development', identifier: 'my-app-dev')).to(eq('secure-keys keys add mapsKey --env development'))
    expect(text(:add_keychain_secret, name: 'mapsKey', environment: nil, identifier: 'custom')).to(eq('secure-keys keys add mapsKey --identifier custom'))
    expect(text(:add_keychain_secret, name: nil, environment: nil, identifier: 'secure-keys')).to(eq('secure-keys keys add <name>'))
  end

  it('should word every fix as before') do
    {
      [:list_ci_secret_names, {}] => 'Set SECURE_KEYS_IDENTIFIER=apiKey,mapsKey or list keys: in .secure-keys.yml',
      [:recreate_name_list, { identifier: 'secure-keys' }] =>
        'Recreate the list: security delete-generic-password -s secure-keys -a secure-keys, then secure-keys keys add each secret',
      [:export_variable, { variable: 'MAPSKEY' }] => 'Export MAPSKEY in the CI job',
      [:install_build_phase, { target: nil }] => 'secure-keys source install --target <YourApp>',
      [:install_build_phase, { target: 'App', moves_first: true }] => 'secure-keys source install --target App (moves it first)',
      [:disable_sandboxing, { target: 'App' }] => 'If the build fails to read secrets: secure-keys source install --target App --disable-script-sandboxing',
      [:define_environments, { config_exists: false }] => 'secure-keys env init, then define them',
      [:set_phase_command, { example: '/Users/me/bin/secure-keys' }] => 'Set the SECURE_KEYS_COMMAND build setting to an absolute path, e.g. /Users/me/bin/secure-keys',
      [:set_phase_command, { example: nil }] =>
        'Set the SECURE_KEYS_COMMAND build setting to an absolute path to a secure-keys that runs on Ruby 3.3+, ' \
        'or install it with Homebrew: brew install derian-cordoba/secure-keys/secure-keys',
      [:create_analytics_salt, {}] => 'secure-keys analytics init',
      [:load_env_file, { path: '.env' }] => 'Pass --env-file .env (or set SECURE_KEYS_ENV_FILE) if its values are meant for secure-keys',
    }.each do |(kind, details), expected|
      expect(text(kind, **details)).to(eq(expected), kind.to_s)
    end
  end

  it('should have text for every fix kind the checks produce') do
    kinds = Dir[File.expand_path('../../../../lib/secure_keys/application/diagnostics/*.rb', __dir__)]
            .flat_map { |file| File.read(file).scan(/kind: :(\w+)/).flatten }.uniq
    kinds << 'open_project_folder'

    kinds.each { |kind| expect { text(kind.to_sym) }.not_to(raise_error, kind) }
  end
end
