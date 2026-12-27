require_relative '../command'
require_relative '../../../infrastructure/policy/policy_cache'
require_relative '../../../infrastructure/policy/policy_file'
require_relative '../presenters/policy_document'
require_relative '../presenters/policy_json'
require_relative '../presenters/policy_report'

module SecureKeys
  module CLI
    module Commands
      # `secure-keys policy pull|show`: keep a local copy of the central policy the repository's
      # .secure-keys-policy.yml extends (builds read only that copy, never the network), and print
      # the policy in effect, with where each part comes from and the state of each exception.
      class Policy < Command
        FORMATS = %w[text json].freeze
        NO_POLICY = "There is no organization policy here (#{Infrastructure::Policy::PolicyFile::DEFAULT_PATH}, --policy or SECURE_KEYS_POLICY)".freeze

        def call(argv)
          option_parser, options = parser('Usage: secure-keys policy <pull|show> [--options]') { |parser, values| define(parser, values) }
          parse!(option_parser, options, argv)
          return help(option_parser) if options.given?(:help)

          case (subcommand = argv.shift)
          when 'pull' then pull(options)
          when 'show' then show(options)
          when nil then help(option_parser)
          else raise UsageError, "Unknown policy subcommand: '#{subcommand}'"
          end
        end

        private

        def pull(options)
          reference = central_reference(policy_file: container.policy_file(path: options[:policy]))
          result = container.pull_central_policy(path: options[:policy], env: @context.env).call(reference:)
          unless result.pulled?
            logger.message(message: "The organization policy extends #{reference.path}, which is read from there: there is nothing to pull")
            return 0
          end

          pinned = reference.pinned? ? ', matching extends.sha256' : ''
          logger.success(message: "Pulled the organization policy from #{reference.label} into #{Infrastructure::Policy::PolicyCache::BASE_PATH} (sha256 #{result.lock.sha256}#{pinned})")
          0
        end

        def show(options)
          policy = container.policy_file(path: options[:policy]).load
          raise UsageError, NO_POLICY if policy.nil?

          lock = policy.base&.remote? ? container.policy_cache.lock : nil
          document = Presenters::PolicyDocument.build(policy:, lock:)
          presenter = options[:format] == 'json' ? Presenters::PolicyJson : Presenters::PolicyReport
          presenter.new(out:).render(document:)
          0
        end

        # The central policy the repository's own file extends
        # @return [Domain::Policy::BaseReference]
        def central_reference(policy_file:)
          local = policy_file.local_policy
          raise UsageError, NO_POLICY if local.nil?
          raise UsageError, "#{local.origin} doesn't extend a central policy (extends:)" if local.base.nil?

          local.base
        end

        def define(parser, values)
          parser.separator('pull: download the central policy .secure-keys-policy.yml extends (extends: url:) into')
          parser.separator("      #{Infrastructure::Policy::PolicyCache::BASE_PATH}, which builds read. Run it in CI before the build,")
          parser.separator('      and locally when doctor says the copy is old.')
          parser.separator('show: print the policy in effect, where it comes from, and each exception with its state.')
          parser.separator('')
          parser.on('-h', '--help', 'Show help for the policy command') { values[:help] = true }
          parser.on('--policy PATH', String, 'Organization policy (default: $SECURE_KEYS_POLICY, else .secure-keys-policy.yml)') do |value|
            values[:policy] = value
          end
          parser.on('--format FORMAT', FORMATS, 'show: text or json (default: text)') { |value| values[:format] = value }

          parser.separator('')
          parser.separator('Examples:')
          parser.separator("\tsecure-keys policy pull")
          parser.separator("\tsecure-keys policy show --format json")
        end
      end
    end
  end
end
