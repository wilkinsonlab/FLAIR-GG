require 'csv'
require_relative 'coordinate_parser'
require_relative 'raw_service_type_call'

module McpTools
  # MCP tool: collecting-site coordinates for a species, from every live
  # Coordinates_by_species provider in the FLAIR-GG VP network.
  #
  # A standalone tool rather than a {RawServiceTypeCall} subclass, because
  # this service type takes a parameter (+speciesname+) and because each
  # provider's CSV is parsed so {CoordinateParser} can add decimal-degree
  # columns: banks record coordinates in several encodings (MCPD
  # degrees/minutes, decimals with a lost point, ...), and converting them
  # here means neither the banks nor the calling LLM has to. Providers are
  # still found through the VP's own service discovery, like
  # {RawServiceTypeCall}, so new or relocated banks are picked up
  # automatically.
  class SpeciesLocation
    NAME = 'species_location'.freeze

    SERVICE_TYPE_URI = 'https://w3id.org/flair-gg-app/flair-gg-application-ontology.owl#Coordinates_by_species'.freeze

    # Query parameter name every Coordinates_by_species provider expects
    # (the +speciesname+ parameter of the shared Shallot query).
    PROVIDER_PARAMETER = 'speciesname'.freeze

    SUMMARY = <<~SUMMARY.freeze
      Finds where a plant species was collected: the collecting-site coordinates of every sample of that species held by the germplasm banks in the FLAIR-GG network. Every bank offering this lookup is queried; banks are found automatically through the VP's service discovery.

      species_name is matched as a case-insensitive substring of each bank's scientific names, so a genus ("Narcissus") returns all of its species and a full name ("Narcissus bujei") narrows it down. Prefer the full name: a short fragment can return thousands of rows.

      If no bank returns any rows and the name may be a synonym, a misspelling or from another taxonomy, tell the user and offer to look up its World Flora Online accepted name with wfo_name_match, then search again with that name. Ask first: do not call wfo_name_match on your own.

      Returns a JSON object keyed by bank endpoint URL. Each value is either {"error": "..."} (that bank failed; the others still return normally) or {"records": N, "without_coordinates": M, "rows": [...]}. Each row keeps the bank's own fields (scientific_name, accession_number, latitude, longitude) and adds:
      - decimal_latitude, decimal_longitude: WGS84 decimal degrees, already converted from whatever encoding the bank used. Always map, plot or compute with these, never with the raw latitude/longitude strings, and do not re-parse the raw strings yourself. null means the raw value could not be converted safely: leave that row off a map and say how many rows were left off.
      - coordinate_format: how the raw value was read. decimal; mcpd_dm (degrees and minutes, e.g. 2822--N); mcpd_dms (degrees, minutes, seconds, e.g. 0013042W); dms (e.g. 42 52 47.26N); stripped_decimal_inferred (a decimal that lost its point, e.g. 36252800, with the point placed so the site falls in Spain or the Canary Islands - less certain, so say so if it matters). When the decimals are null: utm_unknown_zone, stripped_decimal_unresolved, missing or unparseable. Two different formats in one row show as "latitude-format / longitude-format".
      - multi_site: only present when the bank listed several sites in one cell ("2 of 3"); each site is its own row.

      Samples from outside Spain are real (several banks hold material collected abroad), not errors.

      The reference notebook below shows how this data is usually presented and mapped. Its own coordinate-parsing function is superseded by decimal_latitude/decimal_longitude here: use these fields instead of reproducing it.
    SUMMARY

    DESCRIPTION = RawServiceTypeCall.build_description(
      summary: SUMMARY,
      reference_notebook_filename: 'coordinates_by_species.ipynb'
    ).freeze

    INPUT_SCHEMA = {
      type: 'object',
      properties: {
        species_name: {
          type: 'string',
          description: 'Scientific name, or part of one, e.g. "Narcissus bujei" or "Narcissus"'
        }
      },
      required: ['species_name']
    }.freeze

    # Runs the tool.
    #
    # @param arguments [Hash] must contain a non-empty +species_name+ string
    # @return [Array<Hash>] MCP +content+ array, a single +text+ block whose
    #   text is a JSON object keyed by provider endpoint URL
    # @raise [ArgumentError] if +species_name+ is missing or blank
    def self.call(arguments)
      species_name = arguments['species_name'].to_s.strip
      raise ArgumentError, 'species_name is required' if species_name.empty?

      servicecollection, = VP.current_vp.retrieve_sevices(termuri: SERVICE_TYPE_URI)
      results = {}
      servicecollection.allservices.each do |service|
        results[service.endpoint] = fetch_provider(endpoint: service.endpoint, species_name: species_name)
      end
      [{ type: 'text', text: results.to_json }]
    end

    # One provider's result: parsed rows, or +{error:}+ so one dead or
    # misbehaving bank never sinks the whole call.
    def self.fetch_provider(endpoint:, species_name:)
      # .dup: Service.execute_get rewrites parameter values in place.
      response = Service.execute_get(endpoint: endpoint,
                                     params: { PROVIDER_PARAMETER => species_name.dup },
                                     accept: 'text/csv')
      return { error: 'Request failed - no response' } unless response

      rows_from_csv(response.body.to_s)
    rescue StandardError => e
      { error: e.message }
    end

    def self.rows_from_csv(body)
      table = CSV.parse(body, headers: true)
      missing = %w[latitude longitude] - table.headers.compact
      return { error: "Unexpected response, no #{missing.join('/')} column: #{body[0, 200]}" } unless missing.empty?

      rows = table.flat_map do |row|
        raw = row.to_h
        CoordinateParser.parse_pair(raw['latitude'], raw['longitude']).map do |site|
          raw.merge(site.transform_keys(&:to_s))
        end
      end
      { records: rows.size, without_coordinates: rows.count { |r| r['decimal_latitude'].nil? }, rows: rows }
    end

    private_class_method :fetch_provider, :rows_from_csv
  end
end
