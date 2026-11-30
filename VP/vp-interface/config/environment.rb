ENV['SINATRA_ENV'] ||= 'development'
require 'bundler/setup'
# Load .env for local runs (docker compose injects the same vars itself).
# Dotenv.load never overrides variables that are already set in the environment.
require 'dotenv'
Dotenv.load(File.expand_path('../.env', __dir__))
Bundler.require(:default, ENV['SINATRA_ENV'].to_sym)

# ActiveRecord::Base.establish_connection(
#   :adapter => "sqlite3",
#   :database => "db/#{ENV['SINATRA_ENV']}.sqlite"
# )

#require './app/controllers/application_controller'
#require_all '/server/fsp-harvester-server/app' # for docker
require_all 'app'
