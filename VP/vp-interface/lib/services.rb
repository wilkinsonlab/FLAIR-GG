# frozen_string_literal: false

require 'openapi3_parser'
require 'cgi'
require 'rest-client'
require 'json'
require 'uri'

class ServiceCollection
  attr_accessor :endpoint, :servicetype, :servicelabel, :allservices, :warnings, :escapedtype

  def initialize(endpoint:, servicetype:)
    @endpoint = endpoint
    @servicetype = servicetype # this is the URI of the service type
    @servicelabel = ontology_annotations uri: servicetype
    @escapedtype = CGI.escape(servicetype)
    @allservices = []
    @warnings = []

    collect_similar_services
  end

  def collect_similar_services
    warn 'in collect similar services'
    results = VP.collect_similar_services_query(endpoint: VPConfig::FDPSPARQL, termuri: servicetype)

    results.each do |result|
      service = Service.new(contact: result[:contact].to_s, title: result[:title].to_s,
                            openapi: result[:openapi].to_s,
                            endpoint: result[:endpoint].to_s)
      # Always listed, matched or not: execution hits `service.endpoint` (the
      # DCAT-registered URL) directly, never anything derived from the
      # OpenAPI match, so a mismatch can't make execution use the wrong URL.
      # What a mismatch DOES mean: `service.paths` stays empty, so this
      # service contributes no parameters of its own to the execution form
      # (see #gather_common_parameters) - it may fail if it needs parameters
      # no other matched provider of this type also needs. That's a real,
      # useful signal (has caught genuine cross-partner miswiring before),
      # so it's still recorded as a warning - just no longer used to hide
      # the provider entirely, since a legitimate provider whose real
      # endpoint can't be expressed as a single non-templated OpenAPI path
      # (e.g. one with a path variable) would otherwise be indistinguishable
      # from an actually-broken one, and both would vanish identically.
      @allservices << service
      unless service.successful
        @warnings << "The endpoint for #{service.contact} (#{service.endpoint}) in the DCAT did not match any endpoint in the OpenAPI YAML - its parameters could not be verified. It is still listed below, but may fail if it requires parameters not shared by other matched providers of this service type." # rubocop:disable Layout/LineLength
      end
    end
  end

  def gather_common_parameters(method:)
    # method is "get" or "post"
    commonparams = {}
    @allservices.each do |service|
      service.paths.each_key do |fullpath|
        params = service.retrieve_parameters(fullpath: fullpath, operation: method)
        # params[param_name] = Openapi3Parser::Node::Parameter
        params.each_key do |paramname|
          warn "found #{paramname}"
          warn "already found #{paramname} - now overwriting" if commonparams[paramname]
          commonparams[paramname] = params[paramname]
        end
      end
    end
    commonparams
  end

  # "title": {
  #   "string": "Beacon2 v4  Individuals search of the DPP",
  # },
  # "openapi": {
  #   "value": "http://fairdata.services:10004/openapi.json",
  # },
  # "endpoint": {
  #   "value": "http://fairdata.services:10004/individuals",
  # },
  # "contact": {
  #   "value": "https://fairdata.systems",
  # },
  # "paths": {
  #   "http://fairdata.services:10004/individuals": {
  #     "get": null,
  #     "post": [
  #       [
  #         "summary",
  #         "Individuals Counts"
  #       ],
  #       [
  #         "operationId",
  #         "individuals_counts_individuals_post"
  #       ],
  def minimize_service_collection(commongetparams:, commonpostparams:)
    collection = {}
    commonget = {}
    commonpost = {}
    # "servicetype": "https://w3id.org/ejp-rd/vocabulary#VPBeacon2_individuals_4",
    # "servicelabel": "VPBeacon2_individuals_4",
    collection['servicetype'] = servicetype
    collection['servicelabel'] = servicelabel
    services = []
    allservices.each do |s| # Service Object!
      paths = {}
      title = s.title
      openapi = s.openapi
      endpoint = s.endpoint
      contact = s.contact
      s.paths.each_key do |fullpath|
        paths[fullpath] = {}
        paths[fullpath]['get'] = ('found' if s.paths[fullpath][:get])
        paths[fullpath]['post'] = ('found' if s.paths[fullpath][:post])
      end
      services << { 'title' => title, 'openapi' => openapi, 'endpoint' => endpoint, 'contact' => contact,
                    'paths' => paths, 'verified' => s.successful }
    end
    collection['services'] = services

    commongetparams.each do |paramname, param|
      commonget[paramname] = { 'example' => Service.parameter_example(param) }
    end

    commonpostparams.each do |paramname, _param|
      commonpost[paramname] = { 'example' => '{"YourJSON": "GoesHere"}' }
    end

    collection['commongetparams'] = commonget
    collection['commonpostparams'] = commonpost

    collection # this is the minimized collection
  end
