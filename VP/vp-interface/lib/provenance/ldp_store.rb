require 'rest-client'

module Provenance
  # Writes files to the FLAIR-GG LDP (Virtuoso WebDAV): the VP's federated
  # query results and their nanopubs. Files there are publicly readable by
  # URL; the names are random UUIDs.
  #
  # Two addresses: the VP writes to LDP_HOST, which may be one only this
  # server can reach (e.g. http://ldp:8890), while every URL it hands out or
  # writes into a nanopub starts with LDP_PUBLIC_URL (default: LDP_HOST).
  module LdpStore
    FOLDER = '/DAV/home/LDP/FLAIR/'.freeze
    TIMEOUT = 60

    module_function

    def configured?
      !(VPConfig::LDP_HOST.to_s.empty? || VPConfig::LDP_USERNAME.to_s.empty?)
    end

    # @return [String] the file's public URL, before or after it is written
    def url_for(name)
      "#{public_base}#{FOLDER}#{name}"
    end

    # @return [String] where the VP writes the file
    def write_url_for(name)
      "#{write_base}#{FOLDER}#{name}"
    end

    # A URL on the write address, as the public sees it; any other URL unchanged.
    # @return [String]
    def public_url(url)
      url = url.to_s
      return url if write_base.empty?
      return public_base + url.delete_prefix(write_base) if url == write_base || url.start_with?("#{write_base}/")

      url
    end

    # @return [String] the file's public URL
    # @raise [RestClient::Exception, StandardError] if the LDP refuses it
    def put(name, body, content_type)
      url = write_url_for(name)
      response = RestClient::Request.execute(
        method: :put, url: url, payload: body, timeout: TIMEOUT,
        headers: { content_type: content_type },
        user: VPConfig::LDP_USERNAME, password: VPConfig::LDP_PASSWORD
      )
      public_url(response.headers[:location] || url)
    end

    def write_base
      VPConfig::LDP_HOST.to_s.chomp('/')
    end

    def public_base
      (VPConfig::LDP_PUBLIC_URL || VPConfig::LDP_HOST).to_s.chomp('/')
    end
  end
end
