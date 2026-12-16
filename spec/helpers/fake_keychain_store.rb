# In-memory stand-in for SecureKeys::Infrastructure::Secrets::SecurityFramework, keyed by [service, account].
class FakeKeychainStore
  attr_reader :items

  def initialize(items = {})
    @items = items
  end

  def read(service:, account:)
    items[[service, account]]
  end

  def exist?(service:, account:)
    items.key?([service, account])
  end

  def write(service:, account:, value:)
    items[[service, account]] = value
  end

  def delete(service:, account:)
    !items.delete([service, account]).nil?
  end
end
