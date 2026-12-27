require 'secure_keys/application/diagnose'
require 'secure_keys/domain/analytics/settings'
require 'secure_keys/domain/secret_policy/validate_secret'
require 'secure_keys/infrastructure/configuration/min_length'
require 'secure_keys/infrastructure/diagnostics/project_inspector'
require 'secure_keys/infrastructure/diagnostics/toolchain_inspector'
require 'secure_keys/infrastructure/generation/source_renderer'

describe(SecureKeys::Application::Diagnose) do
  let(:values) { { 'secure-keys' => 'apiKey,mapsKey', 'apiKey' => 'api-value', 'mapsKey' => 'maps-value' } }
  let(:source) { double('source') }
  let(:inspector) { SecureKeys::Domain::SecretPolicy::ValidateSecret.new(minimum_lengths: SecureKeys::Infrastructure::Configuration::MIN_LENGTHS, entropy_threshold: 3.0) }
  let(:diagnose) { described_class.new(source:, inspector:, name_validator: SecureKeys::Infrastructure::Generation::SourceRenderer.new) }

  before(:each) do
    allow(source).to(receive(:fetch)) { |key:| values[key] }
    allow(source).to(receive(:locate)) do |name:|
      found = values.key?(name)
      SecureKeys::Domain::SecretLocation.new(found:, where: found ? "Keychain (service #{name})" : nil, tried: found ? [] : [name, name.upcase])
    end
  end

  def request(ci_mode: false, names: nil, server_only: [], allow_production: false, environment: nil, backend: nil)
    SecureKeys::Application::DiagnoseRequest.new(
      environment:,
      backend: backend || (ci_mode ? 'environment' : 'keychain'),
      identifier: 'secure-keys',
      delimiter: ',',
      names:,
      server_only:,
      allow_production:
    )
  end

  def statuses(checks)
    checks.to_h { |check| [check.label, check.status] }
  end

  # MARK: secrets

  describe('#secrets') do
    it('should pass every secret that resolves, and never report a value') do
      checks = diagnose.secrets(request: request)

      expect(statuses(checks)).to(eq('apiKey' => :pass, 'mapsKey' => :pass, 'No live production credentials' => :pass))
      expect(checks.map(&:to_h).to_s).not_to(include('api-value', 'maps-value'))
    end

    it('should fail a missing Keychain secret with a fix naming the secret and where to add it') do
      values.delete('mapsKey')

      check = diagnose.secrets(request: request(environment: 'development')).find { |item| item.label == 'mapsKey' }

      expect(check.status).to(eq(:fail))
      expect(check.fix.to_h).to(eq(kind: :add_keychain_secret, details: { environment: 'development', identifier: 'secure-keys', name: 'mapsKey' }))
    end

    it('should list the variables tried for a missing CI secret') do
      values.delete('mapsKey')

      check = diagnose.secrets(request: request(ci_mode: true)).find { |item| item.label == 'mapsKey' }

      expect(check.detail).to(eq('missing (tried mapsKey, MAPSKEY)'))
      expect(check.fix.to_h).to(eq(kind: :export_variable, details: { variable: 'MAPSKEY' }))
    end

    it('should report why a command could not read a secret, with a fix to run it by hand') do
      values.delete('mapsKey')
      allow(source).to(receive(:locate).with(name: 'mapsKey')) do
        SecureKeys::Domain::SecretLocation.new(found: false, where: nil, tried: ["Reading 'mapsKey' with op failed (exit 1: not signed in)"])
      end

      check = diagnose.secrets(request: request(backend: 'command', names: %w[apiKey mapsKey], environment: 'production'))
                      .find { |item| item.label == 'mapsKey' }

      expect(check.status).to(eq(:fail))
      expect(check.detail).to(eq("Reading 'mapsKey' with op failed (exit 1: not signed in)"))
      expect(check.fix.to_h).to(eq(kind: :check_secret_command, details: { environment: 'production' }))
    end

    it('should point a missing 1Password field at the item, not at a command') do
      values.delete('mapsKey')

      check = diagnose.secrets(request: request(backend: '1password', names: %w[apiKey mapsKey], environment: 'production'))
                      .find { |item| item.label == 'mapsKey' }

      expect(check.status).to(eq(:fail))
      expect(check.fix.to_h).to(eq(kind: :check_onepassword_item, details: { environment: 'production' }))
    end

    it('should check a command secret named like the identifier, which holds no name list there') do
      values['secure-keys'] = 'a-real-value'

      checks = diagnose.secrets(request: request(backend: 'command', names: %w[secure-keys apiKey]))

      expect(statuses(checks)).to(include('secure-keys' => :pass, 'apiKey' => :pass))
      expect(checks.map(&:detail).compact).not_to(include(a_string_including('is the identifier')))
    end

    it('should fail when there is no name list') do
      values.delete('secure-keys')

      checks = diagnose.secrets(request: request)

      expect(checks.map(&:label)).to(eq(['Name list']))
      expect(checks.first.fix.to_h).to(eq(kind: :add_keychain_secret, details: { environment: nil, identifier: 'secure-keys', name: nil }))
    end

    it('should fail when the name list cannot be read') do
      allow(source).to(receive(:fetch).with(key: 'secure-keys').and_raise(SecureKeys::Domain::SecretUnavailable, 'locked'))

      expect(diagnose.secrets(request: request).map { |check| [check.label, check.status, check.detail] })
        .to(eq([['Name list', :fail, 'locked']]))
    end

    it('should use the names from .secure-keys.yml instead of the name list') do
      checks = diagnose.secrets(request: request(names: ['apiKey']))

      expect(checks.map(&:label)).to(include('apiKey'))
      expect(checks.map(&:label)).not_to(include('mapsKey'))
    end

    it('should fail names that are not valid Swift identifiers') do
      values['secure-keys'] = '1password,apiKey'

      expect(statuses(diagnose.secrets(request: request))).to(include('Secret names' => :fail))
    end

    it('should flag the identifier listed as a secret name instead of passing it') do
      values['secure-keys'] = 'secure-keys,apiKey'

      check = diagnose.secrets(request: request).find { |item| item.label == 'secure-keys' }

      expect(check.status).to(eq(:fail))
      expect(check.fix.to_h).to(eq(kind: :recreate_name_list, details: { environment: nil, identifier: 'secure-keys' }))
      expect(source).not_to(have_received(:locate).with(name: 'secure-keys'))
    end

    it('should fail server_only names in the list') do
      checks = diagnose.secrets(request: request(server_only: ['mapsKey']))

      expect(statuses(checks)).to(include('Server-only keys would be embedded' => :fail))
    end

    it('should fail live production credentials, and only warn with allow_production') do
      values['mapsKey'] = "sk_live_#{'a' * 24}"

      failed = diagnose.secrets(request: request).find { |check| check.group == 'Policy' }
      warned = diagnose.secrets(request: request(allow_production: true)).find { |check| check.group == 'Policy' }

      expect([failed.status, failed.detail]).to(eq([:fail, 'mapsKey (Stripe Secret Key)']))
      expect(warned.status).to(eq(:warn))
      expect([failed, warned].map(&:to_h).to_s).not_to(include('sk_live_'))
    end
  end

  # MARK: rotation

  describe('#rotation') do
    let(:now) { Time.utc(2026, 12, 24) }

    def status(name, days, max: 90 * 86_400)
      SecureKeys::Domain::Rotation::Schedule.new(default: max).assess(name:, changed_at: days && (now - (days * 86_400)), now:)
    end

    def rotation(statuses, backend: 'keychain', unknown_fails: false)
      diagnose.rotation(statuses:, request: request(environment: 'production', backend:), unknown_fails:)
    end

    it('should pass, warn ahead and fail overdue secrets, with the way to rotate them') do
      checks = rotation([status('apiKey', 30), status('mapsKey', 80), status('sentryDsn', 100)])

      expect(checks.map { |check| [check.group, check.status, check.label, check.detail] }).to(
        eq(
          [
            ['Rotation', :pass, 'apiKey', 'changed 30 days ago (2026-11-24), rotate within 60 days'],
            ['Rotation', :warn, 'mapsKey', 'due in 10 days: changed 80 days ago (2026-10-05), max 90 days'],
            ['Rotation', :fail, 'sentryDsn', 'overdue by 10 days: changed 100 days ago (2026-09-15), max 90 days']
          ]
        )
      )
      expect(checks.last.fix.to_h).to(eq(kind: :rotate_secret, details: { name: 'sentryDsn', environment: 'production' }))
    end

    it('should skip a secret whose store keeps no date, unless the policy requires one') do
      skipped = rotation([status('apiKey', nil)], backend: 'environment').first
      failed = rotation([status('apiKey', nil)], backend: 'environment', unknown_fails: true).first

      expect([skipped.status, skipped.detail]).to(eq([:skip, 'age unknown: environment variables keep no change date']))
      expect([failed.status, failed.fix.kind]).to(eq(%i[fail policy_rotation_unknown]))
    end

    it('should say a secret changed today, and one with no limit') do
      expect(rotation([status('apiKey', 0)]).first.detail).to(eq('changed just now (2026-12-24 00:00 UTC), rotate within 90 days'))
      expect(rotation([status('apiKey', 75.0 / 86_400, max: 60)]).first.detail).to(eq('overdue by 15 seconds: changed 1 minute 15 seconds ago (2026-12-23 23:58 UTC), max 1 minute'))
      unlimited = SecureKeys::Domain::Rotation::Schedule.new(keys: { 'other' => 30 }).assess(name: 'apiKey', changed_at: now - 86_400, now:)
      expect(rotation([unlimited]).first.detail).to(eq('changed 1 day ago (2026-12-23) (no max age)'))
    end

    it('should read each age through the source, for the names of the request') do
      allow(source).to(receive(:changed_at).and_return(now))
      statuses = diagnose.rotation_statuses(request: request(names: %w[apiKey]), schedule: SecureKeys::Domain::Rotation::Schedule.new(default: 90))

      expect(statuses.map(&:name)).to(eq(['apiKey']))
    end
  end

  # MARK: project

  describe('#project') do
    let(:facts) do
      {
        name: 'App', phase_position: 0, phase_before: nil, output: '.secure-keys/Generated/SecureKeys.swift',
        output_compiled: true, output_ignored: true, command: 'secure-keys', sandboxed_configurations: [], environments: {}
      }
    end

    def project(keychain: true, defined_environments: nil, policy: nil, base_policy_inputs: [], **overrides)
      target = SecureKeys::Infrastructure::Diagnostics::TargetFacts.new(**facts, **overrides)
      diagnose.project(targets: [target], project: 'App.xcodeproj', defined_environments:, keychain:, policy:, base_policy_inputs:)
    end

    def organization_policy(generation = {})
      SecureKeys::Domain::Policy::OrganizationPolicy.parse(data: { 'version' => 1, 'generation' => generation }, origin: 'policy.yml')
    end

    it('should pass a correctly installed target') do
      expect(project.map(&:status).uniq).to(eq([:pass]))
      expect(project.first.group).to(eq('Project (App.xcodeproj, target App)'))
    end

    it('should fail when no target has the phase') do
      checks = diagnose.project(targets: [], project: 'App.xcodeproj', defined_environments: nil, keychain: true)

      expect(checks.map { |check| [check.status, check.label] }).to(eq([[:fail, 'No target has the secure-keys build phase']]))
    end

    it('should fail a named target without the phase') do
      checks = project(phase_position: nil, output: nil, output_compiled: false, output_ignored: nil)

      expect(checks.map(&:label)).to(eq(['The secure-keys build phase is not installed']))
    end

    it('should fail a phase that runs after another one, or a file missing from Compile Sources') do
      checks = statuses(project(phase_position: 2, phase_before: 'Compile Sources', output_compiled: false))

      expect(checks).to(
        include(
          "Build phase runs after 'Compile Sources'" => :fail,
          '.secure-keys/Generated/SecureKeys.swift is not in Compile Sources' => :fail
        )
      )
    end

    it('should fail an output that is not git-ignored, and skip outside git') do
      expect(statuses(project(output: 'Gen/S.swift', output_ignored: false))).to(include('Gen/S.swift is not git-ignored' => :fail))
      expect(project(output_ignored: nil).map(&:status)).to(include(:skip))
    end

    it('should ask to install a phase again when it still has the PATH line from 3.4 and earlier') do
      check = project(legacy_path: true).find { |each| each.status == :warn }

      expect(check.label).to(eq('The build phase puts Ruby version managers after /usr/bin'))
      expect(check.fix.to_h).to(eq(kind: :install_build_phase, details: { target: 'App' }))
    end

    it('should warn about script sandboxing only for the Keychain') do
      expect(project(sandboxed_configurations: %w[Debug]).map(&:status)).to(include(:warn))
      expect(project(sandboxed_configurations: %w[Debug], keychain: false).map(&:status)).not_to(include(:warn))
    end

    it('should not suggest turning the sandbox off when the organization policy requires it') do
      checks = project(sandboxed_configurations: %w[Debug Release], inputs: ['.secure-keys-policy.yml'], policy: organization_policy('script_sandboxing' => 'required'))
      check = checks.find { |each| each.label.start_with?('User script sandboxing') }

      expect([check.status, check.label, check.detail, check.fix]).to(eq([:pass, 'User script sandboxing is on (Debug, Release)', 'the organization policy requires it', nil]))
    end

    it('should fail a sandboxed phase that does not list the organization policy, which the build could not read') do
      policy = organization_policy
      missing = project(sandboxed_configurations: %w[Debug], inputs: ['.secure-keys.yml'], policy:).find { |check| check.status == :fail }

      expect(missing.label).to(eq("The build phase doesn't list .secure-keys-policy.yml as an input"))
      expect(missing.fix.to_h).to(eq(kind: :install_build_phase, details: { target: 'App' }))
      expect(project(sandboxed_configurations: %w[Debug], inputs: ['.secure-keys-policy.yml'], policy:).map(&:status)).not_to(include(:fail))
      expect(project(sandboxed_configurations: [], policy:).map(&:status)).not_to(include(:fail))
      expect(project(sandboxed_configurations: %w[Debug]).map(&:status)).not_to(include(:fail))
    end

    it('should fail a sandboxed phase that does not list the copy of the central policy the file extends') do
      base = %w[.secure-keys/policy/base.yml .secure-keys/policy/lock.json]
      missing = project(sandboxed_configurations: %w[Debug], inputs: ['.secure-keys-policy.yml'], policy: organization_policy, base_policy_inputs: base).find { |check| check.status == :fail }

      expect(missing.label).to(eq("The build phase doesn't list .secure-keys/policy/base.yml and .secure-keys/policy/lock.json as inputs"))
      expect(project(sandboxed_configurations: %w[Debug], inputs: ['.secure-keys-policy.yml', *base], policy: organization_policy, base_policy_inputs: base).map(&:status)).not_to(include(:fail))
    end

    it('should check SECURE_KEYS_ENV against the environments in .secure-keys.yml') do
      environments = { 'Debug' => 'development', 'Release' => 'prod' }

      passed = project(environments:, defined_environments: %w[development prod])
      failed = project(environments:, defined_environments: %w[development production]).find { |check| check.status == :fail }

      expect(statuses(passed)).to(include('SECURE_KEYS_ENV: Debug=development, Release=prod' => :pass))
      expect(failed.detail).to(eq('Release=prod'))
    end
  end

  # MARK: toolchain

  describe('#toolchain') do
    def candidate(path, ruby)
      SecureKeys::Infrastructure::Diagnostics::CommandCandidate.new(path:, ruby:)
    end

    # By default, the phase's and the shell's copies, with a Ruby only running them would tell
    def resolution(phase_path: nil, shell_path: nil, candidates: nil, **)
      candidates ||= [phase_path, shell_path].compact.uniq.map { |path| candidate(path, nil) }
      SecureKeys::Infrastructure::Diagnostics::CommandResolution.new(program: 'secure-keys', phase_path:, shell_path:, candidates:, **)
    end

    it('should pass a command the phase can run and a recent Swift') do
      checks = diagnose.toolchain(resolution: resolution(phase_path: '/opt/homebrew/bin/secure-keys'), swift_version: '6.1')

      expect(checks.map(&:status)).to(eq(%i[pass pass]))
    end

    it('should fail a command only the shell can find, and one nobody can') do
      shell_only = diagnose.toolchain(resolution: resolution(shell_path: '/Users/me/bin/secure-keys'), swift_version: nil).first
      missing = diagnose.toolchain(resolution: resolution, swift_version: nil).first

      expect(shell_only.status).to(eq(:fail))
      expect(shell_only.fix.to_h).to(eq(kind: :set_phase_command, details: { example: '/Users/me/bin/secure-keys' }))
      expect(missing.label).to(eq('secure-keys was not found'))
    end

    it("should fail a command the phase runs on the system's Ruby, and suggest a copy that runs on a supported one") do
      bundler = resolution(
        phase_path: '/usr/bin/bundle',
        shell_path: '/Users/me/.rbenv/versions/3.3.6/bin/bundle',
        arguments: %w[exec secure-keys],
        candidates: [
          candidate('/usr/bin/bundle', '2.6.10'),
          candidate('/Users/me/.rbenv/shims/bundle', nil),
          candidate('/Users/me/.rbenv/versions/3.3.6/bin/bundle', '2.6.10')
        ]
      )

      check = diagnose.toolchain(resolution: bundler, swift_version: nil).first

      expect([check.status, check.detail]).to(eq([:fail, '/usr/bin/bundle']))
      expect(check.label).to(eq("secure-keys on the build phase's PATH runs Ruby 2.6.10; secure-keys needs 3.3+"))
      expect(check.fix.to_h).to(eq(kind: :set_phase_command, details: { example: '/Users/me/.rbenv/shims/bundle exec secure-keys' }))
    end

    it('should suggest no path when every other copy runs an old Ruby in the phase too') do
      old = resolution(
        phase_path: '/usr/bin/bundle',
        candidates: [candidate('/usr/bin/bundle', '2.6.10'), candidate('/usr/local/bin/bundle', '3.2.4')]
      )

      expect(diagnose.toolchain(resolution: old, swift_version: nil).first.fix.to_h).to(eq(kind: :set_phase_command, details: { example: nil }))
    end

    it("should not suggest a shell's copy that runs an old Ruby in the phase") do
      shell_only = resolution(shell_path: '/Users/me/bin/secure-keys', candidates: [candidate('/Users/me/bin/secure-keys', '2.6.10')])

      expect(diagnose.toolchain(resolution: shell_only, swift_version: nil).first.fix.details).to(eq(example: nil))
    end

    it('should pass a supported Ruby, and a command whose Ruby is unknown, such as an rbenv shim') do
      supported = resolution(phase_path: '/opt/homebrew/bin/secure-keys', candidates: [candidate('/opt/homebrew/bin/secure-keys', '3.3.6')])
      unknown = resolution(phase_path: '/Users/me/.rbenv/shims/secure-keys')

      expect(diagnose.toolchain(resolution: supported, swift_version: nil).first.status).to(eq(:pass))
      expect(diagnose.toolchain(resolution: unknown, swift_version: nil).first.status).to(eq(:pass))
    end

    it('should warn on Swift before 6.1 and skip when Swift is missing') do
      expect(diagnose.toolchain(resolution: resolution, swift_version: '6.0.3').last.status).to(eq(:warn))
      expect(diagnose.toolchain(resolution: resolution, swift_version: nil).last.status).to(eq(:skip))
    end
  end

  # MARK: env file

  describe('#env_file') do
    def loaded(path, mode)
      Struct.new(:path, :mode).new(path, mode)
    end

    it('should pass an explicit file, warn about a skipped ./.env and say nothing otherwise') do
      expect(diagnose.env_file(loaded: loaded('ci.env', :explicit)).map(&:status)).to(eq([:pass]))
      skipped = diagnose.env_file(loaded: loaded('.env', :skipped)).first
      expect([skipped.status, skipped.fix.to_h]).to(eq([:warn, { kind: :load_env_file, details: { path: '.env' } }]))
      expect(diagnose.env_file(loaded: loaded(nil, :none))).to(be_empty)
      expect(diagnose.env_file(loaded: nil)).to(be_empty)
    end
  end

  # MARK: analytics

  describe('#analytics') do
    def settings(enabled:)
      SecureKeys::Domain::Analytics::Settings.new(enabled:)
    end

    it('should say nothing when analytics is off') do
      expect(diagnose.analytics(settings: settings(enabled: false), salt_source: nil, ci_mode: false)).to(be_empty)
    end

    it('should pass with a salt, and point a missing one at init locally or at the variable in CI') do
      expect(diagnose.analytics(settings: settings(enabled: true), salt_source: :keychain, ci_mode: false).map(&:status)).to(eq(%i[pass pass]))

      local = diagnose.analytics(settings: settings(enabled: true), salt_source: nil, ci_mode: false).last
      ci = diagnose.analytics(settings: settings(enabled: true), salt_source: nil, ci_mode: true).last
      expect([local.status, local.fix.kind, ci.fix.kind]).to(eq(%i[fail create_analytics_salt export_analytics_salt]))
    end
  end
end
