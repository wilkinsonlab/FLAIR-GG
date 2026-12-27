require 'csv'
require 'rest-client'
require 'securerandom'
require 'json'
require_relative '../provenance/ldp_store'

# Saves the federated results (provider endpoint => response body) in the LDP
# under a random key, the user's "secret key".
# @return [String, nil] their public URL (LDP_PUBLIC_URL); nil if the LDP refused them
def process_and_upload_output(results:)
  key = SecureRandom.uuid # => "96b0a57c-d9ae-453f-b56f-3b154eb10cda"
  location = Provenance::LdpStore.put(key, results.to_json, 'application/json')
  warn "LOCATION #{location}"
  location
rescue StandardError => e
  warn "could not save the results in the LDP: #{e.class}: #{e.message}"
  nil
end
