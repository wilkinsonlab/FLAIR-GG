# frozen_string_literal: false

require 'linkeddata'
require 'digest'
require 'restclient'
require 'json'
require 'uri'
require 'fileutils'
require 'require_all'

require_rel 'ontologyservers'
require_rel 'serviceoutput_processers'
require_rel 'discoverable'
require_rel 'homepages'
require_rel 'common_queries'
require_relative 'fdp_index_client'

class VP
  attr_accessor :networkgraph, :vpconfig, :fdps, :aboutme

  @@thisvp = ''

  def initialize(config: vpconfig)
    @vpconfig = config # my configuration
    @networkgraph = RDF::Graph.new # the full network of FDP triples
    @fdps = [] # the FDPs that I know
    @aboutme = [] # the list of keywords for the word cloud
    # load_fdps_from_cache
    @@thisvp = self
  end

  def self.current_vp
    @@thisvp
  end

  def load_fdps_from_cache
    Dir['./cache/*.marsh'].reject { |f| File.directory? File.join('./cache/', f) }.each do |marsh|
      fdp = FDP.load_from_cache(vp: self, marshalled: marsh)
      add_fdp(fdp: fdp)
    end
  end

  def add_fdp(fdp:)
    warn "fdp graph size #{fdp.graph.size}"
    @networkgraph << fdp.graph.statements
    warn "network graph size #{@networkgraph.size}"
    @fdps << fdp
  end

  def self.restart
    f = open('./cache/REFRESHING', 'w') # multiple browser calls are a problem!
    f.puts 'REFRESHING'
    f.close

    fdpsites = VPConfig::FDPSITES # current sites
    fdpsites.each do |fdp_address| # one for every active FDP site
      warn "deleting #{fdp_address}"
      hexaddress = Digest::SHA256.hexdigest fdp_address
      FileUtils.rm_f("./cache/#{hexaddress}.marsh") # clear existing cache
    end

    Discoverable.clear # forget the resources seen so far, so all of them are read from the index again
    vp = VP.new(config: VPConfig.new) # refresh from index

    fdpsites = VPConfig::FDPSITES # new set of sites
    fdpsites.each do |fdp_address| # one for every active FDP site
      warn "working with #{fdp_address}"
      fdp = FDP.new(address: fdp_address)
      fdp.freezeme
      vp.add_fdp(fdp: fdp)
    end
    FileUtils.rm_f('./cache/REFRESHING')
    @@thisvp = vp # set current VP to class variable
  end

  def get_resources # rubocop:disable Naming/AccessorMethodName
    find_discoverables # things that have been flagged as "VPDiscoverable"
  end

  def find_discoverables
    # warn "network graph size #{networkgraph.size}"
    results = find_discoverables_query(endpoint: VPConfig::FDPSPARQL)
    # warn "find disc results #{results.inspect}"
    discoverables = build_from_results(results: results)
    warn 'DISCOVERABLES', discoverables
    discoverables
  end

  def keyword_search_shell(keyword:)
    warn "in keyword search now\n\n\n"
    keyword_search(keyword: keyword)
  end

  def ontology_search_shell(term:)
    warn 'in ontology search shell'
    ontology_search(uri: normalize_ontology_term(term))
  end

  # Accepts either a full HTTP URI or a prefixed CURIE (e.g. +edam:format_3790+)
  # and strips any non-HTTP prefix, since the search only matches full URIs.
  def normalize_ontology_term(term)
    term = term.to_s.strip
    term =~ /^http/ ? term : term.gsub(/\S+:/, '')
  end

  def keyword_search(keyword: '')
    keyword = keyword.downcase
    results = find_discoverables_query(endpoint: VPConfig::FDPSPARQL, keyword: keyword)
    discoverables = build_from_results(results: results)
    warn discoverables
    discoverables
  end

  def ontology_search(uri: '')
    results = find_discoverables_query(endpoint: VPConfig::FDPSPARQL, uri: uri)
    discoverables = build_from_results(results: results)
    warn discoverables
    discoverables
  end

  def verbose_annotations
    words = []
    results = verbose_annotations_query(endpoint: VPConfig::FDPSPARQL)

    results.each do |res|
      uri = res[:annot].to_s
      word = ontology_annotations(uri: uri)
      next unless word
      next if word.empty?

      words << word.capitalize
    end
    # end of taxonomy parser

    warn "\n\nSWITCH TO KEYWORDS\n\n"
    results = keyword_annotations_query(endpoint: VPConfig::FDPSPARQL)
    results.each do |res|
      next if res[:kw].to_s.empty?

      words << res[:kw].to_s.capitalize
    end
    words.compact!
    warn "PROVIDER WORDS:  #{words}"
    words
  end

  def collect_data_services
    if File.exist?('./cache/servicetypes.json')
      services = thaw_servicetypes
    else
      warn 'in collect data services'
      results = collect_data_services_query(endpoint: VPConfig::FDPSPARQL)
      # warn "collect data services results #{results.inspect}  \n\n"

      prehash = {}
      results.each do |r|
        type = r[:type].to_s
        warn "checking type #{type}"
        next if prehash[type] # already known

        warn "subject type #{type}"
        kw = ontology_annotations(uri: type)
        prehash[type] = kw
      end
      services = prehash.map { |k, v| [k, v] } # remove trailing space and turn into array
      freeze_servicetypes(types: services)
    end
    services
  end

  # Invalidates the service-type cache and rebuilds it from the live network.
  def refresh_service_types
    FileUtils.rm_f('./cache/servicetypes.json')
    collect_data_services
  end

  def retrieve_sevices(termuri:)
    # termuri  the URI of the service type
    contenttype = guess_best_content_type(termuri: termuri)
    # hand off to services_functions
    servicecollection = ServiceCollection.new(endpoint: VPConfig::FDPSPARQL, servicetype: termuri)
    commongetparams = servicecollection.gather_common_parameters(method: 'get')
    commonpostparams = servicecollection.gather_common_parameters(method: 'post')
    [servicecollection, commongetparams, commonpostparams, contenttype]
  end

  def guess_best_content_type(termuri:)
    mapping = { 'http://edamontology.org/format_3790' => 'text/csv' }
    mapping[termuri] || '*/*'
  end

  # Turns a service name/URI into the filename-safe label used both to name
  # the uploaded Jupyter notebook and (via #notebook_url) to link to it.
  def build_service_label(name)
    name.to_s.downcase.gsub(/\s+/, '_')
  end

  # URL of the analytics (by default FLAIR-GG-Analytics JupyterLab) notebook for a given service
  # label, or nil when the deployment has none (VPNOTEBOOK_URL set empty; see Branding).
  def notebook_url(servicelabel)
    Branding.notebook_url(servicelabel)
  end
  # 28b2cb8a656a0b9fdbd385d6e86e691f9ccff2f4c8605026c5bfbb2b1d36b4b5

  def execute_data_services(params:)
    endpoints = params.delete('endpoint') # returns an array of endpoints from the checkboxes
    return [nil, nil] unless endpoints # if there are no endpoints checked

    servicetype = CGI.unescape(params['servicetype'].to_s)
    check_registered!(servicetype: servicetype, endpoints: unescaped(endpoints))
    accept = params.delete('accept')
    results = {}
    errors = {}
    calls = []
    endpoints.each do |ep|
      endpoint = CGI.unescape(ep)
      result, call = if params['_request_body']
                       ServiceNanopubs.record(endpoint: endpoint, method: 'POST',
                                              request: posted_body(params)) do
                         Service.execute_post(endpoint: endpoint, body: params)
                       end
                     else
                       ServiceNanopubs.record(endpoint: endpoint, method: 'GET', request: -> { params.to_json }) do
                         Service.execute_get(endpoint: endpoint, params: params, accept: accept)
                       end
                     end
      calls << call
      results[endpoint] = result.body if result
    rescue *Service::FAILURES => e
      errors[endpoint] = source_failed(endpoint, e)
    end
    downloadlocation = save_results(results)
    nanopubs = publish_service_nanopubs(location: downloadlocation, results: results, calls: calls,
                                        servicetype: servicetype)
    # LDP URLs of the results and of their nanopubs (nil if not saved), and
    # the providers that failed, each with what went wrong.
    [downloadlocation, results, nanopubs, errors]
  end

  # The web form's endpoint checkboxes, as URLs.
  def unescaped(endpoints)
    Array(endpoints).map { |ep| CGI.unescape(ep.to_s) }
  end

  # A provider that failed is left out of the saved results and the
  # nanopubs (they record answers), and reported to the user instead.
  # @return [String] what went wrong, for the results page
  def source_failed(endpoint, error)
    warn "data service #{endpoint} failed: #{error.class}: #{error.message}"
    Service.failure_text(endpoint, error)
  end

  # Saves the answers that came back; nothing, when every provider failed.
  # @return [String, nil] where they were saved
  def save_results(results)
    return nil if results.empty?

    process_and_upload_output(results: results) # in serviceoutput_processors/general.rb
  end

  # The JSON API's way of running services: the same calls, saved results and nanopubs as the web
  # form ({#execute_data_services}).
  # @return [Array] the LDP URL of the results (nil if not saved), the results keyed by endpoint, the
  #   providers that failed, and the LDP URL of the nanopubs (nil if not saved)
  def execute_data_services_api(json:)
    # {uri: serviceuri,
    #  _request_body: {json: data},   # optional; triggers POST if present
    #  service_list: [endpoint, endpoint, endpoint]
    # }
    check_registered!(servicetype: json['uri'], endpoints: json['service_list'])
    results = {}
    errors = {}
    accept = json['accept']
    json.delete 'accept'

    calls = []
    json['service_list'].each do |ep|
      result, call = if json['_request_body']
                       ServiceNanopubs.record(endpoint: ep, method: 'POST',
                                              request: posted_body(json['_request_body'])) do
                         Service.execute_post(endpoint: ep, body: json['_request_body'], accept: accept)
                       end
                     else
                       ServiceNanopubs.record(endpoint: ep, method: 'GET', request: '{}') do
                         Service.execute_get(endpoint: ep, params: {}, accept: accept)
                       end
                     end
      calls << call
      results[ep] = result.body if result
    rescue *Service::FAILURES => e
      errors[ep] = source_failed(ep, e)
    end
    downloadlocation = save_results(results)
    nanopubs = publish_service_nanopubs(location: downloadlocation, results: results, calls: calls,
                                        servicetype: json['uri'])
    [downloadlocation, results, errors, nanopubs]
  end

  # A request to run services that is refused before anything is called.
  # +status+ is the HTTP status of the answer: 400 for the request, 503 when the index can't be asked.
  class RequestRefused < StandardError
    attr_reader :status

    def initialize(message, status: 400)
      super(message)
      @status = status
    end
  end

  # The VP runs only what the network has registered, so that it can't be used to call any URL
  # it is given: the service type must be an IRI, and every endpoint must be the dcat:endpointURL
  # of a DataService of that type in the FDP Index, optionally followed by query parameters (a GET's
  # parameters). Called before any provider is called.
  # @raise [RequestRefused] when the request breaks those rules, or the index can't be asked
  def check_registered!(servicetype:, endpoints:)
    check_well_formed!(servicetype, endpoints)
    registered = registered_endpoints(servicetype)
    unknown = endpoints.reject { |ep| registered.any? { |r| registered_endpoint?(ep, r) } }
    return if unknown.empty?

    raise RequestRefused, "Not registered in the FDP Index as endpoints of #{servicetype}: #{unknown.join(', ')}. " \
                          'Nothing was called. Use the endpoints that retrieve-services lists for this type.'
  end

  # @raise [RequestRefused] for a service type that isn't an IRI, or no list of endpoints
  def check_well_formed!(servicetype, endpoints)
    unless servicetype.to_s.match?(%r{\Ahttps?://\S+\z}) && VP.safe_sparql_iri?(servicetype)
      raise RequestRefused, 'The service type ("uri") must be the IRI of a DataService type, as retrieve-services ' \
                            "gives it (e.g. http://edamontology.org/operation_3436); got #{servicetype.to_s.inspect}."
    end
    return if endpoints.is_a?(Array) && !endpoints.empty? && endpoints.all?(String)

    raise RequestRefused, 'The endpoints to call ("service_list") must be a list of one or more URLs.'
  end

  # @return [Array<String>] the endpoint URLs the FDP Index has for DataServices of this type
  # @raise [RequestRefused] (503) when the index doesn't answer
  def registered_endpoints(servicetype)
    VP.collect_similar_services_query(endpoint: VPConfig::FDPSPARQL, termuri: servicetype)
      .map { |row| row[:endpoint].to_s }
  rescue StandardError => e
    warn "could not ask the FDP Index for the endpoints of #{servicetype}: #{e.class}: #{e.message}"
    raise RequestRefused.new('The FDP Index could not be asked which endpoints are registered, so nothing ' \
                             'was called. Try again later.', status: 503)
  end

  # The registered URL itself, or it followed by query parameters.
  def registered_endpoint?(given, registered)
    return false if registered.empty?

    given == registered || given.start_with?(registered + (registered.include?('?') ? '&' : '?'))
  end

  # Saves the nanopubs for a DataService execution as <key>.nq next to the
  # results (see ServiceNanopubs). Never fails the execution: the results
  # are already saved, so an LDP or RDF error here is only logged.
  # @return [String, nil] the nanopubs' URL
  def publish_service_nanopubs(location:, results:, calls:, servicetype:)
    return nil unless location

    ServiceNanopubs.new(results_url: location, results_json: results.to_json, calls: calls,
                        servicetype: servicetype).publish
  rescue StandardError => e
    warn "could not save the DataService nanopubs for #{location}: #{e.class}: #{e.message}"
    nil
  end

  # What Service.execute_post sends as the payload, as text.
  def posted_body(body)
    sent = body.is_a?(Hash) ? body['_request_body'] : body
    sent.is_a?(String) ? sent : sent.to_json
  end

  def match_type_to_icon(type:)
    t = type.match(%r{[\#/](\w+?)$})[1].downcase.to_sym # anchor to end to capture last / or #
    # warn "matching icon #{t}\n\n"
    hash = {
      biobank: 'biobank.svg',
      catalog: 'catalog.svg',
      dataservice: 'dataservice.svg',
      distribution: 'distribution.svg',
      dataset: 'dataset.svg',
      patientregistry: 'registry.svg'
    }
    return hash[t] if hash[t]

    'unknown.svg'
  end

  def build_from_results(results:)
    discoverables = []
    own_pages = Homepages.own_pages(results)
    contacts = Homepages.contact_pages(results) # one per resource, so a resource is listed once
    roots = Homepages.fdp_roots(results)
    @all_fdp_roots_for_build = nil # asked of the index at most once per build, only if needed
    one_row_per_resource(results).each do |result|
      #      warn "result is #{result.inspect}"
      # SELECT DISTINCT
      # ?resource ?fdp
      # ?resourceName ?resourceTypeURI ?ServiceType
      # ?ResourceType ?resourceCreated
      # ?resourceUpdated ?resourceHomepage
      # ?resourceDescription ?resourceLogo
      # ?publisherLogo

      next if result[:resourceTypeURI].to_s =~ /\#Resource/

      icon = match_type_to_icon(type: result[:resourceTypeURI].to_s)
      type = result[:resourceTypeURI].to_s
      typetag = type.match(%r{[\#/](\w+?)$})[1].downcase
      # if it is a dataservice without a service type, then it is a top level FDP
      next if typetag == 'dataservice' && result[:ServiceType].to_s.empty?

      discoverables << Discoverable.create_or_retrieve(
        source: contacts.fetch(result[:resource].to_s, ''), # its contact page; '' if none
        resource: result[:resource].to_s, # https://mylab.com/dist/1234231
        title: result[:resourceName].to_s, # my mock data
        type: type, # https://w3.org/#Distribution
        icon: icon, # whatever
        typetag: typetag,
        homepage: website_of(result[:resource].to_s, own_pages, roots)
      ) # Distribution
      # discoverables[contact] = [] unless discoverables[contact]
      # discoverables[contact] << { resource: result[:s].to_s, title: result[:title].to_s, type: result[:t].to_s, icon: icon } # rubocop:disable Layout/LineLength
    end
    # sort_discoverables(discoverables: discoverables)
    discoverables.uniq # a resource spans several rows (two landing pages, say): list it once
  end

  DCAT_CORE_TYPES = %w[Catalog Dataset Distribution DataService].map { |t| "http://www.w3.org/ns/dcat##{t}" }.freeze

  # The row that decides each resource's type (its tab): a resource with several types comes back on
  # several rows, in no set order. Prefer a DCAT core type (a Germplasm.NET map layer is a dcat:Dataset
  # and a MapLayer: it belongs under Datasets), and for a DataService a row with its service type.
  # Website and contact pages are read from all the rows (see Homepages).
  def one_row_per_resource(results)
    results.to_a.group_by { |row| row[:resource].to_s }.map do |_resource, rows|
      rows.find { |row| core_typed?(row) } || rows.find { |row| row[:resourceTypeURI].to_s !~ /\#Resource\z/ } ||
        rows.first
    end
  end

  def core_typed?(row)
    type = row[:resourceTypeURI].to_s
    DCAT_CORE_TYPES.include?(type) && (!type.end_with?('#DataService') || !row[:ServiceType].to_s.empty?)
  end

  # The address of a resource's "Website" link (see Homepages). +roots+ are
  # the FDP home pages found in the same results; when the resource lies
  # under none of them (search results do not include the FDPs), the FDP
  # home pages are asked of the index, once per call of build_from_results.
  def website_of(resource, own_pages, roots)
    own = own_pages[resource]
    return own if own
    return Homepages.website(resource, roots: roots) if Homepages.root_of(resource, roots)

    @all_fdp_roots_for_build ||= all_fdp_roots
    Homepages.website(resource, roots: @all_fdp_roots_for_build)
  end

  # @return [Array<String>] every registered FDP's home page; none if the index cannot say
  def all_fdp_roots
    Homepages.fdp_roots(
      fdp_homepages_query(endpoint: VPConfig::FDPSPARQL).map do |row|
        { resourceTypeURI: Homepages::FDP_TYPE, resourceHomepage: row[:resourceHomepage] }
      end
    )
  rescue StandardError => e
    warn "FDP home pages not available: #{e.message}"
    []
  end

  # ths might now be deprecated...
  def sort_discoverables(discoverables:)
    discoverables.each do |provider| # discoverables["banco"] = [{resource: http,  title: "hello", type: "dataset", icon: ico, contact: "banco"}, {resource: http ...}] # rubocop:disable Layout/LineLength
      sorted = discoverables[provider].sort_by { |s| s[:type] }
      discoverables[provider] = sorted
    end
    discoverables
  end
end
