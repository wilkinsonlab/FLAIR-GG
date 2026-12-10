require 'json'
require 'rest-client'

module McpTools
  # Building blocks of {CollectionTiming}: one module per data source
  # (iNaturalist, GBIF, the FLAIR-GG banks) plus the chart.
  module Timing
    # JSON over HTTP for the outside APIs, with the timeouts and
    # User-Agent every call to them should carry.
    module Http
      USER_AGENT = 'FLAIR-GG-VP (https://vp.linkeddata.systems; collection_timing MCP tool)'.freeze
      TIMEOUT = 30

      module_function

      # @param params [Hash] an Array value becomes a repeated parameter
      #   (+a=1&a=2+, as GBIF expects), not RestClient's default +a[]=1+
      # @return [Object] the parsed JSON body
      # @raise [RestClient::Exception, JSON::ParserError] on failure
      def get_json(url, params = {})
        pairs = params.flat_map { |key, value| Array(value).map { |v| [key, v] } }
        response = RestClient::Request.execute(
          method: :get, url: url, timeout: TIMEOUT,
          headers: { params: RestClient::ParamsArray.new(pairs), accept: :json, user_agent: USER_AGENT }
        )
        JSON.parse(response.body)
      end
    end
  end
end
