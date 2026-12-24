# frozen_string_literal: false

require_relative 'spec_helper'

# A provider's OpenAPI document may give each parameter an example, as
# UniProt's SPARQL description does, and the services form starts each field
# with it. Examples are not always strings: the Germplasm.NET tools give
# lists and numbers (e.g. map_layers' bounding_box), which "=~" cannot test
# since Ruby 3.2, so the form failed to render (Mark, 2026-12-24: "be very
# polite to our users").
RSpec.describe 'parameter examples in the services form' do
  def doc
    Openapi3Parser.load(
      'openapi' => '3.0.3', 'info' => { 'title' => 't', 'version' => '1' },
      'paths' => { '/x' => {
        'get' => { 'responses' => { '200' => { 'description' => 'ok' } },
                   'parameters' => [
                     { 'name' => 'words', 'in' => 'query',
                       'schema' => { 'type' => 'string', 'example' => 'province' } },
                     { 'name' => 'box', 'in' => 'query',
                       'schema' => { 'type' => 'array', 'items' => { 'type' => 'number' },
                                     'example' => [-4.0, 40.0, -3.5, 40.6] } },
                     { 'name' => 'days', 'in' => 'query', 'schema' => { 'type' => 'integer', 'example' => 30 } },
                     { 'name' => 'limit', 'in' => 'query', 'schema' => { 'type' => 'integer', 'default' => 100 } },
                     { 'name' => 'nothing', 'in' => 'query', 'schema' => { 'type' => 'string' } },
                     { 'name' => 'points', 'in' => 'query',
                       'content' => { 'application/json' => { 'schema' => {
                         'type' => 'array', 'items' => { 'type' => 'object' },
                         'example' => [{ 'id' => 'BGV001', 'latitude' => 40.41, 'longitude' => -3.7 }]
                       } } } },
                     { 'name' => 'blank_json', 'in' => 'query',
                       'content' => { 'application/json' => { 'schema' => { 'type' => 'object' } } } },
                     { 'name' => 'invalid', 'in' => 'query', # an array must say what its items are
                       'content' => { 'application/json' => { 'schema' => { 'type' => 'array' } } } },
                     { 'name' => 'nasty', 'in' => 'query',
                       'schema' => { 'type' => 'string', 'example' => '</textarea><script>alert(1)</script>' } }
                   ] },
        'post' => { 'responses' => { '200' => { 'description' => 'ok' } },
                    'requestBody' => { 'content' => { 'application/json' => {
                      'schema' => { 'type' => 'object', 'example' => { 'layer' => 'L', 'points' => [] } }
                    } } } }
      } }
    )
  end

  def parameters = doc.paths['/x'].get.parameters.to_h { |p| [p.name, p] }

  it 'writes text as it is, numbers as written, and lists as JSON' do
    texts = parameters.transform_values { |p| Service.parameter_example(p) }
    expect(texts).to include('words' => 'province', 'box' => '[-4.0,40.0,-3.5,40.6]', 'days' => '30',
                             'limit' => '100', 'nothing' => '', 'blank_json' => '', 'invalid' => '')
  end

  # A JSON-valued parameter keeps its schema under content (OpenAPI 3), as
  # assign_units' points do; the form showed it empty (Mark, 2026-12-24).
  it "takes a JSON-valued parameter's example from its content" do
    expect(Service.parameter_example(parameters['points']))
      .to eq('[{"id":"BGV001","latitude":40.41,"longitude":-3.7}]')
  end

  it 'lays a request body example out as JSON on several lines' do
    schema = doc.paths['/x'].post.request_body.content['application/json'].schema
    expect(Service.example_text(schema, pretty: true)).to eq(%({\n  "layer": "L",\n  "points": []\n}))
  end

  describe 'the rendered form' do
    let(:service_collection) do
      allow_any_instance_of(ServiceCollection).to receive(:ontology_annotations).and_return('Format')
      allow_any_instance_of(ServiceCollection).to receive(:collect_similar_services)
      ServiceCollection.new(endpoint: ENV.fetch('FDPSPARQL'), servicetype: 'http://edamontology.org/format_3790')
    end

    before do
      vp = stub_vp
      allow(vp).to receive(:retrieve_sevices).and_return([service_collection, parameters, {}, '*/*'])
      get '/flair-gg-vp-server/retrieve-services', { services: 'http://edamontology.org/format_3790' },
          { 'HTTP_ACCEPT' => 'text/html' }
    end

    let(:page) { Nokogiri::HTML(last_response.body) }

    it 'starts each field with its example, a list as JSON' do
      expect(last_response.status).to eq(200)
      expect(page.at('textarea#box').text).to eq('[-4.0,40.0,-3.5,40.6]')
      expect(page.at('textarea#days').text).to eq('30')
      expect(page.at('textarea#words').text).to eq('province')
      expect(page.at('textarea#points').text).to eq('[{"id":"BGV001","latitude":40.41,"longitude":-3.7}]')
    end

    it "escapes an example, which comes from the provider's document" do
      expect(page.at('textarea#nasty').text).to eq('</textarea><script>alert(1)</script>')
      expect(page.css('script').map(&:text).join).not_to include('alert(1)')
    end
  end
end
