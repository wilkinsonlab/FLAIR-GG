# frozen_string_literal: false

require_relative 'spec_helper'

RSpec.describe 'POST /flair-gg-vp-server/execute-data-services', type: :request do
  # build_service_label/notebook_url are pure functions (already unit-tested
  # in spec/lib/vp_spec.rb); here we just need *a* working implementation on
  # the double so the route's composition of them can be exercised.
  def stub_label_helpers(vp_double)
    allow(vp_double).to receive(:build_service_label) { |name| name.to_s.downcase.gsub(/\s+/, '_') }
    allow(vp_double).to receive(:notebook_url) do |label|
      "https://wilkinsonlab.github.io/FLAIR-GG-Analytics/lab/index.html?path=FLAIR-GG%2F#{label}.ipynb"
    end
  end

  describe 'Mode 1 - JSON API' do
    it 'builds the service label/analytics URL from uri and returns location, jupyter, results' do
      vp = stub_vp
      stub_label_helpers(vp)
      expect(vp).to receive(:execute_data_services_api)
        .with(json: hash_including('uri' => 'http://edamontology.org/operation_3436'))
        .and_return(['http://ldp.example.org/upload/1', { 'http://ep' => 'body' }])

      body = { uri: 'http://edamontology.org/operation_3436', service_list: ['http://ep'] }.to_json
      post '/flair-gg-vp-server/execute-data-services', body,
           { 'CONTENT_TYPE' => 'application/json', 'HTTP_ACCEPT' => 'application/json' }

      expect(last_response.status).to eq(200)
      parsed = JSON.parse(last_response.body)
      expect(parsed['location']).to eq('http://ldp.example.org/upload/1')
      expect(parsed['jupyter']).to eq(
        'https://wilkinsonlab.github.io/FLAIR-GG-Analytics/lab/index.html?path=FLAIR-GG%2Foperation_3436.ipynb'
      )
      expect(parsed['results']).to eq({ 'http://ep' => 'body' })
    end

    it 'accepts a single-element array body, unwrapping it' do
      vp = stub_vp
      stub_label_helpers(vp)
      expect(vp).to receive(:execute_data_services_api).and_return(['loc', {}])

      body = [{ uri: 'http://x/op', service_list: [] }].to_json
      post '/flair-gg-vp-server/execute-data-services', body,
           { 'CONTENT_TYPE' => 'application/json', 'HTTP_ACCEPT' => 'application/json' }

      expect(last_response.status).to eq(200)
    end

    it 'responds with JSON even with no Accept header (e.g. a Jupyter notebook client)' do
      vp = stub_vp
      stub_label_helpers(vp)
      expect(vp).to receive(:execute_data_services_api).and_return(['loc', {}])

      body = { uri: 'http://x/op', service_list: [] }.to_json
      post '/flair-gg-vp-server/execute-data-services', body, { 'CONTENT_TYPE' => 'application/json' }

      expect(last_response.status).to eq(200)
      expect(last_response.content_type).to include('application/json')
    end
  end

  describe 'Mode 2 - HTML form' do
    it 'builds the service label from servicelabel and returns location/jupyter as JSON' do
      vp = stub_vp
      stub_label_helpers(vp)
      expect(vp).to receive(:execute_data_services).and_return(['http://ldp.example.org/upload/2', {}])

      post '/flair-gg-vp-server/execute-data-services', { servicelabel: 'My Cool Service' },
           { 'HTTP_ACCEPT' => 'application/json' }

      expect(last_response.status).to eq(200)
      parsed = JSON.parse(last_response.body)
      expect(parsed['location']).to eq('http://ldp.example.org/upload/2')
      expect(parsed['jupyter']).to eq('my_cool_service')
    end

    it 'renders execution_results_layout for HTML requests' do
      vp = stub_vp(execute_data_services: ['http://ldp.example.org/upload/3', {}])
      stub_label_helpers(vp)

      post '/flair-gg-vp-server/execute-data-services', { servicelabel: 'My Cool Service' },
           { 'HTTP_ACCEPT' => 'text/html' }

      expect(last_response.status).to eq(200)
      expect(last_response.content_type).to include('text/html')
      expect(last_response.body).not_to include('nanopublication')
    end

    it 'lists the sources that failed, escaped, beside the results of the others' do
      vp = stub_vp(execute_data_services: ['http://ldp.example.org/FLAIR/abc-123', { 'http://up' => '</textarea>x' },
                                           nil, { 'http://down' => 'The map service <b> is not responding' }])
      stub_label_helpers(vp)

      post '/flair-gg-vp-server/execute-data-services', { servicelabel: 'My Cool Service' },
           { 'HTTP_ACCEPT' => 'text/html' }

      expect(last_response.status).to eq(200)
      expect(last_response.body).to include('Sources that failed', 'The map service &lt;b&gt; is not responding')
      expect(last_response.body).to include('&lt;&#x2F;textarea&gt;x')
    end

    it 'says no results were saved when every source failed, not that the cache is down' do
      vp = stub_vp(execute_data_services: [nil, {}, nil, { 'http://down' => 'down' }])
      stub_label_helpers(vp)

      post '/flair-gg-vp-server/execute-data-services', { servicelabel: 'My Cool Service' },
           { 'HTTP_ACCEPT' => 'text/html' }

      expect(last_response.body).to include('No results were saved: none of the sources answered')
      expect(last_response.body).not_to include('CACHING SERVER IS DOWN')
    end

    it 'returns the failed sources in the JSON answer' do
      vp = stub_vp
      stub_label_helpers(vp)
      allow(vp).to receive(:execute_data_services_api).and_return([nil, {}, { 'http://down' => 'down' }])

      post '/flair-gg-vp-server/execute-data-services', { uri: 'http://x/op', service_list: ['http://down'] }.to_json,
           { 'CONTENT_TYPE' => 'application/json' }

      expect(JSON.parse(last_response.body)['errors']).to eq('http://down' => 'down')
    end

    it 'links the nanopublications on the HTML page when they were saved' do
      vp = stub_vp(execute_data_services: ['http://ldp.example.org/FLAIR/abc-123', {},
                                           'http://ldp.example.org/FLAIR/abc-123.nq'])
      stub_label_helpers(vp)

      post '/flair-gg-vp-server/execute-data-services', { servicelabel: 'My Cool Service' },
           { 'HTTP_ACCEPT' => 'text/html' }

      expect(last_response.body).to include('href="http://ldp.example.org/FLAIR/abc-123.nq"')
      expect(last_response.body).to include('<b>abc-123.nq</b>')
      expect(last_response.body).to include('is a nanopublication file')
    end
  end

  describe 'Refused requests: only registered services are run' do
    it 'answers 400 with the reason as JSON for the API' do
      vp = stub_vp
      stub_label_helpers(vp)
      allow(vp).to receive(:execute_data_services_api).and_raise(VP::RequestRefused, 'Not registered: http://evil')

      post '/flair-gg-vp-server/execute-data-services', { uri: 'http://x/op', service_list: ['http://evil'] }.to_json,
           { 'CONTENT_TYPE' => 'application/json' }

      expect(last_response.status).to eq(400)
      expect(JSON.parse(last_response.body)).to eq('error' => 'Not registered: http://evil')
      expect(last_response.headers).not_to include('Link')
    end

    it 'answers 503 when the index cannot be asked' do
      vp = stub_vp
      stub_label_helpers(vp)
      allow(vp).to receive(:execute_data_services_api)
        .and_raise(VP::RequestRefused.new('The FDP Index could not be asked', status: 503))

      post '/flair-gg-vp-server/execute-data-services', { uri: 'http://x/op', service_list: ['http://ep'] }.to_json,
           { 'CONTENT_TYPE' => 'application/json' }

      expect(last_response.status).to eq(503)
    end

    it 'answers 400 for a body that is not a JSON object' do
      stub_vp
      ['not json', '"a string"', '[1]'].each do |body|
        post '/flair-gg-vp-server/execute-data-services', body, { 'CONTENT_TYPE' => 'application/json' }
        expect(last_response.status).to eq(400), body
        expect(JSON.parse(last_response.body)['error']).to match(/JSON/)
      end
    end

    it 'gives the web form the reason as text' do
      vp = stub_vp
      stub_label_helpers(vp)
      allow(vp).to receive(:execute_data_services).and_raise(VP::RequestRefused, 'Not registered: http://evil')

      post '/flair-gg-vp-server/execute-data-services', { servicelabel: 'x' }, { 'HTTP_ACCEPT' => 'text/html' }

      expect(last_response.status).to eq(400)
      expect(last_response.content_type).to include('text/plain')
      expect(last_response.body).to eq('Not registered: http://evil')
    end
  end

  describe 'Signposting: Link rel="describedby" to the nanopublications' do
    let(:nq) { 'http://ldp.example.org/FLAIR/abc-123.nq' }
    let(:link) { %(<#{nq}>; rel="describedby"; type="application/n-quads") }

    it 'names them in the JSON API answer, readable by browser clients too' do
      vp = stub_vp
      stub_label_helpers(vp)
      allow(vp).to receive(:execute_data_services_api)
        .and_return(['http://ldp.example.org/FLAIR/abc-123', { 'http://ep' => 'a,b' }, {}, nq])

      post '/flair-gg-vp-server/execute-data-services', { uri: 'http://x/op', service_list: ['http://ep'] }.to_json,
           { 'CONTENT_TYPE' => 'application/json' }

      expect(last_response.headers['Link']).to eq(link)
      expect(last_response.headers['Access-Control-Expose-Headers']).to eq('Link')
      expect(JSON.parse(last_response.body).keys).to eq(%w[location jupyter results errors]) # payload unchanged
    end

    it 'names them for the HTML form too, on the page and as JSON' do
      %w[text/html application/json].each do |accept|
        vp = stub_vp(execute_data_services: ['http://ldp.example.org/FLAIR/abc-123', {}, nq, {}])
        stub_label_helpers(vp)

        post '/flair-gg-vp-server/execute-data-services', { servicelabel: 'My Cool Service' },
             { 'HTTP_ACCEPT' => accept }

        expect(last_response.headers['Link']).to eq(link), accept
      end
    end

    it 'sends no Link when nothing was saved, rather than pointing at nothing' do
      vp = stub_vp
      stub_label_helpers(vp)
      allow(vp).to receive(:execute_data_services_api).and_return([nil, {}, { 'http://down' => 'down' }, nil])

      post '/flair-gg-vp-server/execute-data-services', { uri: 'http://x/op', service_list: ['http://down'] }.to_json,
           { 'CONTENT_TYPE' => 'application/json' }

      expect(last_response.headers).not_to include('Link')
      expect(last_response.headers).not_to include('Access-Control-Expose-Headers')
    end
  end
end
