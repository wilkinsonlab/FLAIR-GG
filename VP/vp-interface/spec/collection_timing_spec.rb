# frozen_string_literal: false

require_relative 'spec_helper'

# Records with coordinates for TimingWorld's per-record answers.
module TimingRecords
  # One herbarium specimen (in every area) and one iNaturalist copy,
  # which the tool must leave out.
  GBIF = [
    { 'key' => 1, 'datasetKey' => 'herbarium-dataset', 'scientificName' => 'Eruca vesicaria (L.) Cav.',
      'decimalLatitude' => 38.9, 'decimalLongitude' => -1.8, 'basisOfRecord' => 'PRESERVED_SPECIMEN',
      'eventDate' => '1990-05-02', 'month' => 5, 'institutionCode' => 'MA', 'catalogNumber' => 'MA-1',
      'license' => 'http://creativecommons.org/licenses/by/4.0/legalcode' },
    { 'key' => 2, 'datasetKey' => McpTools::Timing::Gbif::INATURALIST_DATASET, 'decimalLatitude' => 38.0,
      'decimalLongitude' => -1.0, 'basisOfRecord' => 'HUMAN_OBSERVATION' }
  ].freeze

  INAT = [
    { 'id' => 11, 'uri' => 'https://www.inaturalist.org/observations/11', 'observed_on' => '2024-04-03',
      'geojson' => { 'type' => 'Point', 'coordinates' => [-1.7, 38.8] }, 'obscured' => true,
      'public_positional_accuracy' => 28_000, 'license_code' => nil, 'taxon' => { 'name' => 'Eruca vesicaria' },
      'user' => { 'login' => 'someone' },
      'annotations' => [{ 'controlled_attribute_id' => 12, 'controlled_value_id' => 13 }] },
    { 'id' => 12, 'uri' => 'https://www.inaturalist.org/observations/12', 'observed_on' => '2025-05-20',
      'geojson' => { 'type' => 'Point', 'coordinates' => [-1.6, 38.7] }, 'license_code' => 'cc-by',
      'taxon' => { 'name' => 'Eruca vesicaria' }, 'user' => { 'login' => 'another' } }
  ].freeze
end

