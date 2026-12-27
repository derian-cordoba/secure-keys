require 'secure_keys/interfaces/ruby_api/scanner'

describe(SecureKeys::Infrastructure::Scanning::GitSource) do
  let(:source) { described_class.new }
  let(:token) { "ghp_#{'a' * 36}" }

  def stub_diff(diff, staged_only: true)
    allow_any_instance_of(SecureKeys::Infrastructure::ProcessRunner).to(
      receive(:capture).with(argv: described_class.argv(staged_only:)).and_return(diff)
    )
  end

  def additions(staged_only: true)
    lines = []
    source.each_line(staged_only:) { |file_path:, line_number:, line:, **| lines << [file_path, line_number, line] }
    lines
  end

  # MARK: argv

  it('should pin the diff format so user git config cannot change it') do
    argv = described_class.argv(staged_only: true)

    expect(argv).to(include('--no-color', '--no-ext-diff', '--src-prefix=a/', '--dst-prefix=b/', 'core.quotePath=false'))
    expect(argv.last).to(eq('--cached'))
    expect(described_class.argv(staged_only: false)).not_to(include('--cached'))
  end

  # MARK: parsing

  it('should count the files with added lines, not the lines of the diff') do
    # given
    stub_diff(<<~DIFF)
      diff --git a/App/A.swift b/App/A.swift
      --- a/App/A.swift
      +++ b/App/A.swift
      @@ -1,2 +1,3 @@
       let a = 1
      +let b = 2
      +let c = 3
      diff --git a/App/B.swift b/App/B.swift
      --- a/App/B.swift
      +++ b/App/B.swift
      @@ -0,0 +1 @@
      +let d = 4
      diff --git a/App/Old.swift b/App/Old.swift
      deleted file mode 100644
      --- a/App/Old.swift
      +++ /dev/null
      @@ -1 +0,0 @@
      -let e = 5
    DIFF

    # when
    count = source.each_line(staged_only: true) { |**| nil }

    # then
    expect(count).to(eq(2))
  end

  it('should not mistake an added line starting with "++ " for a file header') do
    # given
    stub_diff(<<~DIFF)
      diff --git a/lib/config.rb b/lib/config.rb
      --- a/lib/config.rb
      +++ b/lib/config.rb
      @@ -0,0 +1,2 @@
      +++ counter
      +token = '#{token}'
    DIFF

    # then
    expect(additions).to(
      eq(
        [
          ['lib/config.rb', 1, "++ counter\n"],
          ['lib/config.rb', 2, "token = '#{token}'\n"]
        ]
      )
    )
  end

  it('should track line numbers across context lines and multiple hunks') do
    # given
    stub_diff(<<~DIFF)
      diff --git a/a.rb b/a.rb
      --- a/a.rb
      +++ b/a.rb
      @@ -1,2 +1,3 @@
       first
      +second
       third
      @@ -20,1 +21,2 @@
      -removed
      +replacement
    DIFF

    # then
    expect(additions.map { |_, number, line| [number, line.chomp] }).to(eq([[2, 'second'], [21, 'replacement']]))
  end

  it('should attribute additions to the right file when a diff spans several files') do
    # given
    stub_diff(<<~DIFF)
      diff --git a/one.rb b/one.rb
      --- a/one.rb
      +++ b/one.rb
      @@ -0,0 +1 @@
      +one
      diff --git a/two.rb b/two.rb
      new file mode 100644
      --- /dev/null
      +++ b/two.rb
      @@ -0,0 +1 @@
      +two
    DIFF

    # then
    expect(additions.map(&:first)).to(eq(['one.rb', 'two.rb']))
  end

  it('should ignore deleted files') do
    # given
    stub_diff(<<~DIFF)
      diff --git a/gone.rb b/gone.rb
      deleted file mode 100644
      --- a/gone.rb
      +++ /dev/null
      @@ -1 +0,0 @@
      -token = '#{token}'
    DIFF

    # then
    expect(additions).to(be_empty)
  end

  it('should ignore binary file notices') do
    # given
    stub_diff(<<~DIFF)
      diff --git a/icon.png b/icon.png
      new file mode 100644
      Binary files /dev/null and b/icon.png differ
    DIFF

    # then
    expect(additions).to(be_empty)
  end

  it('should strip the trailing tab git adds after paths containing spaces') do
    # given
    stub_diff("diff --git a/my file.rb b/my file.rb\n--- a/my file.rb\t\n+++ b/my file.rb\t\n@@ -0,0 +1 @@\n+x = 1\n")

    # then
    expect(additions.first.first).to(eq('my file.rb'))
  end

  it('should unquote paths that git wraps in double quotes') do
    # given
    stub_diff(%(diff --git "a/say \\"hi\\".rb" "b/say \\"hi\\".rb"\n--- "a/say \\"hi\\".rb"\n+++ "b/say \\"hi\\".rb"\n@@ -0,0 +1 @@\n+x = 1\n))

    # then
    expect(additions.first.first).to(eq('say "hi".rb'))
  end

  it('should not report "\\ No newline at end of file" markers') do
    # given
    stub_diff(<<~DIFF)
      diff --git a/a.rb b/a.rb
      --- a/a.rb
      +++ b/a.rb
      @@ -0,0 +1 @@
      +last line
      \\ No newline at end of file
    DIFF

    # then
    expect(additions.map(&:last)).to(eq(["last line\n"]))
  end
end
