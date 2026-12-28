module SecureKeys
  module Domain
    module BinaryAudit
      # Bytes that must not appear in a shipped app: a secret's value in one encoding, a whole AES
      # key, or the analytics salt. The bytes live only in memory, for the length of an audit, and
      # #inspect and #to_s never show them, so a needle can't leak through a log or an error.
      #
      # kind: :plaintext_value, :contiguous_key or :analytics_salt (the finding's type)
      # name: the secret it belongs to (nil for the salt); encoding: :utf8, :utf16le, :base64, :hex
      # or :raw
      Needle = Data.define(:kind, :name, :encoding, :bytes) do
        def initialize(kind:, name:, encoding:, bytes:)
          super(kind:, name:, encoding:, bytes: bytes.b.freeze)
        end

        def inspect
          "#<#{self.class.name} kind=#{kind} name=#{name.inspect} encoding=#{encoding} bytes=[#{bytes.bytesize} bytes]>"
        end
        alias_method :to_s, :inspect

        # Data#to_h would hand out the bytes; nothing outside the search needs them
        def to_h
          { kind:, name:, encoding:, length: bytes.bytesize }
        end
      end
    end
  end
end
