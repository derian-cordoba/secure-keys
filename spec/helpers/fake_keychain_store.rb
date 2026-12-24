# In-memory stand-in for SecureKeys::Infrastructure::Secrets::SecurityFramework, keyed by [service, account].
class FakeKeychainStore
  attr_reader :items

  # @param clock [#call] the time each write records, read back by #modified_at
  def initialize(items = {}, clock: -> { Time.now })
    @items = items
    @clock = clock
    @dates = {}
  end

  def read(service:, account:)
    items[[service, account]]
  end

  def exist?(service:, account:)
    items.key?([service, account])
  end

  def write(service:, account:, value:)
    @dates[[service, account]] = @clock.call
    items[[service, account]] = value
  end

  def delete(service:, account:)
    @dates.delete([service, account])
    !items.delete([service, account]).nil?
  end

  # When the item was written, nil for one given to #initialize or missing
  def modified_at(service:, account:)
    @dates[[service, account]]
  end
end
