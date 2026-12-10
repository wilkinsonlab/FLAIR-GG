require 'date'
require 'json'
require_relative 'timing/inaturalist'
require_relative 'timing/gbif'
require_relative 'timing/bank_collections'
require_relative 'timing/chart'
require_relative 'timing/chart_svg'
require_relative 'timing/records'
require_relative 'timing/record_set'
require_relative 'timing/publication'
require_relative 'timing/summary'

module McpTools
  # MCP tool: when to go and collect a plant species in an area.
  #
  # Puts side by side, month by month: the FLAIR-GG banks' own collecting
  # dates (when germplasm, usually seed, was actually collected there),
  # iNaturalist observations (all, and those tagged flowering or fruiting),
  # and GBIF herbarium specimens, seed/living samples and other
  # observations. Asked for by Santiago (BGV curator) to plan seed-collecting
  # trips; see the CHANGELOG for the data checks behind the design.
  #
  # Each source stays a separate row, never blended into one number: they
  # measure different things (a flowering photo is not ripe seed), and the
  # curator weighs them. Thin areas are widened (province -> autonomous
  # community -> Spain) as extra, labelled blocks. A chart URL is returned
  # (see {Timing::Chart}).
  class CollectionTiming
    NAME = 'collection_timing'.freeze

    MAX_PLACES = 5
    THIN = 30
    DEFAULT_RECENT_DAYS = 30
    MAX_GEOCODED_SITES = 400
    GEOCODE_THREADS = 8
    GBIF_RECORD_CAP = 1000 # per area
    INAT_RECORD_CAP = 600 # per area; iNaturalist asks for about one request a second

    DESCRIPTION = <<~DESCRIPTION.freeze
      Monthly flowering, fruiting and seed records, with coordinates, for a plant species in Spanish areas. Use only to plan collecting trips.

      Use it when someone asks when to go and collect (or find in flower or fruit) a plant species, or which sites to sample on such a trip, in one or more Spanish provinces or autonomous communities, or around a point. Give up to #{MAX_PLACES} places in one call to compare them. Do not use it for where a species occurs (that is species_location) or for anything not about timing.

      summary has one sentence per area, worked out by the tool: the main flowering months and the months seed was collected, with sample sizes. Its last line is the Notebook key when the records were saved. Give the summary first, as the quick answer, including that line word for word.

      For each area it also returns rows of 12 monthly counts (January to December, all years pooled), each {n, months, ...}:
      - bank_seed_collections: dates the FLAIR-GG germplasm banks actually collected this species there. The most direct evidence of when seed was available, but shaped by when collecting trips happened to be scheduled. Dates with no real month (year only, or a 1 January placeholder) are set aside and counted in set_aside; collections lists the individual events (bank, accession, date).
      - gbif_seed_samples: seed or living samples in GBIF from other institutions. Also direct seed evidence, usually few.
      - inat_fruiting: iNaturalist photos tagged "fruits or seeds". Direct but sparse.
      - inat_flowering: photos tagged as flowering.
      - inat_observations: all iNaturalist sightings. People mostly photograph plants in flower, so this approximates the flowering season.
      - gbif_herbarium: pressed specimens, usually collected in flower or fruit.
      - gbif_other_observations: other sightings in GBIF (iNaturalist's own are not counted twice).
      bank_seed_collections and gbif_seed_samples also give years: the distinct years with records. One year usually means one collecting trip, so say so: a single trip is weak evidence for planning.
      Seed usually ripens weeks after the flowering peak; the bank and fruit rows show how long for this species.

      When an area has under #{THIN} public records, a wider area is added (wider: true), labelled as such. current_season lists iNaturalist sightings in the area from the last recent_days days, to check what is happening this year. chart_url is a picture of all the rows: give it to the user as a link. Copy every link exactly as given.

      records: every record with coordinates in these areas (bank collecting sites, dated or not; GBIF; iNaturalist) is saved as a public CSV, records_csv, with Darwin Core columns (decimalLatitude, decimalLongitude, eventDate, basisOfRecord, license, ...) for ecogeographical maps. answer_json is this answer, and nanopub is a nanopublication saying where both came from. key is the shared name of the three files. Write it out in full as plain text, labelled "Notebook key", not only inside a link: users copy it into the FLAIR-GG Jupyter notebooks. Give the user these links and the key; do not download them. by_source counts the records; capped names sources that had more records than were saved; error means the files could not be saved (the counts above are still valid).

      Answer with: the summary sentences, the evidence and sample sizes behind each (say when they are small or come from a wider area), the chart link and the records links. Let the curator decide; do not pass the results to another tool unless asked. A row with {"error"} means that source failed; report it and use the rest.
    DESCRIPTION

    INPUT_SCHEMA = {
      type: 'object',
      properties: {
        species_name: {
          type: 'string',
          description: 'Scientific name, e.g. "Eruca vesicaria". Letters, spaces, dots and hyphens only.'
        },
        places: {
          type: 'array', items: { type: 'string' }, minItems: 1, maxItems: MAX_PLACES,
          description: 'Spanish provinces or autonomous communities, e.g. ["Burgos", "Albacete", "Almería"]. ' \
                       'Use this or latitude/longitude/radius_km.'
        },
        latitude: { type: 'number', description: 'Centre of a circular area, decimal degrees.' },
        longitude: { type: 'number', description: 'Centre of a circular area, decimal degrees.' },
        radius_km: { type: 'number', description: 'Radius of the circular area, 1 to 200 km.' },
        recent_days: { type: 'integer', minimum: 1, maximum: 365,
                       description: "Days back for current_season sightings. Default #{DEFAULT_RECENT_DAYS}." }
      },
      required: ['species_name']
    }.freeze

    # @param arguments [Hash] see {INPUT_SCHEMA}
    # @return [Array<Hash>] MCP content: one text block, a JSON object
    # @raise [ArgumentError] on missing or invalid input
    def self.call(arguments)
      new(arguments).run
    end

    def initialize(arguments, inaturalist: Timing::INaturalist.new, gbif: Timing::Gbif.new, today: Date.today)
      @species = arguments['species_name'].to_s.strip.squeeze(' ')
      raise ArgumentError, 'species_name is required' if @species.empty?

      Timing::BankCollections.query_for(@species) # validates the name
      @places = Array(arguments['places']).map { |p| p.to_s.strip }.reject(&:empty?)
      @point = point_from(arguments)
      check_area_input
      @recent_days = (arguments['recent_days'] || DEFAULT_RECENT_DAYS).to_i.clamp(1, 365)
      @inat = inaturalist
      @gbif = gbif
      @today = today
    end

    def run
      started = Time.now.utc
      @records = Timing::RecordSet.new
      taxa = { inaturalist: capture { @inat.taxon(@species) }, gbif: capture { @gbif.taxon(@species) } }
      requested, unknown = resolve_areas
      areas = requested + wider_areas(requested, taxa[:gbif])
      inat_thread = Thread.new { inaturalist_rows(areas, requested, taxa[:inaturalist]) }
      bank_thread = Thread.new { bank_rows(areas) }
      gbif_rows = gbif_rows(areas, taxa[:gbif])
      inat_rows, recent = inat_thread.value
      banks = bank_thread.value
      answer = result(taxa, areas, unknown, gbif_rows, inat_rows, recent, banks)
      answer[:records] = publish(answer, taxa, areas, banks[:providers], started)
      key = answer[:records][:key]
      answer[:summary] << "Notebook key: #{key} (paste it into a FLAIR-GG Jupyter notebook to load the records)." if key
      [{ type: 'text', text: answer.to_json }]
    end

    private

    def point_from(arguments)
      values = arguments.values_at('latitude', 'longitude', 'radius_km')
      return nil if values.all?(&:nil?)
      raise ArgumentError, 'latitude, longitude and radius_km must all be given' if values.any?(&:nil?)

      lat, lng, radius = values.map(&:to_f)
      check_point(lat, lng, radius)
      { lat: lat, lng: lng, radius: radius }
    end

    def check_point(lat, lng, radius)
      return if lat.between?(-90, 90) && lng.between?(-180, 180) && radius.between?(1, 200)

      raise ArgumentError, 'latitude/longitude out of range, or radius_km not between 1 and 200'
    end

    def check_area_input
      raise ArgumentError, 'give places or latitude/longitude/radius_km, not both' if @places.any? && @point
      raise ArgumentError, "at most #{MAX_PLACES} places per call" if @places.size > MAX_PLACES
      return if @places.any? || @point

      raise ArgumentError, 'give places, e.g. ["Albacete"], or latitude, longitude and radius_km'
    end

    # --- areas -------------------------------------------------------------

    def resolve_areas
      return [[point_area], []] if @point

      unknown = []
      areas = @places.filter_map do |name|
        found = @gbif.area(name)
        unknown << name unless found
        found && place_area(found, wider: false)
      end
      raise ArgumentError, "no Spanish province or community found for: #{unknown.join(', ')}" if areas.empty?

      [areas.uniq { |a| a[:gadm_id] }, unknown]
    end

    def place_area(found, wider:)
      gbif_filter = found[:level].zero? ? { country: 'ES' } : { gadmGid: found[:gadm_id] }
      label = found[:parent] ? "#{found[:name]} (#{found[:parent][:name]})" : found[:name]
      { label: label, name: found[:name], gadm_id: found[:gadm_id], level: found[:level], parent: found[:parent],
        wider: wider, gbif_filter: gbif_filter }
    end

    def point_area
      p = @point
      { label: format('Within %<r>g km of %<lat>.4f, %<lng>.4f', r: p[:radius], lat: p[:lat], lng: p[:lng]),
        point: p, wider: false, gbif_filter: { geoDistance: "#{p[:lat]},#{p[:lng]},#{p[:radius]}km" },
        inat_filter: { lat: p[:lat], lng: p[:lng], radius: p[:radius] } }
    end

    # Province -> its community -> Spain, while the area stays thin.
    def wider_areas(requested, gbif_taxon)
      return [] if @point || !usable?(gbif_taxon)

      seen = requested.map { |a| a[:gadm_id] }
      requested.each_with_object([]) do |area, extra|
        widen(area, gbif_taxon, seen, extra)
      end
    end

    def widen(area, gbif_taxon, seen, extra)
      current = area
      while current[:level].positive? && thin?(current, gbif_taxon)
        current = wider_of(current)
        return if seen.include?(current[:gadm_id])

        seen << current[:gadm_id]
        extra << current
      end
    end

    def wider_of(area)
      found = area[:level] == 2 && area[:parent] ? @gbif.area(area[:parent][:name]) : nil
      place_area(found || Timing::Gbif::SPAIN.dup, wider: true)
    end

    def thin?(area, gbif_taxon)
      @gbif.total(taxon_key: gbif_taxon[:key], filter: area[:gbif_filter]) < THIN
    rescue StandardError
      false
    end

    # --- sources -----------------------------------------------------------

    def gbif_rows(areas, taxon)
      areas.map do |area|
        next source_error(taxon, 'GBIF') unless usable?(taxon)

        gbif_records(area, taxon)
        capture { @gbif.monthly_rows(taxon_key: taxon[:key], filter: area[:gbif_filter]) }
      end
    end

    def gbif_records(area, taxon)
      found = @gbif.occurrences(taxon_key: taxon[:key], filter: area[:gbif_filter], cap: GBIF_RECORD_CAP)
      rows = found[:records].map { |o| Timing::Records.from_gbif(o) }
      @records.add('GBIF', area[:label], rows, capped: found[:capped])
    rescue StandardError => e
      @records.error('GBIF', e.message)
    end

    # Histograms for every area, then the current season for requested ones.
    def inaturalist_rows(areas, requested, taxon)
      return [areas.map { source_error(taxon, 'iNaturalist') }, {}] unless usable?(taxon)

      rows = areas.map do |area|
        capture { @inat.monthly_rows(taxon_id: taxon[:id], filter: inat_filter(area)) }
      end
      since = @today - @recent_days
      recent = requested.to_h do |area|
        [area[:label], capture { @inat.recent(taxon_id: taxon[:id], filter: inat_filter(area), since: since) }]
      end
      areas.each { |area| inat_records(area, taxon) }
      [rows, recent]
    end

    def inat_records(area, taxon)
      found = @inat.observations(taxon_id: taxon[:id], filter: inat_filter(area), cap: INAT_RECORD_CAP)
      rows = found[:records].map { |o| Timing::Records.from_inat(o) }
      @records.add('iNaturalist', area[:label], rows, capped: found[:capped])
    rescue StandardError => e
      @records.error('iNaturalist', e.message)
    end

    def inat_filter(area)
      return area[:inat_filter] if area[:inat_filter]
      return { place_id: Timing::INaturalist::SPAIN_PLACE_ID } if area[:level].zero?

      place = @inat.place(area[:name])
      raise "no iNaturalist place found for #{area[:name]}" unless place

      { place_id: place[:place_id] }
    end

    def bank_rows(areas)
      fetched = Timing::BankCollections.fetch(@species)
      records = fetched[:records]
      gadm = @point ? {} : geocode(records)
      rows = areas.map do |area|
        inside = ->(r) { inside?(area, r, gadm) }
        bank_records(area, records, inside)
        Timing::BankCollections.row(records, inside: inside)
      end
      { rows: rows, providers: fetched[:providers] }
    rescue StandardError => e
      @records.error('FLAIR-GG bank', e.message)
      { rows: areas.map { { error: "FLAIR-GG banks: #{e.message[0, 200]}" } }, providers: {} }
    end

    # Every bank record placed in the area, dated or not: coverage
    # analysis needs all collecting sites.
    def bank_records(area, records, inside)
      rows = records.select { |r| r[:latitude] && inside.call(r) }.map { |r| Timing::Records.from_bank(r) }
      @records.add('FLAIR-GG bank', area[:label], rows)
    end

    def inside?(area, record, gadm)
      if (point = area[:point])
        distance_km(point[:lat], point[:lng], record[:latitude], record[:longitude]) <= point[:radius]
      else
        Array(gadm[cell(record)]).include?(area[:gadm_id])
      end
    end

    # GADM ids for every bank site in Spain, a few lookups at a time.
    def geocode(records)
      cells = records.select { |r| Timing::BankCollections.in_spain_box?(r) }.map { |r| cell(r) }.uniq
      cells = cells.first(MAX_GEOCODED_SITES)
      queue = Queue.new
      cells.each { |c| queue << c }
      queue.close # pop then returns nil once the queue is empty
      result = {}
      lock = Mutex.new
      Array.new(GEOCODE_THREADS) do
        Thread.new do
          while (c = queue.pop)
            ids = gadm_ids_at(c)
            lock.synchronize { result[c] = ids }
          end
        end
      end.each(&:join)
      result
    end

    def gadm_ids_at(cell)
      @gbif.gadm_ids_at(*cell)
    rescue StandardError
      []
    end

    def cell(record)
      [record[:latitude].round(2), record[:longitude].round(2)]
    end

    def distance_km(lat1, lng1, lat2, lng2)
      rad = Math::PI / 180
      dlat = (lat2 - lat1) * rad
      dlng = (lng2 - lng1) * rad
      a = (Math.sin(dlat / 2)**2) + (Math.cos(lat1 * rad) * Math.cos(lat2 * rad) * (Math.sin(dlng / 2)**2))
      6371 * 2 * Math.asin(Math.sqrt(a))
    end

    # --- result ------------------------------------------------------------

    def result(taxa, areas, unknown, gbif_rows, inat_rows, recent, banks)
      blocks = areas.each_with_index.map do |area, i|
        rows = { bank_seed_collections: banks[:rows][i] }
               .merge(split(gbif_rows[i], %i[gbif_herbarium gbif_seed_samples gbif_other_observations]))
               .merge(split(inat_rows[i], %i[inat_observations inat_flowering inat_fruiting]))
        { area: area[:label], wider: area[:wider], gadm_id: area[:gadm_id], rows: rows }.compact
      end
      {
        species: @species,
        summary: blocks.map { |b| Timing::Summary.sentence(@species, b) },
        taxa: { inaturalist: taxa[:inaturalist], gbif: taxa[:gbif] },
        months: Timing::Chart::MONTHS,
        areas: blocks,
        unknown_places: unknown,
        current_season: { days: @recent_days, since: (@today - @recent_days).iso8601, by_area: recent },
        chart_url: chart_url(blocks),
        provenance: provenance(banks[:providers])
      }
    end

    # Saves the records, this answer and a nanopub about both in the LDP.
    # @return [Hash] their URLs and a summary, or {error:} with the summary
    def publish(answer, taxa, areas, providers, started)
      summary = @records.summary
      return summary.merge(error: 'the LDP is not configured on this VP') unless Provenance::LdpStore.configured?

      context = { species: @species, taxa: taxa, providers: providers, started: started, finished: Time.now.utc,
                  areas: areas.map { |a| a[:gadm_id] ? "#{a[:label]} [GADM #{a[:gadm_id]}]" : a[:label] } }
      publication = Timing::Publication.new(context)
      inline_chart = answer[:chart_url]
      answer[:chart_url] = Timing::Chart.stored_url(publication.key)
      publication.publish(@records.rows, answer).merge(summary)
    rescue StandardError => e
      answer[:chart_url] = inline_chart if inline_chart
      summary.merge(error: "could not save the records to the LDP: #{e.message[0, 200]}")
    end

    def split(rows, keys)
      return keys.to_h { |k| [k, rows] } if rows.is_a?(Hash) && rows[:error]

      rows.slice(*keys)
    end

    def chart_url(blocks)
      areas = blocks.map do |b|
        rows = b[:rows].reject { |_, row| row[:error] }
        { label: b[:area], wider: b[:wider], rows: rows }
      end
      Timing::Chart.url(species: @species, areas: areas, generated: @today.iso8601)
    end

    def provenance(providers)
      {
        queried: @today.iso8601,
        sources: ['iNaturalist API v1 (verifiable observations; phenology = "Flowers and Fruits" annotations)',
                  'GBIF occurrence API (GADM areas)',
                  'FLAIR-GG bank SPARQL data services found through the FDP Index (MCPD collecting date)'],
        bank_providers: providers,
        notes: ['iNaturalist hides the exact location of sensitive records (up to ~31 km off), ' \
                'so point-and-radius counts near the edge are approximate.',
                'Counts pool all years; a single year can be early or late.']
      }
    end

    def capture
      yield || { error: 'not found' }
    rescue StandardError => e
      { error: e.message[0, 200] }
    end

    def usable?(taxon)
      taxon.is_a?(Hash) && !taxon[:error]
    end

    def source_error(taxon, source)
      reason = taxon.is_a?(Hash) && taxon[:error] ? taxon[:error] : 'species not found'
      { error: "#{source}: #{reason}" }
    end
  end
end
