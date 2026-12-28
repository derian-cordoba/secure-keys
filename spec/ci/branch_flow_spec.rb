require 'fileutils'
require 'open3'
require 'tmpdir'

# script/check-promotion and script/sync-branches, run with bash in a small repository with a bare
# origin (develop, staging, main and the tag v1.2.0), and a fake `gh` that records what it was asked.
describe('The branch flow scripts') do
  let(:root) { Dir.mktmpdir('secure_keys_branch_flow_spec') }
  let(:work) { File.join(root, 'work') }
  let(:origin) { File.join(root, 'origin.git') }
  let(:bin) { File.join(root, 'bin') }
  let(:log) { File.join(root, 'gh.log') }
  let(:scripts) { File.expand_path('../../script', __dir__) }
  let(:env) { { 'PATH' => "#{bin}:#{ENV.fetch('PATH')}", 'GH_LOG' => log, 'GITHUB_REPOSITORY' => 'acme/app' } }

  before do
    FileUtils.mkdir_p([work, bin])
    git(root, 'init', '--quiet', '--bare', origin)
    git(work, 'init', '--quiet', '--initial-branch', 'main')
    git(work, 'config', 'user.email', 'spec@example.com')
    git(work, 'config', 'user.name', 'Spec')
    git(work, 'remote', 'add', 'origin', origin)
    write('lib/version.rb' => version_file('1.2.0'), 'CHANGELOG.md' => "## 1.2.0\n", 'README.md' => "App\n", 'docs/index.html' => "<p>\n")
    commit('1.2.0')
    git(work, 'tag', 'v1.2.0')
    git(work, 'push', '--quiet', 'origin', 'main', 'main:staging', 'main:develop', 'v1.2.0')
    fake_gh
  end

  after { FileUtils.rm_rf(root) }

  def git(dir, *args)
    output, status = Open3.capture2e('git', *args, chdir: dir)
    raise "git #{args.join(' ')}: #{output}" unless status.success?

    output
  end

  def write(files)
    files.each do |path, content|
      FileUtils.mkdir_p(File.dirname(File.join(work, path)))
      File.write(File.join(work, path), content)
    end
  end

  def version_file(version)
    "module App\n  VERSION = '#{version}'.freeze\nend\n"
  end

  def commit(message)
    git(work, 'add', '--all')
    git(work, 'commit', '--quiet', '--allow-empty', '-m', message)
  end

  # branch <name> from <base> with <files>, pushed
  def branch(name, from:, files: {})
    git(work, 'fetch', '--quiet', 'origin')
    git(work, 'checkout', '--quiet', '-B', name, "origin/#{from}")
    write(files)
    commit(name)
    git(work, 'push', '--quiet', '--force', 'origin', "#{name}:#{name}")
  end

  def release_files(version)
    { 'lib/version.rb' => version_file(version), 'CHANGELOG.md' => "## #{version}\n\n## 1.2.0\n" }
  end

  def fake_gh(draft_tree: nil)
    File.write(File.join(bin, 'gh'), <<~SH)
      #!/bin/sh
      echo "gh $*" >> "$GH_LOG"
      case "$*" in
        'release download'*) #{draft_tree ? %(printf '{\\n  "tree": "%s"\\n}\\n' '#{draft_tree}') : 'exit 1'} ;;
        'pr list'*'number // empty') ;;
        'pr list'*) echo 7 ;;
      esac
      exit 0
    SH
    FileUtils.chmod(0o755, File.join(bin, 'gh'))
  end

  # The pull request's merge commit, as actions/checkout gives it, and the script's verdict
  def check(base, head)
    git(work, 'fetch', '--quiet', 'origin')
    git(work, 'checkout', '--quiet', '-B', 'pr', "origin/#{base}")
    git(work, 'merge', '--quiet', '--no-ff', '--no-edit', "origin/#{head}")
    output, status = Open3.capture2e(env, File.join(scripts, 'check-promotion'), base, head, chdir: work)
    [output, status.exitstatus]
  end

  def sync(*pairs)
    output, status = Open3.capture2e(env, File.join(scripts, 'sync-branches'), *pairs, chdir: work)
    raise output unless status.success?

    output
  end

  def sha(ref)
    git(work, 'fetch', '--quiet', 'origin')
    git(work, 'rev-parse', "origin/#{ref}").strip
  end

  describe('script/check-promotion') do
    it('should let any branch into develop') do
      branch('feat/x', from: 'develop', files: { 'lib/x.rb' => "x\n" })

      expect(check('develop', 'feat/x')).to(eq(["✓ develop takes any branch\n", 0]))
    end

    it('should take a release into staging with its version and CHANGELOG section') do
      branch('release/v1.3.0', from: 'develop', files: release_files('1.3.0'))

      expect(check('staging', 'release/v1.3.0')).to(eq(["✓ release candidate v1.3.0\n", 0]))
    end

    it('should refuse a release whose version or CHANGELOG is wrong, or already released') do
      branch('release/v1.4.0', from: 'develop', files: release_files('1.3.0'))
      expect(check('staging', 'release/v1.4.0').first).to(include('The branch is release/v1.4.0, but lib/version.rb says 1.3.0'))

      branch('release/v1.3.0', from: 'develop', files: { 'lib/version.rb' => version_file('1.3.0') })
      expect(check('staging', 'release/v1.3.0').first).to(include("CHANGELOG.md has no '## 1.3.0' section"))

      branch('release/v1.2.0', from: 'develop')
      expect(check('staging', 'release/v1.2.0').first).to(include('v1.2.0 must be newer than the released 1.2.0'))
    end

    it('should take a fix into staging only when it keeps the version') do
      branch('fix/a', from: 'staging', files: { 'lib/a.rb' => "a\n" })
      expect(check('staging', 'fix/a').last).to(eq(0))

      branch('fix/b', from: 'staging', files: { 'lib/version.rb' => version_file('1.2.5') })
      expect(check('staging', 'fix/b').first).to(include('A fix to staging keeps the version (1.2.0); it is 1.2.5 here'))
    end

    it('should send any other branch back to develop') do
      branch('feat/x', from: 'develop', files: { 'lib/x.rb' => "x\n" })

      expect(check('staging', 'feat/x')).to(eq(["::error::Only release/vX.Y.Z (cut from develop), fix/* or sync/main-to-staging merge into staging, not feat/x.\n", 1]))
      expect(check('main', 'feat/x').first).to(include('Only staging, hotfix/vX.Y.Z or docs/* merge into main, not feat/x. Open this pull request against develop.'))
    end

    it('should take a hotfix into main only as the next patch, with its CHANGELOG section') do
      branch('hotfix/v1.2.1', from: 'main', files: release_files('1.2.1'))
      expect(check('main', 'hotfix/v1.2.1')).to(eq(["✓ hotfix v1.2.1\n", 0]))

      branch('hotfix/v1.3.0', from: 'main', files: release_files('1.3.0'))
      expect(check('main', 'hotfix/v1.3.0').first).to(include("A hotfix is the next patch of main's version: 1.2.1, not 1.3.0"))
    end

    it('should take a docs branch into main only when it changes docs and Markdown') do
      branch('docs/a', from: 'main', files: { 'docs/index.html' => "<p>new\n", 'README.md' => "New\n" })
      expect(check('main', 'docs/a')).to(eq(["✓ documentation only\n", 0]))

      branch('docs/b', from: 'main', files: { 'lib/version.rb' => "# docs\n#{version_file('1.2.0')}" })
      expect(check('main', 'docs/b').first).to(include('A docs/* branch changes only docs/ and Markdown files, not: lib/version.rb'))
    end

    describe('a promotion from staging to main') do
      it('should refuse a change to the gem without a new version') do
        branch('staging', from: 'main', files: { 'lib/a.rb' => "a\n" })

        expect(check('main', 'staging').first).to(include('This promotion changes lib/a.rb, but not the version (1.2.0)'))
      end

      it('should pass a change that ships nothing, which publishes nothing') do
        branch('staging', from: 'main', files: { 'docs/index.html' => "<p>new\n" })

        expect(check('main', 'staging')).to(eq(["✓ no change to the gem; nothing will be published\n", 0]))
      end

      it('should need the release candidate built from exactly this tree') do
        branch('staging', from: 'main', files: release_files('1.3.0'))
        expect(check('main', 'staging').first).to(include('No release candidate for v1.3.0'))

        fake_gh(draft_tree: '0' * 40)
        expect(check('main', 'staging').first).to(include('The release candidate for v1.3.0 was built from another tree'))

        fake_gh(draft_tree: git(work, 'rev-parse', 'HEAD^{tree}').strip)
        output, status = check('main', 'staging')
        expect(status).to(eq(0), output)
        expect(output).to(include('✓ promotes v1.3.0'))
      end
    end
  end

  describe('script/sync-branches') do
    it('should do nothing when every branch has the others') do
      expect(sync('main:staging', 'main:develop')).to(eq("· main → staging: staging already has main\n· staging → develop: develop already has staging\n"))
      expect(File.exist?(log)).to(be(false))
    end

    it('should fast-forward staging after a promotion, and bring the release into develop with one pull request') do
      branch('develop', from: 'develop', files: { 'lib/feature.rb' => "f\n" })
      branch('release/v1.3.0', from: 'main', files: release_files('1.3.0'))
      git(work, 'checkout', '--quiet', '-B', 'staging', 'origin/staging')
      git(work, 'merge', '--quiet', '--no-ff', '--no-edit', 'origin/release/v1.3.0')
      git(work, 'push', '--quiet', 'origin', 'staging')
      git(work, 'checkout', '--quiet', '-B', 'main', 'origin/main')
      git(work, 'merge', '--quiet', '--no-ff', '--no-edit', 'origin/staging')
      git(work, 'push', '--quiet', 'origin', 'main')

      output = sync('main:staging', 'main:develop')

      expect(output).to(include('main → staging: fast-forwarded staging', 'staging → develop: opened #7'))
      expect(sha('staging')).to(eq(sha('main')))
      expect(sha('sync/staging-to-develop')).to(eq(sha('main')))
      expect(File.read(log)).to(include('gh pr create --base develop --head sync/staging-to-develop', 'gh pr merge 7 --auto --merge'))
    end

    it('should open a pull request into staging when a hotfix reaches main while staging holds a candidate') do
      branch('staging', from: 'staging', files: { 'docs/rc.html' => "rc\n" })
      branch('main', from: 'main', files: { 'docs/hotfix.html' => "fix\n" })

      expect(sync('main:staging')).to(include('main → staging: opened #7'))
      expect(File.read(log)).to(include('gh pr create --base staging --head sync/main-to-staging'))
    end
  end
end