end

class Service
  attr_accessor :contact, :title, :openapi, :endpoint, :apiobject, :base, :paths, :escapedendpoint, :successful

  def initialize(contact:, title:, openapi:, endpoint:)
    # NOTE: - this object is initialitzed with the endpoint that is in the FDP Service record
    # therefore, when we retrieve the openAPI document, we scan it for ONLY that endpoint!
    @title = title # title of service from FDP
    @openapi = openapi # URL of yaml
    @endpoint = endpoint # URL
    @escapedendpoint = CGI.escape(endpoint)
    @contact = contact # contact of service from FDP
    @paths = {} # in the end, this will have exactly one entry... so it probably shouldn't have been plural paths....
    @successful = false # we are only successful if we eventually find the right path in the openAPI to match the FDP
    @apiobject = retrieve_endpoint(openapi: @openapi) # this will fill the @paths with a [:get] and [:post]
  end

  def retrieve_endpoint(openapi:)
    warn "retrieving #{openapi}"
    begin
      # Fetch the spec locally, bypassing SSL cert issues on remote FAIR Data Point servers
      raw = RestClient::Request.execute(method: :get, url: openapi, verify_ssl: OpenSSL::SSL::VERIFY_NONE).body
      content_type = begin
        JSON.parse(raw) && 'application/json'
      rescue JSON::ParserError
        'application/yaml'
      end
      # POST to local converter container (avoids the remote converter's SSL trust restrictions)
      resp = RestClient.post('http://swagger-converter:8080/api/convert', raw, content_type: content_type).body
    rescue StandardError => e
      self.successful = false
      warn "couldn't convert #{openapi}: #{e.message}"
      return nil
    end

    warn resp
    # converter makes a mess of the URLs together with the grlc output... munge it
    j = JSON.parse(resp)
    j['servers'].each do |s|
      s['url'].gsub!(%r{/$}, '')
      s['url'].gsub!(%r{^//}, 'http://')
    end
    resp = j.to_json # back to json for the openapi3
    begin
      api = Openapi3Parser.load(resp)
    rescue StandardError
      self.successful = false
      warn "couldn't parse openapi document at #{openapi}"
      return nil
    end

    # we are now scanning for the endpoint that was referenced in the FDP.
    # if we don't find it, we fail! (politely!)
    # need to deal with http vs https, since they get messed up in the openAPI3 conversion
    endpointsuffix = @endpoint.to_s.gsub(/https?:/, '')

    api.paths.each do |path, pathitem|
      warn "path #{path}"
      base = pathitem.servers.first.url
      fullpath = base + path
      fullpathsuffix = fullpath.gsub(/https?:/, '')
      warn "testing #{fullpathsuffix} against #{endpointsuffix}|"
      unless fullpathsuffix == endpointsuffix # compare it to the endpoint that was in the FDP
        warn 'TEST FAILED'
        next
      end

      get = pathitem.get #  Openapi3Parser::Node::Operation or nil
      post = pathitem.post #  Openapi3Parser::Node::Operation or nil

      @paths[fullpath] = {} unless @paths[fullpath] # initialize
      warn "\n\ninitializing with get: #{get}  and post #{post}\n"
      @paths[fullpath] = { get: get, post: post }
      self.successful = true
      break
    end
    api
  end

  def retrieve_parameters(fullpath:, operation:)
    # warn "retrieving fullpath #{fullpath} operation #{operation} from #{@paths.inspect}"
    params = {}
    get_or_post = @paths[fullpath][operation.to_sym]
    return params unless get_or_post # if there's no match, return empty hash

    if operation.downcase == 'post'
      json_request_body = get_json_request(request_body: get_or_post.request_body)
      params['_request_body'] = json_request_body
    end

    get_or_post.parameters.each do |param|
      warn "loading #{param.name}"
      params[param.name] = param # responds to "in", "name", "description", "schema.example", "schema.type"
    end
    # warn "\n\nFINAL #{params.inspect}\n\n"
    params
  end

  def get_json_request(request_body:)
    # CHECK POST!
    # pathitem.post.request_body.content
    # ["application/json",
    # Openapi3Parser::Node::MediaType(#/paths/~1individuals/post/requestBody/content/application~1json)]
    # This call generates a list of lists, with the first element being the media type

    # pathitem.post.request_body.content.first[1].schema.example
    # the [1] here is electing the node, which then has the schema and the example
    request_body.content.each do |mediatype, node|
      next unless mediatype == 'application/json'

      return node
    end
  end

  def self.execute_post(endpoint:, body:, auth_key: nil, accept: :json)
    warn "POSTING: #{body}"
    # example data for beacon {"meta":{"apiVersion":"v0.2"},"query":{"filters":[{"id":["ordo:Orphanet_730"]}]}}
    begin
      result = RestClient::Request.execute(
        method: :post,
        url: endpoint,
        payload: body['_request_body'],
        headers: {
          content_type: :json,
          accept: accept
          # "auth-key" => ""
        }
      )
    rescue StandardError => e
      warn "couldn't execute POST service at #{endpoint}\n #{e.inspect}"
      result = nil
    end
    result
  end

  # The text a form field starts with: the parameter's example, else its
  # default, written as the user would type it. Examples in an OpenAPI
  # document may be numbers, lists or objects, not only strings (the
  # Germplasm.NET tools give lists such as ["Burgos", "Albacete"]); lists and
  # objects are written as JSON. Empty when neither has anything to show.
  #
  # @param schema [Openapi3Parser::Node::Schema, nil] the parameter's schema
  # @param pretty [Boolean] lay JSON out on several lines (a request body)
  # @return [String]
  def self.example_text(schema, pretty: false)
    %w[example default].each do |field|
      next unless schema.respond_to?(field)

      text = form_text(schema.public_send(field), pretty: pretty)
      return text if text.match?(/\w/)
    end
    ''
  end

  # The form text for a query parameter. Its schema sits either under
  # +schema+ or, for a JSON-valued parameter (a list of objects, say), under
  # +content+ application/json, as OpenAPI 3 describes those. Empty when the
  # provider's document is invalid there: one bad schema must not break the
  # whole form.
  #
  # @param param [Openapi3Parser::Node::Parameter]
  # @return [String]
  def self.parameter_example(param)
    schema = param.schema
    schema ||= param.content['application/json']&.schema if param.respond_to?(:content) && param.content
    example_text(schema)
  rescue Openapi3Parser::Error => e
    warn "no example for parameter #{param.name}: #{e.message}"
    ''
  end

  def self.form_text(value, pretty:)
    case value
    when nil then ''
    when String then value
    when Hash, Array then pretty ? JSON.pretty_generate(value) : JSON.generate(value)
    else value.to_s
    end
  end

  # A provider's service failing in one of these ways is reported on the
  # results page, not allowed to fail the whole run: one provider down must
  # not hide the other providers' answers.
  FAILURES = [RestClient::Exception, SocketError, SystemCallError].freeze

  # What to tell the user about a failed call: the service's own message
  # when it sent one (a JSON {"error": "..."}, as Germplasm.NET's tools do),
  # or else what happened.
  # @param error [Exception] one of FAILURES
  def self.failure_text(endpoint, error)
    host = URI(endpoint.to_s).host || endpoint.to_s
    response = error.respond_to?(:response) ? error.response : nil
    return "#{host} did not answer (#{error.class})" unless response

    own_error_message(response.body) || "#{host} answered HTTP #{error.http_code}"
  end

  def self.own_error_message(body)
    parsed = JSON.parse(body.to_s)
    message = parsed['error'] if parsed.is_a?(Hash)
    message if message.is_a?(String) && !message.strip.empty?
  rescue JSON::ParserError
    nil
  end

  def self.execute_get(endpoint:, params:, auth_key: nil, accept: '*/*')
    cleaned = {}
    params.each do |key, val|
      val.gsub!(/\r?\n/, ' ')
      cleaned[key] = val
    end

    # begin
    RestClient::Request.execute(
      method: :get,
      url: endpoint,
      headers: {
        params: cleaned,
        accept: accept
        # "auth-key" => ""
      }
    )
    # rescue  => e
    #  warn "couldn't execute GET service at #{endpoint}\n #{e.inspect}"
    #  result = nil
    # end
  end
end
