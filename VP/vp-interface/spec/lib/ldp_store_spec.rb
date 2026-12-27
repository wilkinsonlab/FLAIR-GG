# frozen_string_literal: false

require_relative '../spec_helper'

# LDP_HOST is where the VP writes; LDP_PUBLIC_URL is what every URL it hands out (the download link,
# the IRIs in nanopubs) starts with. Unset, the public address is LDP_HOST, as before.
RSpec.describe Provenance::LdpStore do
  let(:folder) { '/DAV/home/LDP/FLAIR/' }

  context 'with an internal write address and a public one' do
    before do
      stub_const('VPConfig::LDP_HOST', 'http://ldp:8890')
      stub_const('VPConfig::LDP_PUBLIC_URL', 'https://ldp.example.org/')
    end

    it 'writes to LDP_HOST and returns the public URL' do
      put = stub_request(:put, "http://ldp:8890#{folder}abc").to_return(status: 201)
      expect(described_class.put('abc', '{}', 'application/json')).to eq("https://ldp.example.org#{folder}abc")
      expect(put).to have_been_requested
    end

    it "rewrites the LDP's own Location header to the public address" do
      stub_request(:put, "http://ldp:8890#{folder}abc")
        .to_return(status: 201, headers: { 'Location' => "http://ldp:8890#{folder}abc" })
      expect(described_class.put('abc', '{}', 'application/json')).to eq("https://ldp.example.org#{folder}abc")
    end

    it 'leaves a URL on another host alone, even one that starts like the write address' do
      expect(described_class.public_url('http://ldp:88901/x')).to eq('http://ldp:88901/x')
      expect(described_class.public_url('https://elsewhere.org/x')).to eq('https://elsewhere.org/x')
    end

    it 'saves the results under a new key, and gives their public URL' do
      stub_request(:put, %r{\Ahttp://ldp:8890#{folder}[0-9a-f-]{36}\z}).to_return(status: 201)
      expect(process_and_upload_output(results: { 'http://bank.org/q' => 'a,b' }))
        .to match(%r{\Ahttps://ldp\.example\.org#{folder}[0-9a-f-]{36}\z})
    end

    it 'gives no URL when the LDP refuses the results' do
      stub_request(:put, %r{\Ahttp://ldp:8890/}).to_return(status: 500)
      expect(process_and_upload_output(results: { 'x' => 'y' })).to be_nil
    end
  end

  it 'falls back to LDP_HOST when LDP_PUBLIC_URL is not set' do
    expect(VPConfig::LDP_PUBLIC_URL).to eq(VPConfig::LDP_HOST) # spec_helper sets LDP_HOST only
  end

  context 'without LDP_PUBLIC_URL' do
    before do
      stub_const('VPConfig::LDP_HOST', 'https://ldp.example.org')
      stub_const('VPConfig::LDP_PUBLIC_URL', 'https://ldp.example.org')
    end

    it 'writes to and hands out LDP_HOST, as before' do
      stub_request(:put, "https://ldp.example.org#{folder}abc").to_return(status: 201)
      expect(described_class.put('abc', '{}', 'application/json')).to eq("https://ldp.example.org#{folder}abc")
      expect(described_class.url_for('abc.nq')).to eq("https://ldp.example.org#{folder}abc.nq")
    end
  end
end