# A small fake world for collection_timing: GBIF and iNaturalist answer from
# the request parameters (so the specs also pin what the tool sends), and
# the banks' SPARQL services are stubbed at Service.execute_get.
#
# Areas: Albacete (ESP.4.1_1, 100 GBIF records, not thin), Burgos
# (ESP.5.2_1, 10 records, thin -> widened to Castilla y León ESP.5_1, 50).
module TimingWorld
  module_function

  GBIF = 'https://api.gbif.org/v1'.freeze
  INAT = 'https://api.inaturalist.org/v1'.freeze

  GADM = {
    'Albacete' => { 'id' => 'ESP.4.1_1', 'name' => 'Albacete',
                    'higherRegions' => [{ 'id' => 'ESP', 'name' => 'Spain' },
                                        { 'id' => 'ESP.4_1', 'name' => 'Castilla-La Mancha' }] },
    'Burgos' => { 'id' => 'ESP.5.2_1', 'name' => 'Burgos',
                  'higherRegions' => [{ 'id' => 'ESP', 'name' => 'Spain' },
                                      { 'id' => 'ESP.5_1', 'name' => 'Castilla y León' }] }
  }.freeze
  COMMUNITIES = { 'Castilla y León' => { 'id' => 'ESP.5_1', 'name' => 'Castilla y León',
                                         'higherRegions' => [{ 'id' => 'ESP', 'name' => 'Spain' }] } }.freeze
  TOTALS = { 'ESP.4.1_1' => 100, 'ESP.5.2_1' => 10, 'ESP.5_1' => 50 }.freeze
  INAT_PLACES = { 'Albacete' => 30_017, 'Burgos' => 30_009, 'Castilla y León' => 12_996 }.freeze

  def json(body)
    { status: 200, body: body.to_json, headers: { 'Content-Type' => 'application/json' } }
  end

  def params(request)
    URI.decode_www_form(request.uri.query.to_s).each_with_object(Hash.new { |h, k| h[k] = [] }) do |(k, v), h|
      h[k] << v
    end
  end

  def facets(count, by_month)
    { 'count' => count,
      'facets' => [{ 'field' => 'MONTH', 'counts' => by_month.map { |m, c| { 'name' => m.to_s, 'count' => c } } }] }
  end

  def occurrences(request)
    p = params(request)
    return { 'count' => 2, 'endOfRecords' => true, 'results' => TimingRecords::GBIF } if p['hasCoordinate'].any?
    return { 'count' => TOTALS.fetch(p['gadmGid'].first, 40) } unless p['facet'].any?

    basis = p['basisOfRecord']
    if basis == ['PRESERVED_SPECIMEN'] then facets(6, { 5 => 5 }) # one specimen has no month
    elsif basis == %w[LIVING_SPECIMEN MATERIAL_SAMPLE] then facets(0, {})
    elsif p['datasetKey'].any? then facets(12, { 4 => 8, 5 => 4 }) # iNaturalist's share
    else facets(15, { 4 => 10, 5 => 5 })
    end
  end

  def gadm_search(request)
    p = params(request)
    name = p['q'].first
    hit = p['gadmLevel'] == ['2'] ? GADM[name] : COMMUNITIES[name]
    { 'results' => hit ? [hit] : [] }
  end

  def reverse(request)
    lat = params(request)['lat'].first.to_f
    ids = if lat.between?(38, 40) then %w[ESP ESP.4_1 ESP.4.1_1]
          elsif lat.between?(42, 43) then %w[ESP ESP.5_1 ESP.5.2_1]
          else %w[ESP]
          end
    ids.map { |id| { 'type' => "GADM#{id.count('.')}", 'id' => id } }
  end

  def histogram(request)
    months = case params(request)['term_value_id'].first
             when '13' then { '4' => 3 }
             when '14' then { '7' => 1 }
             else { '3' => 2, '4' => 9, '5' => 4 }
             end
    { 'results' => { 'month_of_year' => (1..12).to_h { |m| [m.to_s, months[m.to_s].to_i] } } }
  end

  def install(rspec)
    match = { 'usageKey' => 5_375_920, 'scientificName' => 'Eruca vesicaria (L.) Cav.', 'matchType' => 'EXACT' }
    rspec.stub_request(:get, %r{\A#{GBIF}/species/match\?})
         .with { |r| params(r)['name'] == ['Eruca vesicaria'] }.to_return(json(match))
    rspec.stub_request(:get, %r{\A#{GBIF}/geocode/gadm/search\?})
         .to_return { |r| json(gadm_search(r)) }
    rspec.stub_request(:get, %r{\A#{GBIF}/geocode/reverse\?})
         .to_return { |r| json(reverse(r)) }
    rspec.stub_request(:get, %r{\A#{GBIF}/occurrence/search\?})
         .to_return { |r| json(occurrences(r)) }
    taxon = { 'id' => 77_058, 'name' => 'Eruca vesicaria', 'rank' => 'species' }
    rspec.stub_request(:get, %r{\A#{INAT}/taxa\?})
         .with { |r| params(r)['q'] == ['Eruca vesicaria'] }.to_return(json('results' => [taxon]))
    rspec.stub_request(:get, %r{\A#{INAT}/places/autocomplete\?})
         .to_return do |r|
           name = params(r)['q'].first
           id = INAT_PLACES[name]
           json('results' => id ? [{ 'id' => id, 'display_name' => "#{name}, ES", 'admin_level' => 20 }] : [])
         end
    rspec.stub_request(:get, %r{\A#{INAT}/observations/histogram\?})
         .to_return { |r| json(histogram(r)) }
    rspec.stub_request(:get, %r{\A#{INAT}/observations\?}).to_return { |r| json(observations(r)) }
  end

  def observations(request)
    return { 'total_results' => 2, 'results' => TimingRecords::INAT } if params(request)['per_page'] == ['200']

    { 'total_results' => 1, 'results' => [{
      'observed_on' => '2026-11-30', 'place_guess' => 'Hellín, Albacete',
      'uri' => 'https://www.inaturalist.org/observations/1',
      'annotations' => [{ 'controlled_attribute_id' => 12, 'controlled_value_id' => 13 }]
    }] }
  end

  BANK_CSV = "scientific_name,accession_number,collecting_date,latitude,longitude\r\n" \
             "Eruca vesicaria,100,2010-07-21,38.9,-1.85\r\n" \
             "Eruca vesicaria,100,2010-07-21,38.9,-1.85\r\n" \
             "Eruca vesicaria,101,1995-08,3854--N,00151--W\r\n" \
             "Eruca vesicaria,102,1960,38.9,-1.85\r\n" \
             "Eruca vesicaria,103,2001-01-01,38.9,-1.85\r\n" \
             "Eruca vesicaria,104,,38.9,-1.85\r\n" \
             "Eruca vesicaria subsp. sativa,105,2003-06-15,42.34,-3.70\r\n" \
             "Eruca vesicaria,106,2003-07-02,,\r\n".freeze
end

RSpec.describe McpTools::CollectionTiming do
  let(:inat) { McpTools::Timing::INaturalist.new(sleeper: ->(_) {}) }
  let(:today) { Date.new(2026, 12, 10) }

  # GBIF takes repeated parameters (basisOfRecord=A&basisOfRecord=B); WebMock's
  # default notation would keep only the last one.
  around do |example|
    WebMock::Config.instance.query_values_notation = :flat_array
    example.run
  ensure
    WebMock::Config.instance.query_values_notation = :subscript
  end

  let(:uploads) { {} }

  before do
    TimingWorld.install(self)
    stub_request(:put, %r{\Ahttp://ldp\.test/DAV/home/LDP/FLAIR/}).to_return do |request|
      uploads[request.uri.to_s.sub(/:80/, '')] = [request.body, request.headers['Content-Type']]
      { status: 201 }
    end
    bank_a = instance_double(Service, endpoint: 'http://a.example.org/sparql')
    bank_b = instance_double(Service, endpoint: 'http://b.example.org/sparql')
    uniprot = instance_double(Service, endpoint: 'http://uniprot.example.org/sparql')
    collection = instance_double(ServiceCollection, allservices: [bank_a, bank_b, bank_a, uniprot])
    stub_vp(retrieve_sevices: [collection, {}, {}, 'text/csv'])
    allow(Service).to receive(:execute_get)
      .with(hash_including(endpoint: 'http://a.example.org/sparql', accept: 'text/csv'))
      .and_return(instance_double(RestClient::Response, body: TimingWorld::BANK_CSV))
    allow(Service).to receive(:execute_get)
      .with(hash_including(endpoint: 'http://b.example.org/sparql'))
      .and_raise(StandardError, 'connection refused')
    # A non-germplasm SPARQL service: no rows, header written as "a, b".
    allow(Service).to receive(:execute_get)
      .with(hash_including(endpoint: 'http://uniprot.example.org/sparql'))
      .and_return(instance_double(RestClient::Response,
                                  body: "scientific_name, accession_number, collecting_date, latitude, longitude\n"))
  end

  def run(arguments)
    tool = described_class.new(arguments, inaturalist: inat, today: today)
    JSON.parse(tool.run.first[:text])
  end

  def area(result, label_start)
    result['areas'].find { |a| a['area'].start_with?(label_start) }
  end

  it 'sends the fixed query with only the species name filled in' do
    run({ 'species_name' => 'Eruca  vesicaria', 'places' => ['Albacete'] })
    expect(Service).to have_received(:execute_get).with(
      endpoint: 'http://a.example.org/sparql', accept: 'text/csv',
      params: { 'query' => McpTools::Timing::BankCollections::QUERY.sub('|||NAME|||', 'Eruca vesicaria') }
    ).once # duplicate service entries are queried once
  end

  it 'counts the bank collections in a province by month and sets aside dates without a real month' do
    result = run({ 'species_name' => 'Eruca vesicaria', 'places' => ['Albacete'] })
    bank = area(result, 'Albacete')['rows']['bank_seed_collections']
    expect(bank['n']).to eq(2)
    expect(bank['months'][6]).to eq(1) # July, the duplicate row counted once
    expect(bank['months'][7]).to eq(1) # August, from a year-month date and MCPD coordinates
    expect(bank['set_aside']).to eq('year_only' => 1, 'first_of_january' => 1, 'no_date' => 1,
                                    'no_coordinates' => 1)
    expect(bank['collections'].map { |c| c['accession'] }).to eq(%w[101 100])
    expect(result['provenance']['bank_providers'])
      .to eq('http://a.example.org/sparql' => 7, 'http://b.example.org/sparql' => { 'error' => 'connection refused' },
             'http://uniprot.example.org/sparql' => 0)
  end

  it 'reports public data as separate rows and does not count iNaturalist twice through GBIF' do
    rows = area(run({ 'species_name' => 'Eruca vesicaria', 'places' => ['Albacete'] }), 'Albacete')['rows']
    expect(rows['gbif_other_observations']).to eq('n' => 3, 'no_month' => 0,
                                                  'months' => [0, 0, 0, 2, 1, 0, 0, 0, 0, 0, 0, 0])
    expect(rows['gbif_herbarium']).to include('n' => 6, 'no_month' => 1)
    expect(rows['gbif_seed_samples']['n']).to eq(0)
    expect(rows['inat_observations']['n']).to eq(15)
    expect(rows['inat_flowering']['months'][3]).to eq(3)
    expect(rows['inat_fruiting']['months'][6]).to eq(1)
  end

  it 'adds the autonomous community for a thin province, labelled as wider, and stops once it is not thin' do
    result = run({ 'species_name' => 'Eruca vesicaria', 'places' => %w[Albacete Burgos] })
    expect(result['areas'].map { |a| [a['area'], a['wider']] }).to eq(
      [['Albacete (Castilla-La Mancha)', false], ['Burgos (Castilla y León)', false], ['Castilla y León', true]]
    )
    expect(area(result, 'Castilla y León')['rows']['bank_seed_collections']['months'][5]).to eq(1)
    expect(area(result, 'Burgos')['rows']['bank_seed_collections']['months'][5]).to eq(1)
    expect(area(result, 'Albacete')['rows']['bank_seed_collections']['months'][5]).to eq(0)
  end

  it 'lists this season\'s iNaturalist sightings for requested areas only' do
    result = run({ 'species_name' => 'Eruca vesicaria', 'places' => ['Burgos'], 'recent_days' => 14 })
    season = result['current_season']
    expect(season).to include('days' => 14, 'since' => '2026-11-26')
    expect(season['by_area'].keys).to eq(['Burgos (Castilla y León)'])
    expect(season['by_area'].values.first['observations'].first['phenology']).to eq(['flowers'])
    expect(a_request(:get, %r{/v1/observations\?}).with { |r| TimingWorld.params(r)['d1'] == ['2026-11-26'] })
      .to have_been_made.once
  end

  it 'uses a circle for a point and radius, with no widening' do
    result = run({ 'species_name' => 'Eruca vesicaria', 'latitude' => 38.95, 'longitude' => -1.85, 'radius_km' => 20 })
    expect(result['areas'].size).to eq(1)
    expect(result['areas'].first['area']).to start_with('Within 20 km of 38.9500, -1.8500')
    expect(result['areas'].first['rows']['bank_seed_collections']['n']).to eq(2)
    expect(a_request(:get, %r{/occurrence/search\?})
             .with { |r| TimingWorld.params(r)['geoDistance'] == ['38.95,-1.85,20.0km'] })
      .to have_been_made.at_least_once
    expect(a_request(:get, %r{/observations/histogram\?})
             .with { |r| TimingWorld.params(r).values_at('lat', 'radius') == [['38.95'], ['20.0']] })
      .to have_been_made.at_least_once
    expect(a_request(:get, %r{/geocode/reverse})).not_to have_been_made
  end

  it 'reports unknown places and carries on with the rest' do
    result = run({ 'species_name' => 'Eruca vesicaria', 'places' => %w[Albacete Atlantis] })
    expect(result['unknown_places']).to eq(['Atlantis'])
    expect(result['areas'].size).to eq(1)
  end

  it 'raises when no place is found' do
    expect { run({ 'species_name' => 'Eruca vesicaria', 'places' => ['Atlantis'] }) }
      .to raise_error(ArgumentError, /no Spanish province or community found for: Atlantis/)
  end

  it 'keeps going when one source fails' do
    stub_request(:get, %r{\A#{TimingWorld::INAT}/taxa\?}).to_return(status: 503)
    rows = area(run({ 'species_name' => 'Eruca vesicaria', 'places' => ['Albacete'] }), 'Albacete')['rows']
    expect(rows['inat_observations']['error']).to start_with('iNaturalist:')
    expect(rows['gbif_herbarium']['n']).to eq(6)
    expect(rows['bank_seed_collections']['n']).to eq(2)
  end

  it 'returns a short chart link to the saved answer, drawn from the same counts' do
    result = run({ 'species_name' => 'Eruca vesicaria', 'places' => ['Albacete'] })
    key = result['records']['answer_json'][/\h{8}-\h{4}-\h{4}-\h{4}-\h{12}/]
    expect(result['chart_url'])
      .to eq("https://vp.linkeddata.systems/flair-gg-vp-server/charts/collection-timing/#{key}.svg")
    saved = JSON.parse(uploads.find { |url, _| url.end_with?('.json') }.last.first)
    expect(saved['chart_url']).to eq(result['chart_url'])
    data = McpTools::Timing::Chart.from_answer(saved)
    expect(data[:species]).to eq('Eruca vesicaria')
    expect(data[:areas].first[:rows][:bank_seed_collections][:months][6]).to eq(1)
    expect(data[:areas].first[:rows][:inat_observations][:n]).to eq(15)
  end

  it 'falls back to a chart link carrying the counts when the answer could not be saved' do
    stub_request(:put, %r{\Ahttp://ldp\.test/}).to_return(status: 500)
    result = run({ 'species_name' => 'Eruca vesicaria', 'places' => ['Albacete'] })
    expect(result['chart_url'])
      .to start_with('https://vp.linkeddata.systems/flair-gg-vp-server/charts/collection-timing.svg?d=')
    data = McpTools::Timing::Chart.decode(result['chart_url'].split('?d=').last)
    expect(data[:areas].first[:rows][:bank_seed_collections][:months][6]).to eq(1)
  end

  it 'starts with a one-sentence answer per area' do
    result = run({ 'species_name' => 'Eruca vesicaria', 'places' => %w[Albacete Burgos] })
    flowering = 'flowering mainly Apr-May, peak Apr/May (20 records)'
    burgos_seed = 'FLAIR-GG bank seed collections mainly Jun, peak Jun (Jun, 1 collection, all from 2003, ' \
                  'likely one trip, few)'
    expect(result['summary'].first(3)).to eq(
      ["Eruca vesicaria in Albacete (Castilla-La Mancha): #{flowering}; FLAIR-GG bank seed collections " \
       'mainly Jul-Aug, peak Jul/Aug (Jul-Aug, 2 collections in 2 years, 1995-2010, few).',
       "Eruca vesicaria in Burgos (Castilla y León): #{flowering}; #{burgos_seed}.",
       "Eruca vesicaria in Castilla y León (wider area, for comparison): #{flowering}; #{burgos_seed}."]
    )
  end

  describe McpTools::Timing::Summary do
    let(:none) { { n: 0, months: [0] * 12 } }

    it 'falls back to other seed evidence when no bank collection is dated in the area' do
      rows = { bank_seed_collections: none.merge(collections: []), inat_observations: none, gbif_herbarium: none,
               gbif_seed_samples: { n: 20, months: [0, 0, 0, 0, 20, 0, 0, 0, 0, 0, 0, 0], years: [2015] },
               inat_fruiting: { n: 2, months: [0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0] } }
      expect(described_class.sentence('X', { area: 'Almería', rows: rows })).to eq(
        'X in Almería: no dated flowering records; no FLAIR-GG bank collections dated here; other seed evidence ' \
        'mainly May, peak May (20 GBIF seed samples, all from 2015, likely one trip; 2 iNaturalist fruit photos).'
      )
    end

    it 'says when there is no seed evidence at all, and copes with failed sources' do
      rows = { bank_seed_collections: { error: 'down' }, inat_observations: { error: 'down' },
               gbif_herbarium: { n: 3, months: [0, 0, 1, 2, 0, 0, 0, 0, 0, 0, 0, 0] } }
      expect(described_class.sentence('X', { area: 'Burgos', rows: rows })).to eq(
        'X in Burgos: flowering mainly Mar-Apr, peak Apr (3 records, few); no dated seed collections or fruit ' \
        'records (seed usually ripens some weeks after flowering).'
      )
    end
  end

  describe 'records with coordinates, saved in the LDP' do
    def upload(suffix)
      uploads.find { |url, _| url.end_with?(suffix) }
    end

    it 'saves every source\'s records as one CSV, each record once with all its areas' do
      result = run({ 'species_name' => 'Eruca vesicaria', 'places' => %w[Albacete Burgos] })
      records = result['records']
      expect(records['key']).to match(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/)
      expect(result['summary'].last).to eq("Notebook key: #{records['key']} (paste it into a FLAIR-GG Jupyter " \
                                           'notebook to load the records).')
      expect(records['records_csv']).to eq("http://ldp.test/DAV/home/LDP/FLAIR/#{records['key']}.csv")
      expect(records['nanopub']).to eq("http://ldp.test/DAV/home/LDP/FLAIR/#{records['key']}.trig")
      url, (body, type) = upload('.csv')
      expect(url).to eq(records['records_csv'])
      expect(type).to eq('text/csv')
      rows = CSV.parse(body, headers: true)
      expect(rows.headers).to eq(McpTools::Timing::Records::COLUMNS)
      expect(records['by_source']).to eq('FLAIR-GG bank' => 6, 'GBIF' => 1, 'iNaturalist' => 2)

      specimen = rows.find { |r| r['source'] == 'GBIF' }
      expect(specimen['area']).to eq('Albacete (Castilla-La Mancha); Burgos (Castilla y León); Castilla y León')
      expect(specimen['references']).to eq('https://www.gbif.org/occurrence/1')

      bank = rows.select { |r| r['source'] == 'FLAIR-GG bank' }
      expect(bank.map { |r| r['catalogNumber'] }).to contain_exactly('100', '101', '102', '103', '104', '105')
      mcpd = bank.find { |r| r['catalogNumber'] == '101' }
      expect(mcpd.to_h).to include('decimalLatitude' => '38.9', 'verbatimLatitude' => '3854--N',
                                   'month' => '8', 'basisOfRecord' => 'LIVING_SPECIMEN')
      expect(bank.find { |r| r['catalogNumber'] == '102' }['month']).to be_nil # year only

      obscured = rows.find { |r| r['references'] == 'https://www.inaturalist.org/observations/11' }
      expect(obscured.to_h).to include('decimalLatitude' => '38.8', 'decimalLongitude' => '-1.7',
                                       'coordinateUncertaintyInMeters' => '28000', 'phenology' => 'flowers',
                                       'license' => 'all rights reserved', 'recordedBy' => 'someone',
                                       'informationWithheld' => 'location obscured by iNaturalist')
    end

    it 'saves the answer and a nanopub that names both files by checksum and says where they came from' do
      result = run({ 'species_name' => 'Eruca vesicaria', 'places' => ['Albacete'] })
      csv_body = upload('.csv').last.first
      json_body = upload('.json').last.first
      expect(JSON.parse(json_body)['chart_url']).to eq(result['chart_url'])

      url, (trig, type) = upload('.trig')
      expect(url).to eq(result['records']['nanopub'])
      expect(type).to eq('application/trig')
      repository = RDF::Repository.new
      RDF::TriG::Reader.new(trig) { |reader| reader.each_statement { |st| repository << st } }
      expect(repository.graph_names.map { |g| g.to_s.split('#').last }).to contain_exactly(
        'Head', 'assertion', 'provenance', 'pubinfo'
      )
      digests = repository.query({ predicate: RDF::Vocab::DC.identifier }).map { |st| st.object.to_s }
      expect(digests).to contain_exactly("sha256:#{Digest::SHA256.hexdigest(csv_body)}",
                                         "sha256:#{Digest::SHA256.hexdigest(json_body)}")
      used = repository.query({ predicate: RDF::Vocab::PROV.used }).map { |st| st.object.to_s }
      expect(used).to include('http://a.example.org/sparql', 'https://api.gbif.org/v1/occurrence/search',
                              'https://api.inaturalist.org/v1/observations')
      query = repository.query({ predicate: RDF.value }).first.object.to_s
      expect(query).to include('fao:0000132', 'LCASE("Eruca vesicaria")')
      version = repository.query({ predicate: RDF::Vocab::DC.hasVersion }).first.object.to_s
      expect(version).to eq(File.read('VERSION').strip)
    end

    it 'says which sources had more records than were saved' do
      stub_const('McpTools::CollectionTiming::INAT_RECORD_CAP', 1)
      records = run({ 'species_name' => 'Eruca vesicaria', 'places' => ['Albacete'] })['records']
      expect(records['capped']).to eq(['iNaturalist in Albacete (Castilla-La Mancha)'])
      expect(records['by_source']['iNaturalist']).to eq(1)
    end

    it 'still answers when the LDP refuses the files' do
      stub_request(:put, %r{\Ahttp://ldp\.test/}).to_return(status: 401)
      result = run({ 'species_name' => 'Eruca vesicaria', 'places' => ['Albacete'] })
      expect(result['records']['error']).to start_with('could not save the records to the LDP')
      expect(result['summary'].join).not_to include('Notebook key')
      expect(result['records']['rows']).to eq(8)
      expect(area(result, 'Albacete')['rows']['bank_seed_collections']['n']).to eq(2)
    end
  end

  describe 'input checks' do
    it 'rejects species names that could alter the query' do
      expect { described_class.new({ 'species_name' => 'Eruca") } #', 'places' => ['Albacete'] }) }
        .to raise_error(ArgumentError, /characters that can't be used/)
    end

    it 'needs places or a point, not both and not neither' do
      expect do
        described_class.new({ 'species_name' => 'Eruca vesicaria' })
      end.to raise_error(ArgumentError, /give places/)
      expect do
        described_class.new({ 'species_name' => 'Eruca vesicaria', 'places' => ['Albacete'], 'latitude' => 1,
                              'longitude' => 1, 'radius_km' => 5 })
      end.to raise_error(ArgumentError, /not both/)
      expect { described_class.new({ 'species_name' => 'Eruca vesicaria', 'latitude' => 1, 'longitude' => 1 }) }
        .to raise_error(ArgumentError, /must all be given/)
    end

    it 'limits the number of places' do
      expect { described_class.new({ 'species_name' => 'Eruca vesicaria', 'places' => %w[a b c d e f] }) }
        .to raise_error(ArgumentError, /at most 5/)
    end
  end
end

RSpec.describe McpTools::Timing::Chart do
  let(:row) { { n: 3, months: [0, 0, 1, 2, 0, 0, 0, 0, 0, 0, 0, 0] } }

  def token_for(**overrides)
    areas = [{ label: 'Albacete', wider: false, rows: { inat_observations: row } }]
    url = described_class.url(species: 'Eruca vesicaria', generated: '2026-12-10', areas: areas, **overrides)
    url.split('?d=').last
  end

  it 'escapes text in the SVG' do
    token = described_class.url(species: '<script>alert(1)</script>', generated: 'x',
                                areas: [{ label: 'A & B', wider: true, rows: { inat_observations: row } }])
                           .split('?d=').last
    svg = McpTools::Timing::ChartSvg.render(described_class.decode(token))
    expect(svg).not_to include('<script>')
    expect(svg).to include('&lt;script&gt;', 'Wider area for comparison: A &amp; B')
  end

  it 'rejects tampered or malformed data' do
    payload = { 'a' => [{ 'l' => 'x', 'r' => { 'inat_observations' => [1, -1] } }] }
    bad_rows = Base64.urlsafe_encode64(Zlib::Deflate.deflate(payload.to_json), padding: false)
    [nil, '', 'not-base64!', 'x' * 7000, bad_rows].each do |token|
      expect { described_class.decode(token) }.to raise_error(ArgumentError, /chart data/)
    end
  end

  it 'drops rows it does not know' do
    payload = { 'a' => [{ 'l' => 'x', 'r' => { 'evil' => [0] * 13, 'inat_observations' => [1] + ([0] * 12) } }] }
    token = Base64.urlsafe_encode64(Zlib::Deflate.deflate(payload.to_json), padding: false)
    expect(described_class.decode(token)[:areas].first[:rows].keys).to eq([:inat_observations])
  end

  describe 'GET /flair-gg-vp-server/charts/collection-timing.svg', type: :request do
    it 'serves the chart as SVG' do
      stub_vp
      get '/flair-gg-vp-server/charts/collection-timing.svg', d: token_for
      expect(last_response.status).to eq(200)
      expect(last_response.content_type).to include('image/svg+xml')
      expect(last_response.body).to include('When to collect Eruca vesicaria', 'Albacete')
    end

    describe 'by the key of a saved answer' do
      let(:key) { '0f8fad5b-d9cb-469f-a165-70867728950e' }
      let(:saved_url) { "http://ldp.test/DAV/home/LDP/FLAIR/#{key}.json" }

      it 'draws the chart from the answer saved in the LDP' do
        stub_vp
        answer = { 'species' => 'Eruca vesicaria', 'provenance' => { 'queried' => '2026-12-10' },
                   'areas' => [{ 'area' => 'Albacete', 'wider' => false,
                                 'rows' => { 'inat_observations' => { 'n' => 3, 'months' => row[:months] },
                                             'gbif_herbarium' => { 'error' => 'GBIF: down' } } }] }
        stub_request(:get, saved_url).to_return(status: 200, body: answer.to_json)
        get "/flair-gg-vp-server/charts/collection-timing/#{key}.svg"
        expect(last_response.status).to eq(200)
        expect(last_response.content_type).to include('image/svg+xml')
        expect(last_response.body).to include('When to collect Eruca vesicaria', 'iNaturalist: all observations')
        expect(last_response.body).not_to include('GBIF herbarium specimens')
      end

      it 'answers 404 when nothing is saved under the key, or the key is not a UUID' do
        stub_vp
        stub_request(:get, saved_url).to_return(status: 404)
        get "/flair-gg-vp-server/charts/collection-timing/#{key}.svg"
        expect(last_response.status).to eq(404)
        get '/flair-gg-vp-server/charts/collection-timing/..%2F..%2Fsecret.svg'
        expect(last_response.status).to eq(404)
      end
    end

    it 'answers 400 for bad data' do
      stub_vp
      get '/flair-gg-vp-server/charts/collection-timing.svg', d: 'garbage'
      expect(last_response.status).to eq(400)
    end
  end
end
