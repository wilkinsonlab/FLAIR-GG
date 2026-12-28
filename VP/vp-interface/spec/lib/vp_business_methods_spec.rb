# frozen_string_literal: false

require_relative '../spec_helper'

# Unit specs for VP's core business logic, using the *real* VP.current_vp
# singleton (built once at boot with an empty FDPSITES list - see
# spec_helper.rb) with only the network-touching *_query methods and the
# top-level helpers from lib/cache.rb / lib/metadata_functions.rb stubbed.
# This exercises the real caching/branching/aggregation logic in lib/vp.rb
# without any real SPARQL or HTTP calls.
RSpec.describe VP do
  subject(:vp) { described_class.current_vp }

  # The "Website" links ask the index for the FDP home pages (see Homepages).
  before { allow(vp).to receive(:fdp_homepages_query).and_return([]) }

  def fdp_row(overrides = {})
    {
      resource: 'http://example.org/dataset/1', resourceName: 'Example Dataset',
      resourceTypeURI: 'https://w3id.org/fdp/fdp-o#Distribution', ServiceType: '',
      contact: 'http://example.org/contact'
    }.merge(overrides)
  end

  describe '#keyword_search' do
    it 'downcases the keyword and returns Discoverables built from the query results' do
      expect(vp).to receive(:find_discoverables_query)
        .with(endpoint: VPConfig::FDPSPARQL, keyword: 'wheat').and_return([fdp_row])

      results = vp.keyword_search(keyword: 'WHEAT')
      expect(results.map(&:title)).to eq(['Example Dataset'])
    end
  end

  describe '#ontology_search' do
    it 'delegates to find_discoverables_query with the given uri' do
      expect(vp).to receive(:find_discoverables_query)
        .with(endpoint: VPConfig::FDPSPARQL, uri: 'http://edamontology.org/format_3790').and_return([fdp_row])

      results = vp.ontology_search(uri: 'http://edamontology.org/format_3790')
      expect(results.size).to eq(1)
    end
  end

  describe '#build_from_results' do
    it 'skips rows typed only as #Resource' do
      row = fdp_row(resourceTypeURI: 'http://www.w3.org/ns/dcat#Resource')
      expect(vp.build_from_results(results: [row])).to eq([])
    end

    it 'skips dataservice rows with no ServiceType (they are top-level FDPs)' do
      row = fdp_row(resourceTypeURI: 'http://www.w3.org/ns/dcat#DataService', ServiceType: '')
      expect(vp.build_from_results(results: [row])).to eq([])
    end

    it 'builds a Discoverable for a normal row' do
      discoverables = vp.build_from_results(results: [fdp_row])
      expect(discoverables.size).to eq(1)
      expect(discoverables.first.title).to eq('Example Dataset')
      expect(discoverables.first.typetag).to eq('distribution')
    end
  end

  describe '#match_type_to_icon' do
    it 'maps a known type to its icon' do
      expect(vp.match_type_to_icon(type: 'https://w3id.org/fdp/fdp-o#Dataset')).to eq('dataset.svg')
    end

    it 'falls back to unknown.svg for an unrecognized type' do
      expect(vp.match_type_to_icon(type: 'https://example.org/SomethingElse')).to eq('unknown.svg')
    end
  end

  describe '#guess_best_content_type' do
    it 'maps the known CSV format term' do
      expect(vp.guess_best_content_type(termuri: 'http://edamontology.org/format_3790')).to eq('text/csv')
    end

    it 'defaults to */* for unknown terms' do
      expect(vp.guess_best_content_type(termuri: 'http://example.org/unknown')).to eq('*/*')
    end
  end

  describe '#collect_data_services' do
    after { FileUtils.rm_f('./cache/servicetypes.json') }

    it 'thaws from cache when the cache file exists' do
      allow(File).to receive(:exist?).and_call_original
      allow(File).to receive(:exist?).with('./cache/servicetypes.json').and_return(true)
      expect(vp).to receive(:thaw_servicetypes).and_return([['http://example.org/Type', 'Type']])
      expect(vp).not_to receive(:collect_data_services_query)

      expect(vp.collect_data_services).to eq([['http://example.org/Type', 'Type']])
    end

    it 'queries and freezes the cache when no cache file exists' do
      allow(File).to receive(:exist?).and_call_original
      allow(File).to receive(:exist?).with('./cache/servicetypes.json').and_return(false)
      expect(vp).to receive(:collect_data_services_query)
        .with(endpoint: VPConfig::FDPSPARQL)
        .and_return([{ type: 'http://example.org/Type' }])
      expect(vp).to receive(:ontology_annotations).with(uri: 'http://example.org/Type').and_return('Type')
      expect(vp).to receive(:freeze_servicetypes).with(types: [['http://example.org/Type', 'Type']])

      expect(vp.collect_data_services).to eq([['http://example.org/Type', 'Type']])
    end
  end

  # A service type and the endpoints the FDP Index has for it (see VP#check_registered!).
  let(:type_iri) { 'http://example.org/ServiceType' }
  let(:registered) do
    %w[http://ep1 http://down.example.org/t http://up.example.org/t http://cf.example.org/t http://gone.example.org/t]
  end

  def registered_in_index
    allow(VP).to receive(:collect_similar_services_query)
      .with(endpoint: VPConfig::FDPSPARQL, termuri: type_iri).and_return(registered.map { |ep| { endpoint: ep } })
  end

  describe '#execute_data_services' do
    before { registered_in_index }

    it 'returns [nil, nil] when no endpoints are checked' do
      expect(vp.execute_data_services(params: {})).to eq([nil, nil])
    end

    it 'GETs each endpoint (no _request_body) and uploads the aggregated results' do
      params = { 'endpoint' => ['http://ep1'], 'accept' => 'application/json', 'servicetype' => type_iri }
      result = instance_double('RestClient::Response', body: 'the body', code: 200, headers: {})
      expect(Service).to receive(:execute_get)
        .with(endpoint: 'http://ep1', params: { 'servicetype' => type_iri }, accept: 'application/json')
        .and_return(result)
      expect(vp).to receive(:process_and_upload_output)
        .with(results: { 'http://ep1' => 'the body' }).and_return('http://ldp.example.org/upload')
      expect(vp).to receive(:publish_service_nanopubs)
        .with(hash_including(location: 'http://ldp.example.org/upload', results: { 'http://ep1' => 'the body' }))
        .and_return('http://ldp.example.org/upload.nq')

      expect(vp.execute_data_services(params: params)).to eq(['http://ldp.example.org/upload',
                                                              { 'http://ep1' => 'the body' },
                                                              'http://ldp.example.org/upload.nq', {}])
    end

    it 'POSTs each endpoint when _request_body is present' do
      params = { 'endpoint' => ['http://ep1'], '_request_body' => '{"a":1}', 'servicetype' => type_iri }
      result = instance_double('RestClient::Response', body: 'posted body', code: 200, headers: {})
      expect(Service).to receive(:execute_post).with(endpoint: 'http://ep1', body: params).and_return(result)
      expect(vp).to receive(:process_and_upload_output).and_return('http://ldp.example.org/upload')
      allow(vp).to receive(:publish_service_nanopubs)

      expect(vp.execute_data_services(params: params)).to eq(['http://ldp.example.org/upload',
                                                              { 'http://ep1' => 'posted body' }, nil, {}])
    end

    # A provider whose service fails must not hide the others' answers
    # (before 0.4.13, one failure was a 500 page for the whole run).
    def failure(status, body)
      response = instance_double('RestClient::Response', code: status, body: body)
      RestClient::ExceptionWithResponse.new(response, status)
    end

    it 'reports a failed provider, with its own message, and keeps the others' do
      params = { 'endpoint' => %w[http://down.example.org/t http://up.example.org/t], 'servicetype' => type_iri }
      ok = instance_double('RestClient::Response', body: 'the body', code: 200, headers: {})
      down = failure(503, '{"error": "The map service iepnb.gob.es is not responding (HTTP 503)."}')
      allow(Service).to receive(:execute_get) do |endpoint:, **|
        raise down if endpoint.include?('down')

        ok
      end
      expect(vp).to receive(:process_and_upload_output)
        .with(results: { 'http://up.example.org/t' => 'the body' }).and_return('http://ldp.example.org/upload')
      allow(vp).to receive(:publish_service_nanopubs).and_return('http://ldp.example.org/upload.nq')

      location, results, _nanopubs, errors = vp.execute_data_services(params: params)
      expect([location, results]).to eq(['http://ldp.example.org/upload', { 'http://up.example.org/t' => 'the body' }])
      expect(errors).to eq('http://down.example.org/t' => 'The map service iepnb.gob.es is not responding (HTTP 503).')
    end

    it 'says what happened when a failed service sent no message of its own, or did not answer' do
      params = { 'endpoint' => %w[http://cf.example.org/t http://gone.example.org/t], 'servicetype' => type_iri }
      allow(Service).to receive(:execute_get) do |endpoint:, **|
        raise failure(502, 'error code: 502') if endpoint.include?('cf')

        raise SocketError, 'getaddrinfo: Name or service not known'
      end
      _location, _results, _nanopubs, errors = vp.execute_data_services(params: params)
      expect(errors).to eq('http://cf.example.org/t' => 'cf.example.org answered HTTP 502',
                           'http://gone.example.org/t' => 'gone.example.org did not answer (SocketError)')
    end

    it 'saves nothing when every provider failed' do
      allow(Service).to receive(:execute_get).and_raise(failure(503, '{"error": "down"}'))
      expect(vp).not_to receive(:process_and_upload_output)
      expect(vp.execute_data_services(params: { 'endpoint' => ['http://ep1'], 'servicetype' => type_iri }))
        .to eq([nil, {}, nil, { 'http://ep1' => 'down' }])
    end
  end

  describe '#execute_data_services_api' do
    before { registered_in_index }

    it 'GETs each endpoint in service_list and uploads the aggregated results' do
      json = { 'uri' => type_iri, 'service_list' => ['http://ep1'], 'accept' => 'application/json' }
      result = instance_double('RestClient::Response', body: 'the body', code: 200, headers: {})
      expect(Service).to receive(:execute_get).with(endpoint: 'http://ep1', params: {}, accept: 'application/json')
                                              .and_return(result)
      expect(vp).to receive(:process_and_upload_output)
        .with(results: { 'http://ep1' => 'the body' }).and_return('http://ldp.example.org/upload')
      expect(vp).to receive(:publish_service_nanopubs)
        .with(hash_including(location: 'http://ldp.example.org/upload', servicetype: type_iri))
        .and_return('http://ldp.example.org/upload.nq')

      expect(vp.execute_data_services_api(json: json)).to eq(
        ['http://ldp.example.org/upload', { 'http://ep1' => 'the body' }, {}, 'http://ldp.example.org/upload.nq']
      )
    end

    it 'returns the failed providers too, with their messages' do
      response = instance_double('RestClient::Response', code: 503, body: '{"error": "IEPNB is down"}')
      allow(Service).to receive(:execute_get).and_raise(RestClient::ExceptionWithResponse.new(response, 503))
      expect(vp.execute_data_services_api(json: { 'uri' => type_iri, 'service_list' => ['http://ep1'] }))
        .to eq([nil, {}, { 'http://ep1' => 'IEPNB is down' }, nil])
    end
  end

  # The VP must not call URLs it was merely given (0.4.24): only endpoints the FDP Index
  # registers for the service type, and only for a service type that is an IRI.
  describe '#check_registered!' do
    before { registered_in_index }

    def refusal(type, endpoints)
      vp.check_registered!(servicetype: type, endpoints: endpoints)
      nil
    rescue VP::RequestRefused => e
      [e.status, e.message]
    end

    it 'lets registered endpoints through, with or without query parameters' do
      expect(refusal(type_iri, %w[http://ep1 http://up.example.org/t?species=Quercus+ilex])).to be_nil
    end

    it 'adds query parameters to an endpoint registered with a query string of its own' do
      allow(VP).to receive(:collect_similar_services_query)
        .and_return([{ endpoint: 'https://maps.example.org/mapserv?map=/map/sand.map' }])
      expect(refusal(type_iri, ['https://maps.example.org/mapserv?map=/map/sand.map&SERVICE=WCS'])).to be_nil
    end

    it 'refuses, calling nothing, an endpoint the index does not list for that type' do
      expect(Service).not_to receive(:execute_get)
      status, message = refusal(type_iri, %w[http://ep1 http://169.254.169.254/latest/meta-data])
      expect(status).to eq(400)
      expect(message).to include('Not registered', 'http://169.254.169.254/latest/meta-data')
      expect(message).not_to include('http://ep1,')
    end

    it 'refuses look-alikes: a longer path, or another host that starts the same' do
      expect(refusal(type_iri, ['http://ep1/../admin'])).not_to be_nil
      expect(refusal(type_iri, ['http://ep1.attacker.example'])).not_to be_nil
    end

    it 'refuses a service type that is not an IRI, before asking the index' do
      expect(VP).not_to receive(:collect_similar_services_query)
      status, message = refusal('IUCN_categorization', ['http://ep1'])
      expect(status).to eq(400)
      expect(message).to include('must be the IRI', '"IUCN_categorization"')
    end

    it 'refuses a missing or empty service_list' do
      [nil, [], 'http://ep1', [1]].each do |endpoints|
        expect(refusal(type_iri, endpoints)&.first).to eq(400), endpoints.inspect
      end
    end

    it 'answers 503, calling nothing, when the index cannot be asked' do
      allow(VP).to receive(:collect_similar_services_query).and_raise(SocketError, 'down')
      expect { expect(refusal(type_iri, ['http://ep1']).first).to eq(503) }
        .to output(/could not ask the FDP Index/).to_stderr
    end

    it 'is checked by both ways of running services' do
      expect { vp.execute_data_services_api(json: { 'uri' => type_iri, 'service_list' => ['http://evil'] }) }
        .to raise_error(VP::RequestRefused)
      expect { vp.execute_data_services(params: { 'endpoint' => ['http%3A%2F%2Fevil'], 'servicetype' => type_iri }) }
        .to raise_error(VP::RequestRefused)
    end
  end

  describe '#publish_service_nanopubs' do
    let(:call) do
      ServiceNanopubs::Call.new(endpoint: 'http://ep1', http_method: 'GET', request: '{}', started: Time.now.utc,
                                finished: Time.now.utc, status: 200, content_type: 'text/csv', body: 'a,b')
    end

    it 'saves <key>.nq next to the results' do
      stub_request(:put, 'http://ldp.test/DAV/home/LDP/FLAIR/abc.nq').to_return(status: 201)
      url = vp.publish_service_nanopubs(location: 'http://ldp.test/DAV/home/LDP/FLAIR/abc',
                                        results: { 'http://ep1' => 'a,b' }, calls: [call], servicetype: nil)
      expect(url).to eq('http://ldp.test/DAV/home/LDP/FLAIR/abc.nq')
    end

    it 'does nothing when the results were not saved' do
      expect(vp.publish_service_nanopubs(location: nil, results: {}, calls: [call], servicetype: nil)).to be_nil
    end

    it 'returns nil, without raising, when the LDP refuses the nanopubs' do
      stub_request(:put, 'http://ldp.test/DAV/home/LDP/FLAIR/abc.nq').to_return(status: 500)
      expect do
        expect(vp.publish_service_nanopubs(location: 'http://ldp.test/DAV/home/LDP/FLAIR/abc',
                                           results: {}, calls: [call], servicetype: nil)).to be_nil
      end.to output(/could not save the DataService nanopubs/).to_stderr
    end
  end
end
