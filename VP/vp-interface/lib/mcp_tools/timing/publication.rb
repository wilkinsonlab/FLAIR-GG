require 'digest'
require 'json'
require 'securerandom'
require_relative '../provenance/ldp_store'
require_relative '../provenance/nanopub'
require_relative 'bank_collections'
require_relative 'records'
require_relative 'chart'
require_relative 'http'

module McpTools
  module Timing
    # Saves one collection_timing answer in the LDP as three public files,
    # sharing one random key:
    # - <key>.csv: every record with coordinates ({Records}), for maps;
    # - <key>.json: the timing answer itself (monthly counts);
    # - <key>.trig: a nanopub about both files. The assertion names them
    #   with their SHA-256; the provenance says what was queried, when, and
    #   what the VP derived; the pubinfo names the VP and its version.
    class Publication
      GBIF_API = 'https://api.gbif.org/v1/occurrence/search'.freeze
      INAT_API = 'https://api.inaturalist.org/v1/observations'.freeze
      DWC = RDF::URI('http://rs.tdwg.org/dwc/terms/')
      DERIVATION = 'The FLAIR-GG VP converted bank coordinates to decimal degrees (the bank\'s own values are ' \
                   'kept in verbatimLatitude/verbatimLongitude), placed bank sites in areas with GBIF\'s GADM ' \
                   'reverse geocoder, left iNaturalist\'s copies out of the GBIF rows, and counted records ' \
                   'per month. Bank dates without a month are not placed in one.'.freeze

      # @param context [Hash] species:, taxa:, areas: (labels and GADM ids),
      #   providers: (bank endpoint => count or error), started:, finished:
      attr_reader :key

      # A saved answer, for drawing its chart.
      # @param key [String] a UUID, checked here: it is part of a URL
      # @return [Hash] the parsed answer
      def self.saved_answer(key)
        raise ArgumentError, 'not a chart key' unless key.match?(Chart::KEY)

        Http.get_json(Provenance::LdpStore.url_for("#{key}.json"))
      end

      def initialize(context, key: SecureRandom.uuid)
        @context = context
        @key = key
      end

      # @param rows [Array<Hash>] {Records} rows
      # @param answer [Hash] the tool's answer (without these links)
      # @return [Hash] {key:, records_csv:, answer_json:, nanopub:}
      def publish(rows, answer)
        csv = Records.to_csv(rows)
        json = JSON.pretty_generate(answer)
        urls = {
          key: @key,
          records_csv: Provenance::LdpStore.put("#{@key}.csv", csv, 'text/csv'),
          answer_json: Provenance::LdpStore.put("#{@key}.json", json, 'application/json')
        }
        trig = nanopub(urls, csv, json, rows, answer).to_trig
        urls.merge(nanopub: Provenance::LdpStore.put("#{@key}.trig", trig, 'application/trig'))
      end

      # @return [Provenance::Nanopub]
      def nanopub(urls, csv, json, rows, answer)
        pub = Provenance::Nanopub.new(Provenance::LdpStore.url_for("#{@key}.trig"))
        describe_records(pub, RDF::URI(urls[:records_csv]), csv, rows)
        describe_answer(pub, RDF::URI(urls[:answer_json]), json, answer)
        retrieval(pub)
        pub.stamp(@context[:finished])
        pub.pubinfo(pub.this, Provenance::Nanopub::DCT.rights,
                    'Each record keeps its source\'s licence and link (license, references and recordedBy ' \
                    'columns of the CSV).')
        pub
      end

      private

      def dct
        Provenance::Nanopub::DCT
      end

      def file(pub, url, body, format, title)
        pub.assertion(url, RDF.type, Provenance::Nanopub::DCAT.Distribution)
        pub.assertion(url, dct.format, format)
        pub.assertion(url, dct.identifier, "sha256:#{Digest::SHA256.hexdigest(body)}")
        pub.assertion(url, dct.title, title)
        subjects(pub, url)
        @context[:areas].each { |area| pub.assertion(url, dct.spatial, area) }
      end

      def subjects(pub, url)
        gbif = @context.dig(:taxa, :gbif)
        inat = @context.dig(:taxa, :inaturalist)
        taxa = []
        taxa << "https://www.gbif.org/species/#{gbif[:key]}" if gbif.is_a?(Hash) && gbif[:key]
        taxa << "https://www.inaturalist.org/taxa/#{inat[:id]}" if inat.is_a?(Hash) && inat[:id]
        taxa.each { |taxon| pub.assertion(url, dct.subject, RDF::URI(taxon)) }
      end

      def describe_records(pub, url, csv, rows)
        file(pub, url, csv, 'text/csv', "#{@context[:species]}: records with coordinates")
        pub.assertion(url, dct.conformsTo, DWC)
        counts = rows.group_by { |r| r['source'] }.transform_values(&:size)
        pub.assertion(url, RDF::RDFS.comment, "#{rows.size} records: #{counts.map { |s, n| "#{s} #{n}" }.join(', ')}")
      end

      def describe_answer(pub, url, json, answer)
        file(pub, url, json, 'application/json', "#{@context[:species]}: records per calendar month by source")
        pub.assertion(url, RDF::RDFS.seeAlso, RDF::URI(answer[:chart_url])) if answer[:chart_url]
      end

      def retrieval(pub)
        prov = Provenance::Nanopub::PROV
        activity = pub.sub.retrieval
        pub.provenance(pub.sub.assertion, prov.wasGeneratedBy, activity)
        pub.provenance(activity, RDF.type, prov.Activity)
        pub.provenance(activity, prov.startedAtTime, RDF::Literal::DateTime.new(@context[:started]))
        pub.provenance(activity, prov.endedAtTime, RDF::Literal::DateTime.new(@context[:finished]))
        pub.provenance(activity, prov.wasAssociatedWith, Provenance::Nanopub::VP_AGENT)
        pub.provenance(activity, dct.description,
                       "collection_timing MCP tool: #{@context[:species]} in #{@context[:areas].join('; ')}")
        sources(pub, activity)
        pub.provenance(pub.sub.derivation, RDF.type, prov.Activity)
        pub.provenance(pub.sub.derivation, dct.description, DERIVATION)
        pub.provenance(pub.sub.derivation, prov.used, activity)
        pub.provenance(pub.sub.assertion, prov.wasGeneratedBy, pub.sub.derivation)
      end

      def sources(pub, activity)
        prov = Provenance::Nanopub::PROV
        endpoints = @context[:providers].keys.map { |e| RDF::URI(e) } + [RDF::URI(GBIF_API), RDF::URI(INAT_API)]
        endpoints.each do |endpoint|
          pub.provenance(activity, prov.used, endpoint)
          pub.provenance(pub.sub.assertion, prov.wasDerivedFrom, endpoint)
        end
        @context[:providers].each do |endpoint, result|
          note = if result.is_a?(Hash) then "error: #{result[:error] || result['error']}"
                 else "#{result} row#{'s' unless result == 1}"
                 end
          pub.provenance(RDF::URI(endpoint), RDF::RDFS.comment, "FLAIR-GG bank query answered with #{note}")
        end
        pub.provenance(activity, prov.used, pub.sub.bank_query)
        pub.provenance(pub.sub.bank_query, RDF.type, prov.Entity)
        pub.provenance(pub.sub.bank_query, dct.format, 'application/sparql-query')
        pub.provenance(pub.sub.bank_query, RDF.value, BankCollections.query_for(@context[:species]))
      end
    end
  end
end
