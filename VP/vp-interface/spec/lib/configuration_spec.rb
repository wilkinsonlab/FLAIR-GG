# frozen_string_literal: false

require_relative '../spec_helper'

# VPConfig.new runs at boot (ApplicationController), so a failing active-site
# call would stop the VP from starting. The Lean FDP Index has no
# /index/entries/all route: the VP must boot against it all the same.
RSpec.describe VPConfig do
  let(:api) { "#{ENV['FDPINDEX']}/index/entries/all" }

  it 'keeps the ACTIVE sites from a reference-implementation index' do
    body = [
      { clientUrl: 'https://a.example/', state: 'ACTIVE' },
      { clientUrl: 'https://b.example/', state: 'INACTIVE' }
    ].to_json
    stub_request(:get, api).to_return(status: 200, body: body, headers: { 'Content-Type' => 'application/json' })

    expect(described_class.new.get_active_sites(api: api)).to eq(['https://a.example/'])
  end

  it 'boots with an empty site list when the index has no such route (Lean FDP Index: 404)' do
    stub_request(:get, api).to_return(status: 404, body: 'Not Found')

    expect { described_class.new }.not_to raise_error
    expect(VPConfig::FDPSITES).to eq([])
  end

  it 'boots with an empty site list when the index answers with something other than JSON' do
    stub_request(:get, api).to_return(status: 200, body: '<html>nope</html>')

    expect(described_class.new.get_active_sites(api: api)).to eq([])
  end
end
