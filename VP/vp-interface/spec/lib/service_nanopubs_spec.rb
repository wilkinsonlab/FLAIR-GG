# frozen_string_literal: false

require_relative '../spec_helper'

RSpec.describe ServiceNanopubs do
  let(:results_url) { 'http://ldp.test/DAV/home/LDP/FLAIR/0b6e4c1a-1111-2222-3333-444455556666' }
  let(:nq_url) { "#{results_url}.nq" }
  let(:body) { "scientificName,iucnCategory\nExample species 1,VU\n" }
  let(:results) { { 'https://bank1.example/iucn' => body } }
  let(:servicetype) { 'https://w3id.org/flair-gg-app/flair-gg-application-ontology.owl#IUCN_categorization' }
  let(:started) { Time.utc(2026, 12, 19, 10, 0, 0) }
  let(:answered) do
    described_class::Call.new(endpoint: 'https://bank1.example/iucn', http_method: 'GET', request: '{"q":"x"}',
                              started: started, finished: started + 2, status: 200,
                              content_type: 'text/csv', body: body)
  end
  let(:silent) do
    described_class::Call.new(endpoint: 'https://bank2.example/iucn', http_method: 'POST', request: '{"a":1}',
                              started: started, finished: started + 5, status: nil, content_type: nil, body: nil)
  end
  let(:publication) do
    described_class.new(results_url: results_url, results_json: results.to_json, calls: [answered, silent],
                        servicetype: servicetype)
  end
  let(:repo) { RDF::Repository.new << RDF::NQuads::Reader.new(publication.to_nquads) }

  def objects(subject, predicate, graph)
    repo.query({ subject: RDF::URI(subject), predicate: predicate, graph_name: RDF::URI(graph) })
        .map(&:object).map(&:to_s)
  end

  it 'writes one nanopub per provider, each with its four graphs, in <key>.nq' do
    expect(publication.file_name).to eq('0b6e4c1a-1111-2222-3333-444455556666.nq')
    %w[np1 np2].each do |np|
      expect(objects("#{nq_url}##{np}", RDF.type, "#{nq_url}##{np}-Head"))
        .to eq(['http://www.nanopub.org/nschema#Nanopublication'])
    end
    graphs = repo.graph_names.map(&:to_s)
    expect(graphs).to match_array(%w[Head assertion provenance pubinfo].flat_map do |g|
      ["#{nq_url}#np1-#{g}", "#{nq_url}#np2-#{g}"]
    end)
  end

  it 'names the results file and the provider\'s part of it by SHA-256' do
    assertion = "#{nq_url}#np1-assertion"
    expect(objects(results_url, RDF::Vocab::DC.identifier, assertion))
      .to eq(["sha256:#{Digest::SHA256.hexdigest(results.to_json)}"])
    response = "#{nq_url}#np1-response"
    expect(objects(response, RDF::Vocab::DC.identifier, assertion))
      .to eq(["sha256:#{Digest::SHA256.hexdigest(body)}"])
    expect(objects(response, RDF::Vocab::DC.source, assertion)).to eq(['https://bank1.example/iucn'])
    expect(objects(response, RDF::Vocab::DC.format, assertion)).to eq(['text/csv'])
  end

  it 'credits the endpoint and records the request, the service type and the times' do
    provenance = "#{nq_url}#np1-provenance"
    activity = "#{nq_url}#np1-retrieval"
    expect(objects("#{nq_url}#np1-assertion", RDF::Vocab::PROV.wasDerivedFrom, provenance))
      .to eq(['https://bank1.example/iucn'])
    expect(objects(activity, RDF::Vocab::PROV.used, provenance))
      .to include('https://bank1.example/iucn', servicetype, "#{nq_url}#np1-request")
    expect(objects("#{nq_url}#np1-request", RDF.value, provenance)).to eq(['{"q":"x"}'])
    expect(objects(activity, RDF::Vocab::PROV.startedAtTime, provenance)).to eq(['2026-12-19T10:00:00Z'])
    expect(objects('https://bank1.example/iucn', RDF::RDFS.comment, provenance).first)
      .to include("HTTP 200 (text/csv, #{body.bytesize} bytes)")
  end

  it 'says so when a provider did not answer' do
    expect(objects(results_url, RDF::RDFS.comment, "#{nq_url}#np2-assertion").first)
      .to eq('https://bank2.example/iucn did not answer; the results file has no value for it.')
    expect(objects('https://bank2.example/iucn', RDF::RDFS.comment, "#{nq_url}#np2-provenance"))
      .to eq(['DataService did not answer'])
  end

  it 'points to the DataService record in the FDP Index this VP uses, not a fixed one' do
    stub_const('VPConfig::FDPINDEX', 'https://index.simpathic.services')
    rights = objects("#{nq_url}#np1", RDF::Vocab::DC.rights, "#{nq_url}#np1-pubinfo")
    expect(rights).to eq(["The provider's response keeps the provider's own licence " \
                          '(see its DataService record in the FDP Index at https://index.simpathic.services).'])
    expect(repo.statements.map { |st| st.object.to_s }.grep(/FLAIR-GG (FDP Index|DataService)/)).to be_empty
  end

  it 'names the VP and its version in the pubinfo' do
    pubinfo = "#{nq_url}#np1-pubinfo"
    expect(objects("#{nq_url}#np1", RDF::Vocab::DC.creator, pubinfo)).to eq(['urn:flair-gg:vp:flair-gg-vp-server'])
    expect(objects('urn:flair-gg:vp:flair-gg-vp-server', RDF::Vocab::DC.hasVersion, pubinfo))
      .to eq([File.read(File.expand_path('../../VERSION', __dir__)).strip])
  end

  describe '.record' do
    it 'times the call and reads a lambda request after it' do
      params = { 'q' => "a\nb" }
      response = instance_double('RestClient::Response', body: 'ok', code: 200,
                                                         headers: { content_type: 'text/plain' })
      result, call = described_class.record(endpoint: 'http://ep', method: 'GET', request: -> { params.to_json }) do
        params['q'] = 'a b'
        response
      end
      expect(result).to be(response)
      expect(call.request).to eq('{"q":"a b"}')
      expect([call.status, call.content_type, call.body]).to eq([200, 'text/plain', 'ok'])
      expect(call.finished).to be >= call.started
    end

    it 'records a provider that did not answer' do
      _, call = described_class.record(endpoint: 'http://ep', method: 'POST', request: '{}') { nil }
      expect([call.body, call.status]).to eq([nil, nil])
    end
  end
end
