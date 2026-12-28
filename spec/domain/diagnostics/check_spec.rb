require 'secure_keys/domain/diagnostics/check'

describe(SecureKeys::Domain::Diagnostics::Check) do
  it('should need an id for a warning or a failure, which reports track problems by') do
    expect { described_class.new(group: 'Secrets', status: :fail, label: 'mapsKey') }.to(raise_error(ArgumentError, 'A fail check needs an id: mapsKey'))
    expect { described_class.new(group: 'Toolchain', status: :warn, label: 'Swift 6.0') }.to(raise_error(ArgumentError, 'A warn check needs an id: Swift 6.0'))
  end

  it('should need no id for a pass or a skip') do
    expect(described_class.new(group: 'Secrets', status: :pass, label: 'apiKey')).to(have_attributes(id: nil, subject: nil))
    expect(described_class.new(group: 'Toolchain', status: :skip, label: 'Swift not found')).to(have_attributes(id: nil, subject: nil))
  end

  it('should keep the id and the subject') do
    check = described_class.new(group: 'Secrets', status: :fail, label: 'mapsKey', id: 'secrets.missing', subject: 'mapsKey')

    expect(check).to(have_attributes(id: 'secrets.missing', subject: 'mapsKey', failed?: true))
  end

  it('should refuse an unknown status') do
    expect { described_class.new(group: 'Secrets', status: :broken, label: 'apiKey') }.to(raise_error(ArgumentError, 'Unknown check status: broken'))
  end
end
