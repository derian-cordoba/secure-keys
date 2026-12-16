module SecureKeys
  module Domain
    # Port implemented by any adapter that can resolve a named secret.
    module SecretSource
      def fetch(key:)
        raise NotImplementedError, "#{self.class} must implement #fetch(key:)"
      end
    end
  end
end
