require 'rdf'
require 'rdf/trig'
require 'rdf/nquads'
require 'rdf/vocab'

module McpTools
  module Provenance
    # A minimal, unsigned nanopublication: head, assertion, provenance and
    # pubinfo graphs, written as TriG. The model follows
    # PROVENANCE_DESIGN.md (VP agent +urn:flair-gg:vp:flair-gg-vp-server+,
    # PROV for retrieval and derivation), with one change Mark Wilkinson
    # made on 2026-12-10: these are stored in the LDP, so +this+ is the
    # nanopub's own LDP URL and resolves.
    class Nanopub
      NP = RDF::Vocabulary.new('http://www.nanopub.org/nschema#')
      PROV = RDF::Vocab::PROV
      DCT = RDF::Vocab::DC
      DCAT = RDF::Vocab::DCAT
      VP_AGENT = RDF::URI('urn:flair-gg:vp:flair-gg-vp-server')
      VP_VERSION = File.read(File.expand_path('../../../VERSION', __dir__)).strip

      attr_reader :this, :sub

      # @param uri [String] the nanopub's own IRI
      # @param sub [String] prefix for its graphs and nodes. The default
      #   +uri#+ suits one nanopub per file; when several share a file,
      #   +uri+ is already a fragment (+file.nq#np1+), so pass +file.nq#np1-+.
      def initialize(uri, sub: "#{uri}#")
        @this = RDF::URI(uri)
        @sub = RDF::Vocabulary.new(sub)
        @repository = RDF::Repository.new
        head
      end

      def assertion(subject, predicate, object)
        add(subject, predicate, object, @sub.assertion)
      end

      def provenance(subject, predicate, object)
        add(subject, predicate, object, @sub.provenance)
      end

      def pubinfo(subject, predicate, object)
        add(subject, predicate, object, @sub.pubinfo)
      end

      # Creator (the VP and its version) and creation time.
      def stamp(created)
        pubinfo(@this, DCT.creator, VP_AGENT)
        pubinfo(@this, DCT.created, RDF::Literal::DateTime.new(created))
        pubinfo(VP_AGENT, DCT.hasVersion, VP_VERSION)
      end

      def to_trig
        RDF::TriG::Writer.buffer(prefixes: prefixes) { |writer| writer << @repository }
      end

      # N-Quads has no prefixes, so several nanopubs' output can simply be
      # joined into one file.
      def to_nquads
        RDF::NQuads::Writer.buffer { |writer| writer << @repository }
      end

      private

      def head
        add(@this, RDF.type, NP.Nanopublication, @sub.Head)
        add(@this, NP.hasAssertion, @sub.assertion, @sub.Head)
        add(@this, NP.hasProvenance, @sub.provenance, @sub.Head)
        add(@this, NP.hasPublicationInfo, @sub.pubinfo, @sub.Head)
      end

      def add(subject, predicate, object, graph)
        object = RDF::Literal(object) unless object.is_a?(RDF::Term)
        @repository << RDF::Statement(subject, predicate, object, graph_name: graph)
      end

      def prefixes
        { this: @this.to_s, sub: "#{@this}#", np: NP.to_s, prov: PROV.to_s, dct: DCT.to_s, dcat: DCAT.to_s,
          xsd: RDF::XSD.to_s, rdfs: RDF::RDFS.to_s }
      end
    end
  end
end
