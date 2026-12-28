require 'pathname'
require_relative '../../application/diagnose'
require_relative '../../infrastructure/environments/yaml_repository'

module SecureKeys
  module CLI
    # Where a person would fix each problem `doctor` reports, for SARIF, where GitHub shows no
    # result without a file: the policy for the Organization policy group, .secure-keys.yml for
    # secrets and rotation, the Xcode project for the project and the toolchain, and the skipped
    # .env file. The line is the section or the name the problem is about, when the file has it,
    # else 1. Paths are named from the repository's root.
    class DiagnosticLocations
      Location = Data.define(:uri, :line)

      Diagnostics = Application::Diagnostics

      FIRST_LINE = 1
      POLICY = Diagnostics::PolicyChecks::RULE_PREFIX
      # The groups a person fixes in .secure-keys.yml
      CONFIGURATION_GROUPS = %w[secrets. rotation. configuration.].freeze
      # The ids whose subject is a name the file spells out: a secret, a ticket
      NAMED = %w[secrets. rotation. policy.exception_].freeze
      # A waived violation: the exception that waives it, in the repository's file
      WAIVED = :policy_exception
      # The ids whose section of the YAML file is known, by key
      SECTIONS = {
        Diagnostics::ConfigurationChecks::ANALYTICS_SALT => 'analytics',
        Diagnostics::CentralPolicyChecks::STALE => 'extends'
      }.freeze

      # @param prefix [String] where the current folder sits in the repository ("" at its root)
      # @param policy [String, nil] the organization policy, when there is one
      # @param configuration [String, nil] .secure-keys.yml, when it exists
      # @param project [String, nil] the Xcode project's file (project.pbxproj or project.xcproj)
      # @param read [#call] a file's lines, or nil when it can't be read
      def initialize(prefix:, policy:, configuration:, project:, read: ->(path) { File.readlines(path, chomp: true) if File.file?(path) })
        @prefix = prefix
        @policy = policy
        @configuration = configuration
        @project = project
        @read = read
        @lines = {}
      end

      # @param check [Domain::Diagnostics::Check] a warning or a failure, which has an id
      # @return [Location]
      def call(check:)
        path = file(check:) || fallback
        Location.new(uri: uri(path), line: line(path:, check:))
      end

      private

      def file(check:)
        id = check.id
        return check.subject if id == Diagnostics::ConfigurationChecks::ENV_FILE_SKIPPED && check.subject
        return @policy || @configuration if id.start_with?(POLICY)
        return @configuration || @project if id.start_with?(*CONFIGURATION_GROUPS)

        @project || @configuration
      end

      def fallback
        @configuration || @policy || @project || Infrastructure::Environments::YamlRepository::CONFIG_FILE
      end

      def line(path:, check:)
        pattern = pattern(check:)
        return FIRST_LINE unless pattern

        lines = @lines.fetch(path) { @lines[path] = @read.call(path) || [] }
        index = lines.index { |text| text.match?(pattern) }
        index ? index + 1 : FIRST_LINE
      end

      # The exception that waives a violation, the key of the section a broken policy rule belongs
      # to (policy.secrets.forbidden: secrets), or the subject's name as a word
      def pattern(check:)
        id = check.id
        return /\A\s*-?\s*rule:\s*#{Regexp.escape(check.fix.details[:rule].to_s)}\s*\z/ if check.fix&.kind == WAIVED

        section = SECTIONS.fetch(id) { rule_section(id:) }
        return /\A#{Regexp.escape(section)}:/ if section
        return /(?<![\w-])#{Regexp.escape(check.subject)}(?![\w-])/ if check.subject && id.start_with?(*NAMED)

        nil
      end

      def rule_section(id:)
        return unless id.start_with?(POLICY)

        rule = id.delete_prefix(POLICY)
        rule.split('.').first if rule.include?('.')
      end

      # Relative to the repository's root, with ../ and ./ resolved
      def uri(path)
        relative = Pathname.new(path)
        relative = relative.relative_path_from(Pathname.pwd) if relative.absolute?
        Pathname.new(@prefix).join(relative).cleanpath.to_s
      end
    end
  end
end
