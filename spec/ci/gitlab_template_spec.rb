require 'fileutils'
require 'open3'
require 'tmpdir'
require 'yaml'
require 'version'

# Runs the GitLab template's scripts with bash, against fake `ruby`, `gem` and `bundle` commands that record
# what they were asked, so every path is checked without the network, a runner or macOS.
describe('ci/gitlab/secure-keys.gitlab-ci.yml') do
  let(:template_path) { File.expand_path('../../ci/gitlab/secure-keys.gitlab-ci.yml', __dir__) }
  let(:template) { YAML.safe_load_file(template_path) }
  let(:root) { Dir.mktmpdir('secure_keys_gitlab_spec') }
  let(:bin) { File.join(root, 'bin') }
  let(:project) { File.join(root, 'project') }
  let(:log) { File.join(root, 'calls.log') }

  before do
    FileUtils.mkdir_p([bin, project])
    fake('ruby', <<~SH)
      case "$*" in
        *RUBY_VERSION*'>='*) exit "${FAKE_RUBY_TOO_OLD:-0}" ;;
        *RUBY_VERSION*) printf '2.6.10' ;;
        *find_by_name*) printf '3.5.0' ;;
        *Gem.bindir*) printf '%s' "#{bin}" ;;
      esac
    SH
    fake('gem', %(echo "gem $*" >> "#{log}"))
    fake('bundle', <<~SH)
      echo "bundle $* (gemfile=$BUNDLE_GEMFILE, pwd=$PWD)" >> "#{log}"
      case "$*" in
        'exec secure-keys --version') echo 'secure-keys v3.5.0' ;;
        'exec secure-keys doctor'*) exit "${FAKE_DOCTOR_STATUS:-0}" ;;
      esac
    SH
    fake('secure-keys', %(echo "secure-keys $* (pwd=$PWD)" >> "#{log}"; exit "${FAKE_DOCTOR_STATUS:-0}"))
  end

  after { FileUtils.rm_rf(root) }

  def fake(name, body)
    path = File.join(bin, name)
    File.write(path, "#!/bin/bash\n#{body}")
    File.chmod(0o755, path)
  end

  def calls
    File.exist?(log) ? File.readlines(log, chomp: true) : []
  end

  # Runs a job's before_script (and optionally script) the way GitLab does: one bash, `set -eo pipefail`,
  # with the job's variables, then prints what the job's own script would see.
  def run_job(job, variables: {}, script: false)
    definition = template.fetch(job)
    inherited = definition['extends'] ? template.fetch(definition['extends']) : {}
    lines = Array(inherited['before_script']) + Array(definition['before_script'])
    lines += Array(definition['script']) if script
    body = <<~SH
      set -eo pipefail
      cd "#{project}"
      #{lines.join("\n")}
      echo "COMMAND=${SECURE_KEYS_COMMAND}"
      echo "GEMFILE=${BUNDLE_GEMFILE}"
      echo "CI=${SECURE_KEYS_CI}"
      echo "PWD=${PWD}"
    SH
    environment = inherited.fetch('variables', {}).merge(definition.fetch('variables', {})).merge(variables)
    environment = environment.transform_values(&:to_s).merge('PATH' => "#{bin}:/usr/bin:/bin", 'HOME' => root)
    Open3.capture3(environment, '/bin/bash', '-c', body, unsetenv_others: true)
  end

  # MARK: structure

  it('should only define hidden jobs, so including it adds none') do
    expect(template.keys).to(all(start_with('.')))
    expect(template.keys).to(contain_exactly('.secure-keys', '.secure-keys-scan'))
  end

  it('should default to the current major version of the gem') do
    major = SecureKeys::VERSION.split('.').first

    expect(template.dig('.secure-keys', 'variables', 'SECURE_KEYS_SETUP_VERSION')).to(eq("~> #{major}.0"))
  end

  it('should name only variables that no secure-keys option or secret lookup reads') do
    names = template.values.flat_map { |job| job.fetch('variables', {}).keys }

    expect(names).to(all(start_with('SECURE_KEYS_SETUP_')))
  end

  # MARK: gem mode

  it('should install the gem and export its wrapper as SECURE_KEYS_COMMAND') do
    # when
    out, err, status = run_job('.secure-keys', variables: { 'SECURE_KEYS_SETUP_DOCTOR' => 'false' })

    # then
    expect(status).to(be_success, err)
    expect(calls).to(eq(['gem install secure-keys --version ~> 3.0 --no-document']))
    expect(out).to(include("COMMAND=#{bin}/secure-keys", 'CI=true', "PWD=#{project}"))
    expect(out).to(include('secure-keys 3.5.0 (gem)'))
  end

  it('should install the version requirement it is given') do
    run_job('.secure-keys', variables: { 'SECURE_KEYS_SETUP_DOCTOR' => 'false', 'SECURE_KEYS_SETUP_VERSION' => '3.5.0' })

    expect(calls.first).to(eq('gem install secure-keys --version 3.5.0 --no-document'))
  end

  # MARK: bundler mode

  it('should use Bundler when the Gemfile.lock lists secure-keys, and name the Gemfile') do
    # given
    app = File.join(project, 'App')
    FileUtils.mkdir_p(app)
    File.write(File.join(app, 'Gemfile.lock'), "GEM\n  specs:\n    secure-keys (3.5.0)\n")

    # when
    out, err, status = run_job('.secure-keys', variables: { 'SECURE_KEYS_SETUP_DIRECTORY' => 'App', 'SECURE_KEYS_SETUP_TARGET' => 'MyApp', 'SECURE_KEYS_SETUP_ENVIRONMENT' => 'production' })

    # then
    expect(status).to(be_success, err)
    expect(out).to(include('COMMAND=bundle exec secure-keys', "GEMFILE=#{app}/Gemfile", "PWD=#{project}"))
    expect(calls).to(include("bundle exec secure-keys doctor --target MyApp --env production (gemfile=#{app}/Gemfile, pwd=#{app})"))
    expect(calls.grep(/^gem /)).to(be_empty)
  end

  it('should install the gem when the Gemfile.lock does not list secure-keys') do
    File.write(File.join(project, 'Gemfile.lock'), "GEM\n  specs:\n    fastlane (2.228.0)\n")

    run_job('.secure-keys', variables: { 'SECURE_KEYS_SETUP_DOCTOR' => 'false' })

    expect(calls.first).to(start_with('gem install secure-keys'))
  end

  it('should fail when bundler is forced without a Gemfile.lock') do
    _out, err, status = run_job('.secure-keys', variables: { 'SECURE_KEYS_SETUP_INSTALL' => 'bundler' })

    expect(status).not_to(be_success)
    expect(err).to(include('SECURE_KEYS_SETUP_INSTALL=bundler needs'))
  end

  # MARK: doctor

  it('should run doctor in the project folder by default') do
    run_job('.secure-keys')

    expect(calls.last).to(eq("secure-keys doctor (pwd=#{project})"))
  end

  it('should pull a central policy before doctor when the policy file extends one') do
    File.write(File.join(project, '.secure-keys-policy.yml'), "version: 1\nextends:\n  url: https://security.example.com/base.yml\n")
    run_job('.secure-keys')

    expect(calls.last(2)).to(eq(["secure-keys policy pull (pwd=#{project})", "secure-keys doctor (pwd=#{project})"]))
  end

  it('should not pull without extends, when turned off, or in the scan job') do
    File.write(File.join(project, '.secure-keys-policy.yml'), "version: 1\n")
    run_job('.secure-keys')
    File.write(File.join(project, '.secure-keys-policy.yml'), "version: 1\nextends:\n  path: org/base.yml\n")
    run_job('.secure-keys', variables: { 'SECURE_KEYS_SETUP_POLICY_PULL' => 'false' })
    run_job('.secure-keys-scan')

    expect(calls.grep(/policy pull/)).to(be_empty)
  end

  it('should fail the job when doctor fails') do
    out, _err, status = run_job('.secure-keys', variables: { 'FAKE_DOCTOR_STATUS' => '1' })

    expect(status).not_to(be_success)
    expect(out).not_to(include('COMMAND='))
  end

  # MARK: errors

  it('should fail with a clear message on a Ruby older than 3.3') do
    _out, err, status = run_job('.secure-keys', variables: { 'FAKE_RUBY_TOO_OLD' => '1' })

    expect(status).not_to(be_success)
    expect(err).to(include('Ruby 3.3 or later is needed on the runner, found 2.6.10'))
    expect(calls).to(be_empty)
  end

  it('should reject an unknown install mode') do
    _out, err, status = run_job('.secure-keys', variables: { 'SECURE_KEYS_SETUP_INSTALL' => 'brew' })

    expect(status).not_to(be_success)
    expect(err).to(include("must be auto, bundler or gem, got 'brew'"))
  end

  it('should reject a working directory that does not exist') do
    _out, err, status = run_job('.secure-keys', variables: { 'SECURE_KEYS_SETUP_DIRECTORY' => 'Missing' })

    expect(status).not_to(be_success)
    expect(err).to(include("SECURE_KEYS_SETUP_DIRECTORY 'Missing' is not a folder"))
  end

  # MARK: scan

  it('should run validate scan without doctor and write the report to the project folder') do
    # when
    _out, err, status = run_job('.secure-keys-scan', variables: { 'CI_PROJECT_DIR' => project, 'SECURE_KEYS_SETUP_SCAN_ARGS' => '--excludes Pods,vendor' }, script: true)

    # then
    expect(status).to(be_success, err)
    expect(calls.grep(/doctor/)).to(be_empty)
    expect(calls.last).to(eq("secure-keys validate scan --output #{project}/secure-keys-scan.json --excludes Pods,vendor (pwd=#{project})"))
    expect(template.dig('.secure-keys-scan', 'artifacts', 'paths')).to(eq(['secure-keys-scan.json']))
  end
end
