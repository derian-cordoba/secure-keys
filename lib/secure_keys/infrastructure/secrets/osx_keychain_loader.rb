require 'digest'
require 'fileutils'
require 'rbconfig'
require_relative '../../domain/secrets/secret_name'

module SecureKeys
  module Infrastructure
    # Loads osx_keychain, whose C extension RubyInline compiles on first use.
    #
    # RubyInline caches the compiled bundle in ~/.ruby_inline/ruby-<ABI>, so every Ruby with the
    # same ABI shares it: rbenv's 3.3.6 and Homebrew's ruby@3.3 (which the Homebrew formula runs)
    # both use ruby-3.3.0. A bundle built by one is linked to that Ruby's libruby and fails to load
    # in the other ("linked to incompatible libruby"). Each Ruby install gets its own cache root
    # instead, unless INLINEDIR is already set.
    class OSXKeychainLoader
      # @param loader [#call] requires osx_keychain and returns a new OSXKeychain
      def initialize(variables: ENV, home: Dir.home, ruby: RbConfig.ruby, loader: nil)
        @variables = variables
        @home = home
        @ruby = ruby
        @loader = loader || lambda {
          require 'osx_keychain'
          OSXKeychain.new
        }
      end

      # @return [OSXKeychain]
      # @raise [Domain::SecretUnavailable] when the extension can't be built or loaded
      def load
        @variables['INLINEDIR'] = inline_root if @variables['INLINEDIR'].to_s.empty?
        @loader.call
      rescue LoadError, StandardError => e
        raise Domain::SecretUnavailable,
              "Couldn't load the Keychain extension (#{e.class}: #{e.message.lines.first.to_s.strip}). " \
              "Delete #{@variables['INLINEDIR']}/.ruby_inline and try again; it is rebuilt on the next run"
      end

      # ~/.ruby_inline/secure-keys/<ruby version>-<hash of the ruby executable path>
      def inline_root
        key = "#{RUBY_VERSION}-#{Digest::SHA256.hexdigest(@ruby.to_s)[0, 12]}"
        path = File.join(@home, '.ruby_inline', 'secure-keys', key)
        # RubyInline refuses a world-writable root
        FileUtils.mkdir_p(path, mode: 0o700)
        path
      end
    end
  end
end
