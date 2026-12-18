require 'secure_keys/domain/analytics/settings'

describe(SecureKeys::Domain::Analytics::Settings) do
  def parse(data)
    described_class.from_hash(data)
  end

  it('should be off, Debug-only and first_per_launch by default') do
    expect(parse(nil).to_h).to(eq(enabled: false, configurations: ['Debug'], report: :first_per_launch, sample_rate: 1.0, event_name: 'secure_keys_access'))
    expect(parse({ 'enabled' => true }).configurations).to(eq(['Debug']))
  end

  it('should read every setting, accepting a comma-separated configuration list') do
    settings = parse({ 'enabled' => true, 'configurations' => 'Debug, Staging', 'report' => 'every_read', 'sample_rate' => 0.25, 'event_name' => 'secret_read' })

    expect(settings.to_h).to(eq(enabled: true, configurations: %w[Debug Staging], report: :every_read, sample_rate: 0.25, event_name: 'secret_read'))
  end

  it('should give an inactive hook to configurations that are not listed, and none when off') do
    expect(parse({ 'enabled' => true }).hook(configuration: 'Debug').active).to(be(true))
    expect(parse({ 'enabled' => true }).hook(configuration: 'Release').active).to(be(false))
    expect(parse({ 'enabled' => false }).hook(configuration: 'Debug')).to(be_nil)
  end

  it('should include the hook only for listed configurations when enabled') do
    expect(parse({ 'enabled' => true }).active_for?('Debug')).to(be(true))
    expect(parse({ 'enabled' => true }).active_for?('Release')).to(be(false))
    expect(parse({ 'enabled' => false }).active_for?('Debug')).to(be(false))
  end

  it('should refuse values it cannot use, naming the setting') do
    {
      'not a mapping' => /must be a mapping/,
      { 'enabled' => 'yes' } => /analytics.enabled .* true or false/,
      { 'configurations' => [] } => /analytics.configurations/,
      { 'report' => 'often' } => /first_per_launch or every_read/,
      { 'sample_rate' => 1.5 } => /from 0 to 1/,
      { 'event_name' => 'secure-keys access' } => /event_name .* start with a letter/,
      { 'event_name' => "a#{'b' * 40}" } => /at most 40/,
      { 'endpoint' => 'https://example.com' } => /Unknown analytics setting .*: endpoint/,
    }.each do |data, message|
      expect { parse(data) }.to(raise_error(SecureKeys::Domain::Environments::ConfigurationError, message), data.inspect)
    end
  end
end
