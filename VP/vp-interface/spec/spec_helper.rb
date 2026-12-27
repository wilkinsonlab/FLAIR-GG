ENV['SINATRA_ENV'] = 'test'
ENV['RACK_ENV'] = 'test'

# Dummy config so VPConfig can boot without touching real infrastructure.
# Specs never talk to these hosts for real - see WebMock.disable_net_connect!
# below - they only exist so VPConfig's presence/format checks pass.
ENV['FDPINDEX'] ||= 'http://fdpindex.test'
ENV['FDPSPARQL'] ||= 'http://fdpindex.test/search/sparql'
ENV['FDPINDEX_API_TOKEN'] ||= 'test-token'
ENV['LDP_HOST'] ||= 'http://ldp.test'
ENV['LDP_USERNAME'] ||= 'test-ldp-user'
ENV['LDP_PASSWORD'] ||= 'test-ldp-password'

# `require 'webmock/rspec'` only *enables* WebMock's HTTP interception via an
# RSpec before(:each) hook, which hasn't fired yet at file-load time - but
# that's exactly when the app makes its one real HTTP call (see below). So
# enable WebMock manually first, stub the call, boot the app, and only then
# pull in the RSpec integration (for stub reset between examples).
require 'webmock'
WebMock.enable!
WebMock.disable_net_connect!

# ApplicationController's VP.new(config: VPConfig.new) runs a live "list
# active FDP sites" call the moment the app is loaded (VPConfig#initialize ->
# get_active_sites), so this has to be stubbed before requiring the app at all.
WebMock.stub_request(:get, "#{ENV['FDPINDEX']}/index/entries/all")
       .to_return(status: 200, body: '[]', headers: { 'Content-Type' => 'application/json' })

require_relative '../config/environment'
require 'webmock/rspec'
require 'rspec'
require 'rack/test'
require 'rspec/openapi'
# require 'capybara/rspec'
# require 'capybara/dsl'

# Real OpenAPI 3 doc generated from these request specs - run with OPENAPI=1
# to regenerate doc/openapi.yaml after changing a route. Replaces the old
# hand-maintained swagger-blocks (Swagger 2.0, long deprecated) annotations,
# which only ever covered 3 of the API's ~13 routes and could silently drift
# from what the routes actually do; this can't drift; if it's wrong, the
# spec it was generated from is failing.
RSpec::OpenAPI.title = 'FLAIR-GG Virtual Platform Server'
RSpec::OpenAPI.info = { description: 'Interact with the FAIR Data Point Network via an API' }
RSpec::OpenAPI.path = 'doc/openapi.yaml'
RSpec::OpenAPI.response_headers = %w[Link] # Signposting: execute-data-services names its nanopubs

set :environment, :test
set :run, false
set :raise_errors, true
set :logging, false

module RSpecMixin
  def app
    ApplicationController
  end

  # Builds an instance_double for VP, pre-stubbed with a working
  # #collect_data_services (called by VPRoutes' global `before` filter on
  # every request) plus any overrides the caller supplies, and installs it
  # as VP.current_vp for the current example.
  #
  # instance_double checks every stubbed method against VP's real method
  # signature, so a route calling a renamed/removed method fails the spec
  # immediately instead of silently passing - the exact class of bug that
  # slipped past manual testing into ServiceCollection#vpgraph=.
  def stub_vp(**overrides)
    vp = instance_double(VP, collect_data_services: [], **overrides)
    allow(VP).to receive(:current_vp).and_return(vp)
    vp
  end
end

# The specs use the real ./cache folder (the code names it as a relative path), and some delete or
# write files there to test cache misses, including the tracked cache/ontology_annotations.json and
# cache/servicetypes.json. The suite leaves the folder as it found it: a copy is taken before the
# first example and put back after the last one, and files the specs created are removed.
require 'fileutils'
require 'tmpdir'
VP_CACHE_DIR = File.expand_path('../cache', __dir__)

def snapshot_cache
  dir = Dir.mktmpdir('vp-cache-snapshot')
  FileUtils.cp_r("#{VP_CACHE_DIR}/.", dir, preserve: true)
  dir
end

def restore_cache(snapshot)
  kept = Dir.children(snapshot)
  (Dir.children(VP_CACHE_DIR) - kept).each { |name| FileUtils.rm_rf(File.join(VP_CACHE_DIR, name)) }
  kept.each { |name| FileUtils.cp_r(File.join(snapshot, name), VP_CACHE_DIR, preserve: true) }
  FileUtils.rm_rf(snapshot)
end

RSpec.configure do |config|
  config.tty = true
  config.formatter = :documentation
  config.include Rack::Test::Methods
  config.include RSpecMixin

  cache_snapshot = nil
  config.before(:suite) { cache_snapshot = snapshot_cache }
  config.after(:suite) { restore_cache(cache_snapshot) if cache_snapshot }
end
