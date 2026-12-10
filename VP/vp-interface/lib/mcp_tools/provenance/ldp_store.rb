require 'rest-client'

module McpTools
  module Provenance
    # Writes files to the FLAIR-GG LDP (Virtuoso WebDAV), in the same
    # folder and the same way as the VP's federated query results
    # (+process_and_upload_output+). Files there are publicly readable by
    # URL; the names are random UUIDs.
    module LdpStore
      FOLDER = '/DAV/home/LDP/FLAIR/'.freeze
      TIMEOUT = 60

      module_function

      def configured?
        !(VPConfig::LDP_HOST.to_s.empty? || VPConfig::LDP_USERNAME.to_s.empty?)
      end

      # @return [String] where the file will be (before it is written)
      def url_for(name)
        "#{VPConfig::LDP_HOST.to_s.chomp('/')}#{FOLDER}#{name}"
      end

      # @return [String] the file's URL
      # @raise [RestClient::Exception, StandardError] if the LDP refuses it
      def put(name, body, content_type)
        url = url_for(name)
        response = RestClient::Request.execute(
          method: :put, url: url, payload: body, timeout: TIMEOUT,
          headers: { content_type: content_type },
          user: VPConfig::LDP_USERNAME, password: VPConfig::LDP_PASSWORD
        )
        response.headers[:location] || url
      end
    end
  end
end
