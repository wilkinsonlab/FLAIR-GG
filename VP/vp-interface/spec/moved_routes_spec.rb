# frozen_string_literal: false

require_relative 'spec_helper'

# The VP's MCP code moved to the Germplasm.NET MCP server; its old
# addresses only redirect there (app/controllers/moved_routes.rb).
RSpec.describe 'Moved MCP and chart addresses', type: :request do
  before { stub_vp }

  key = '0e2c6a8e-5b1f-4c7a-9d3e-2f4a6b8c0d1e'

  it 'sends a saved chart to the same chart on the MCP server' do
    get "/flair-gg-vp-server/charts/collection-timing/#{key}.svg"
    expect(last_response.status).to eq(301)
    expect(last_response.headers['Location']).to eq("/charts/collection-timing/#{key}.svg")
  end

  it 'keeps the data of an inline chart' do
    get '/flair-gg-vp-server/charts/collection-timing.svg?d=eJyrVkrLz1eyUkosLlGqBQAZ9AQZ'
    expect(last_response.status).to eq(301)
    expect(last_response.headers['Location']).to eq('/charts/collection-timing.svg?d=eJyrVkrLz1eyUkosLlGqBQAZ9AQZ')
  end

  it 'sends MCP clients to the MCP server, keeping the POST' do
    body = '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
    post '/flair-gg-vp-server/mcp', body, 'CONTENT_TYPE' => 'application/json'
    expect(last_response.status).to eq(308)
    expect(last_response.headers['Location']).to eq('/mcp')
    get '/flair-gg-vp-server/mcp/'
    expect(last_response.status).to eq(308)
  end

  it 'no longer serves anything else under the old chart address' do
    get '/flair-gg-vp-server/charts/collection-timing/not-a-key.svg'
    expect(last_response.status).to eq(404)
  end
end
