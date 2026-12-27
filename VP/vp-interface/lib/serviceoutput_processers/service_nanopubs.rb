require 'digest'
require 'json'
require_relative '../provenance/ldp_store'
require_relative '../provenance/nanopub'

# Nanopublications for one DataService execution, saved next to its
# results in the LDP: the results are +<key>+ (JSON, provider endpoint =>
# response body, as before) and the nanopubs are +<key>.nq+.
#
# One nanopub per provider, so each bank is credited for its own answer.
# Same model as the Germplasm.NET MCP server's collection_timing: the
# assertion names the stored file by its SHA-256 and the provider's part of
# it by the SHA-256 of the bytes the provider sent; the provenance says what
# was asked of which endpoint and when; the pubinfo names the VP and its
# version. The VP stores each response unchanged, so there is no derivation
# activity.
class ServiceNanopubs
  PROV = Provenance::Nanopub::PROV
  DCT = Provenance::Nanopub::DCT
  DCAT = Provenance::Nanopub::DCAT

  # What the VP knows about one provider call.
  # @param body [String, nil] the response body; nil if the provider did not answer
  Call = Struct.new(:endpoint, :http_method, :request, :started, :finished, :status, :content_type, :body,
                    keyword_init: true)

  # Calls one provider and records the call.
  # @param method ['GET', 'POST']
  # @param request [String, #call] the query parameters or body sent, as
  #   text; a lambda is read after the call (Service.execute_get rewrites
  #   newlines in the parameters as it sends them)
  # @yieldreturn [RestClient::Response, nil] the provider's response
  # @return [Array(RestClient::Response, Call)]
  def self.record(endpoint:, method:, request:)
    started = Time.now.utc
    result = yield
    request = request.call if request.respond_to?(:call)
    call = Call.new(endpoint: endpoint, http_method: method, request: request, started: started,
                    finished: Time.now.utc, body: result&.body,
                    status: result&.code, content_type: result&.headers&.dig(:content_type))
    [result, call]
  end

  # @param results_url [String] where the results JSON was saved
  # @param results_json [String] the bytes saved there
  # @param calls [Array<Call>]
  # @param servicetype [String, nil] the DataService type's ontology URI
  def initialize(results_url:, results_json:, calls:, servicetype: nil)
    @results_url = RDF::URI(results_url)
    @results_json = results_json
    @calls = calls
    @servicetype = servicetype.to_s.empty? ? nil : RDF::URI(servicetype)
    @key = results_url.to_s.split('/').last
  end

  def file_name
    "#{@key}.nq"
  end

  # @return [String] the nanopubs' URL in the LDP
  # @raise [RestClient::Exception, StandardError] if the LDP refuses the file
  def publish
    Provenance::LdpStore.put(file_name, to_nquads, 'application/n-quads')
  end

  def to_nquads
    nanopubs.map(&:to_nquads).join
  end

  # @return [Array<Provenance::Nanopub>] one per provider call
  def nanopubs
    file = Provenance::LdpStore.url_for(file_name)
    @calls.each_with_index.map do |call, i|
      pub = Provenance::Nanopub.new("#{file}#np#{i + 1}", sub: "#{file}#np#{i + 1}-")
      describe_results(pub)
      call.body ? describe_response(pub, call) : describe_silence(pub, call)
      retrieval(pub, call)
      pub.stamp(call.finished)
      pub.pubinfo(pub.this, DCT.rights, licence_note)
      pub
    end
  end

  private

  def describe_results(pub)
    pub.assertion(@results_url, RDF.type, DCAT.Distribution)
    pub.assertion(@results_url, DCT.format, 'application/json')
    pub.assertion(@results_url, DCT.identifier, "sha256:#{Digest::SHA256.hexdigest(@results_json)}")
    pub.assertion(@results_url, DCT.title, 'FLAIR-GG VP DataService results, keyed by provider endpoint')
  end

  def describe_response(pub, call)
    response = pub.sub.response
    pub.assertion(@results_url, DCT.hasPart, response)
    pub.assertion(response, RDF.type, PROV.Entity)
    pub.assertion(response, DCT.isPartOf, @results_url)
    pub.assertion(response, DCT.source, RDF::URI(call.endpoint))
    pub.assertion(response, DCT.format, call.content_type) if call.content_type
    pub.assertion(response, DCT.identifier, "sha256:#{Digest::SHA256.hexdigest(call.body)}")
    pub.assertion(response, RDF::RDFS.comment,
                  "The value under the key \"#{call.endpoint}\" in the results file, exactly as the provider " \
                  'sent it.')
  end

  def describe_silence(pub, call)
    pub.assertion(@results_url, RDF::RDFS.comment,
                  "#{call.endpoint} did not answer; the results file has no value for it.")
  end

  def retrieval(pub, call)
    activity = pub.sub.retrieval
    endpoint = RDF::URI(call.endpoint)
    pub.provenance(pub.sub.assertion, PROV.wasGeneratedBy, activity)
    pub.provenance(pub.sub.assertion, PROV.wasDerivedFrom, endpoint)
    pub.provenance(activity, RDF.type, PROV.Activity)
    pub.provenance(activity, PROV.startedAtTime, RDF::Literal::DateTime.new(call.started))
    pub.provenance(activity, PROV.endedAtTime, RDF::Literal::DateTime.new(call.finished))
    pub.provenance(activity, PROV.wasAssociatedWith, Provenance::Nanopub::VP_AGENT)
    pub.provenance(activity, PROV.used, endpoint)
    pub.provenance(activity, PROV.used, @servicetype) if @servicetype
    pub.provenance(activity, DCT.description,
                   "FLAIR-GG VP DataService execution: #{call.http_method} #{call.endpoint}; the response is " \
                   'stored unchanged')
    pub.provenance(endpoint, RDF::RDFS.comment, "DataService #{outcome(call)}")
    request(pub, activity, call)
  end

  # Names the FDP Index this VP is configured with (FDPINDEX), not FLAIR-GG's: the same VP serves
  # other networks (e.g. SIMPATHIC's index).
  def licence_note
    index = VPConfig::FDPINDEX.to_s.strip
    where = index.empty? ? 'the FDP Index' : "the FDP Index at #{index}"
    "The provider's response keeps the provider's own licence (see its DataService record in #{where})."
  end

  def outcome(call)
    return 'did not answer' unless call.body

    "answered with HTTP #{call.status} (#{call.content_type || 'no content type'}, #{call.body.bytesize} bytes)"
  end

  def request(pub, activity, call)
    req = pub.sub.request
    pub.provenance(activity, PROV.used, req)
    pub.provenance(req, RDF.type, PROV.Entity)
    pub.provenance(req, DCT.format, 'application/json')
    pub.provenance(req, DCT.description,
                   call.http_method == 'POST' ? 'the request body sent' : 'the query parameters sent, as JSON')
    pub.provenance(req, RDF.value, call.request.to_s)
  end
end
