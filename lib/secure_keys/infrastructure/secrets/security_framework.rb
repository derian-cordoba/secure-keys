require 'fiddle'
require 'time'
require_relative '../../domain/secrets/secret_name'

module SecureKeys
  module Infrastructure
    module Secrets
      # Generic-password access to the Keychain through Security.framework, called with Fiddle.
      #
      # It replaces the osx_keychain gem, which compiled a C extension at runtime with RubyInline:
      # that needed a compiler, printed deprecation warnings on first use, and broke when two Ruby
      # installs shared its cache. Fiddle ships with Ruby and compiles nothing. Values go to and
      # come from the framework directly, never through a process argument list.
      #
      # These are the same SecKeychain calls osx_keychain made (reads search the default keychain
      # list; writes go to the default keychain, normally the login keychain).
      class SecurityFramework
        SECURITY = '/System/Library/Frameworks/Security.framework/Security'.freeze
        CORE_FOUNDATION = '/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation'.freeze

        NO_ERROR = 0
        ITEM_NOT_FOUND = -25_300 # errSecItemNotFound

        VOIDP = Fiddle::TYPE_VOIDP
        INT = Fiddle::TYPE_INT

        # kSecModDateItemAttr ('mdat'): when the item last changed, as "YYYYMMDDhhmmssZ"
        MODIFICATION_DATE = 0x6d646174
        # SecKeychainAttribute { UInt32 tag; UInt32 length; void *data } and
        # SecKeychainAttributeList { UInt32 count; SecKeychainAttribute *attr }, on 64-bit
        ATTRIBUTE = 'LLQ'.freeze
        ATTRIBUTE_SIZE = 16

        # @return [String, nil] the value, or nil when there is no such item
        def read(service:, account:)
          length = Fiddle::Pointer.malloc(Fiddle::SIZEOF_INT, Fiddle::RUBY_FREE)
          data = Fiddle::Pointer.malloc(Fiddle::SIZEOF_VOIDP, Fiddle::RUBY_FREE)
          status = find(service:, account:, length:, data:, item: nil)
          return if status == ITEM_NOT_FOUND

          check!(status, "read '#{service}' from")
          pointer = Fiddle::Pointer.new(data[0, Fiddle::SIZEOF_VOIDP].unpack1('J'))
          value = pointer[0, length[0, Fiddle::SIZEOF_INT].unpack1('L')]
          function(:SecKeychainItemFreeContent, [VOIDP, VOIDP]).call(nil, pointer)
          value.force_encoding(Encoding::UTF_8)
        end

        # Never asks for the value, so it can't trigger a Keychain access prompt for it
        def exist?(service:, account:)
          with_item(service:, account:) { |_item| true } || false
        end

        # When the item's value (or another attribute) last changed. Reads only that attribute, never
        # the value, so it can't trigger a Keychain access prompt.
        # @return [Time, nil] nil when there is no such item
        def modified_at(service:, account:)
          with_item(service:, account:) do |item|
            attribute = Fiddle::Pointer.malloc(ATTRIBUTE_SIZE, Fiddle::RUBY_FREE)
            attribute[0, ATTRIBUTE_SIZE] = [MODIFICATION_DATE, 0, 0].pack(ATTRIBUTE)
            list = Fiddle::Pointer.malloc(ATTRIBUTE_SIZE, Fiddle::RUBY_FREE)
            list[0, ATTRIBUTE_SIZE] = [1, 0, attribute.to_i].pack(ATTRIBUTE)

            check!(function(:SecKeychainItemCopyContent, [VOIDP, VOIDP, VOIDP, VOIDP, VOIDP], INT).call(item, nil, list, nil, nil), "read when '#{service}' changed in")
            _, length, data = attribute[0, ATTRIBUTE_SIZE].unpack(ATTRIBUTE)
            text = data.zero? ? '' : Fiddle::Pointer.new(data)[0, length].delete("\0")
            function(:SecKeychainItemFreeContent, [VOIDP, VOIDP]).call(list, nil)
            parse_date(text)
          end
        end

        # Updates the item when it exists, otherwise adds it
        def write(service:, account:, value:)
          bytes = value.to_s.b
          updated = with_item(service:, account:) do |item|
            status = function(:SecKeychainItemModifyAttributesAndData, [VOIDP, VOIDP, INT, VOIDP], INT)
                     .call(item, nil, bytes.bytesize, bytes)
            check!(status, "write '#{service}' to")
            true
          end
          return if updated

          status = function(:SecKeychainAddGenericPassword, [VOIDP, INT, VOIDP, INT, VOIDP, INT, VOIDP, VOIDP], INT)
                   .call(nil, service.bytesize, service, account.bytesize, account, bytes.bytesize, bytes, nil)
          check!(status, "write '#{service}' to")
        end

        # @return [Boolean] false when there was nothing to delete
        def delete(service:, account:)
          with_item(service:, account:) do |item|
            check!(function(:SecKeychainItemDelete, [VOIDP], INT).call(item), "delete '#{service}' from")
            true
          end || false
        end

        private

        # Yields the item reference, released afterwards; returns nil when there is no item
        def with_item(service:, account:)
          reference = Fiddle::Pointer.malloc(Fiddle::SIZEOF_VOIDP, Fiddle::RUBY_FREE)
          status = find(service:, account:, length: nil, data: nil, item: reference)
          return if status == ITEM_NOT_FOUND

          check!(status, "look up '#{service}' in")
          item = Fiddle::Pointer.new(reference[0, Fiddle::SIZEOF_VOIDP].unpack1('J'))
          begin
            yield item
          ensure
            function(:CFRelease, [VOIDP], Fiddle::TYPE_VOID, library: CORE_FOUNDATION).call(item)
          end
        end

        def find(service:, account:, length:, data:, item:)
          function(:SecKeychainFindGenericPassword, [VOIDP, INT, VOIDP, INT, VOIDP, VOIDP, VOIDP, VOIDP], INT)
            .call(nil, service.bytesize, service, account.bytesize, account, length, data, item)
        end

        # "20261223172535Z", in UTC
        def parse_date(text)
          Time.strptime("#{text.delete_suffix('Z')} UTC", '%Y%m%d%H%M%S %Z')
        rescue ArgumentError
          nil
        end

        def check!(status, action)
          return if status == NO_ERROR

          raise Domain::SecretUnavailable, "Couldn't #{action} the Keychain (OSStatus #{status})"
        end

        def function(name, arguments, result = INT, library: SECURITY)
          @functions ||= {}
          @functions[name] ||= Fiddle::Function.new(handle(library)[name.to_s], arguments, result)
        end

        def handle(library)
          @handles ||= {}
          @handles[library] ||= Fiddle.dlopen(library)
        rescue Fiddle::DLError
          raise Domain::SecretUnavailable, 'The Keychain is only available on macOS'
        end
      end
    end
  end
end
