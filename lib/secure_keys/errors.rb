module SecureKeys
  # Base of every error secure-keys raises on purpose. The CLI prints only the message (which
  # must never contain a secret value) and exits with #exit_code; anything else is a bug and
  # keeps its stack trace.
  class Error < StandardError
    def exit_code
      1
    end
  end

  # The command line itself is wrong: an unknown option, a missing argument or path
  class UsageError < Error; end
end
