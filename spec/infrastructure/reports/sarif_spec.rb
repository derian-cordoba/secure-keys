require 'secure_keys/infrastructure/reports/sarif'

describe(SecureKeys::Infrastructure::Reports::Sarif) do
  let(:rule) { { 'id' => 'secrets.missing' } }
  let(:result) { { 'ruleId' => 'secrets.missing' } }

  it('should wrap rules and results in one SARIF 2.1.0 run of secure-keys') do
    document = described_class.new.document(rules: [rule], results: [result])

    expect(document).to(
      eq(
        '$schema' => described_class::SCHEMA,
        'version' => '2.1.0',
        'runs' => [
          {
            'tool' => { 'driver' => { 'name' => 'secure-keys', 'version' => SecureKeys::VERSION, 'informationUri' => SecureKeys::HOMEPAGE_URI, 'rules' => [rule] } },
            'results' => [result]
          }
        ]
      )
    )
  end

  it('should give the run its category only when there is one') do
    document = described_class.new.document(rules: [], results: [], automation_id: 'secure-keys/doctor/production/')

    expect(document['runs'].first['automationDetails']).to(eq('id' => 'secure-keys/doctor/production/'))
  end

  it('should locate a result by line, and by column when there is one') do
    sarif = described_class.new

    expect(sarif.location(uri: '.secure-keys.yml', line: 4)).to(eq('physicalLocation' => { 'artifactLocation' => { 'uri' => '.secure-keys.yml' }, 'region' => { 'startLine' => 4 } }))
    expect(sarif.location(uri: 'A.swift', line: 3, column: 14)['physicalLocation']['region']).to(eq('startLine' => 3, 'startColumn' => 14))
  end
end
