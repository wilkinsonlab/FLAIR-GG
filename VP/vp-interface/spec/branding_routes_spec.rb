# frozen_string_literal: false

require_relative 'spec_helper'
require_relative 'support/branding_env'
require 'tmpdir'

RSpec.describe 'Per-deployment branding in the pages', type: :request do
  include BrandingEnv

  let(:discoverable) do
    Discoverable.new(source: 'http://example.org', resource: 'http://example.org/res', title: 'Test Resource',
                     type: 'http://schema.org/Dataset', icon: 'dataset.svg', typetag: 'dataset')
  end

  def resources_page
    stub_vp(get_resources: [discoverable])
    get '/flair-gg-vp-server/resources', {}, { 'HTTP_ACCEPT' => 'text/html' }
    expect(last_response.status).to eq(200)
    last_response.body
  end

  it 'keeps the FLAIR-GG title, logo and footer when nothing is set' do
    with_branding({}) do
      body = resources_page
      expect(body).to include('<title>FLAIR-GG Virtual Platform</title>')
      expect(body).to include('<a href="/flair-gg-vp-server/resources"><img src="/images/flair-gg-logo.png"')
      expect(body).to include('/images/ted.png')
      expect(body).to include('Mark D Wilkinson')
      expect(body).not_to include('vp-tagline')
    end
  end

  it "shows a deployment's title, logo, link, alt text, tagline and footer, escaping the settings" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'footer.html'), '<p class="eu">Funded by the European Union</p>')
      with_branding('VPTITLE' => 'SIMPATHIC <VP>', 'VPLOGO' => '/flair-gg-vp-server/assets/simpalogo.png',
                    'VPLOGO_LINK' => 'https://simpathic.eu', 'VPLOGO_ALT' => 'SIMPATHIC',
                    'VPTAGLINE' => 'Drug repurposing in rare diseases',
                    'VPFOOTER_HTML' => File.join(dir, 'footer.html')) do
        body = resources_page
        expect(body).to include('<title>SIMPATHIC &lt;VP&gt;</title>')
        expect(body).to include('<a href="https://simpathic.eu"><img ' \
                                'src="/flair-gg-vp-server/assets/simpalogo.png" alt="SIMPATHIC"')
        expect(body).to include('<div class="vp-tagline">Drug repurposing in rare diseases</div>')
        expect(body).to include('<p class="eu">Funded by the European Union</p>') # the operator's own HTML, as is
        expect(body).not_to include('/images/ted.png')
        expect(body).not_to include('Mark D Wilkinson')
      end
    end
  end

  it 'draws the logo 400 pixels wide by default, or at VPLOGO_WIDTH' do
    with_branding({}) { expect(resources_page).to include('alt="FLAIR-GG Virtual Platform" width="400"/>') }
    with_branding('VPLOGO_WIDTH' => '200') do
      expect(resources_page).to include('alt="FLAIR-GG Virtual Platform" width="200"/>')
    end
  end

  it 'uses the title on the word-cloud page' do
    allow(Wordcloud).to receive(:new).and_return(instance_double(Wordcloud, count_words: { 'seed' => 3 }))
    stub_vp
    with_branding('VPTITLE' => 'SIMPATHIC Virtual Platform') do
      get '/flair-gg-vp-server/wordcloud'
      expect(last_response.body).to include('<title>SIMPATHIC Virtual Platform</title>')
    end
  end

  describe 'the notebook link on the results page' do
    def results_page
      vp = stub_vp(execute_data_services: ['http://ldp.example.org/upload/3', {}])
      allow(vp).to receive(:build_service_label) { |name| name.to_s.downcase.gsub(/\s+/, '_') }
      post '/flair-gg-vp-server/execute-data-services', { servicelabel: 'My Service' }, { 'HTTP_ACCEPT' => 'text/html' }
      expect(last_response.status).to eq(200)
      last_response.body
    end

    it 'links the FLAIR-GG-Analytics notebook by default' do
      with_branding({}) do
        expect(results_page).to include('FLAIR-GG-Analytics/lab/index.html?path=FLAIR-GG%2Fmy_service.ipynb')
      end
    end

    it 'offers only a download link, no key and no notebook, when VPNOTEBOOK_URL is empty' do
      with_branding('VPNOTEBOOK_URL' => '') do
        body = results_page
        expect(body).to include('<h2>Download</h2>')
        expect(body).to include('<a href="http://ldp.example.org/upload/3" target="_blank"><b>3.json</b></a>')
        expect(body).not_to include('Secret Key')
        expect(body).not_to include('Jupyter notebook')
        expect(body).not_to include('Analytics')
      end
    end

    it 'keeps the Analytics key and notebook link by default' do
      with_branding({}) do
        body = results_page
        expect(body).to include('<h2>Analytics</h2>')
        expect(body).to include('Your Secret Key')
        expect(body).not_to include('3.json')
      end
    end
  end

  describe 'GET /flair-gg-vp-server/assets/:file' do
    it 'serves a file from VPASSETS_DIR' do
      Dir.mktmpdir do |dir|
        File.binwrite(File.join(dir, 'EU.png'), "\x89PNG fake")
        stub_vp
        with_branding('VPASSETS_DIR' => dir) do
          get '/flair-gg-vp-server/assets/EU.png'
          expect(last_response.status).to eq(200)
          expect(last_response.content_type).to include('image/png')
          expect(last_response.body.b).to eq("\x89PNG fake".b)
        end
      end
    end

    it 'serves a .webp logo as image/webp' do
      Dir.mktmpdir do |dir|
        File.binwrite(File.join(dir, 'logo.webp'), 'RIFF fake')
        stub_vp
        with_branding('VPASSETS_DIR' => dir) do
          get '/flair-gg-vp-server/assets/logo.webp'
          expect(last_response.status).to eq(200)
          expect(last_response.content_type).to include('image/webp')
        end
      end
    end

    it 'is a 404 for unknown files, dot-files, traversal, or no folder configured' do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, '.env'), 'SECRET=1')
        stub_vp
        with_branding('VPASSETS_DIR' => dir) do
          %w[missing.png .env ..%2F..%2Fetc%2Fpasswd].each do |name|
            get "/flair-gg-vp-server/assets/#{name}"
            expect(last_response.status).to eq(404), name
          end
        end
        with_branding({}) do
          get '/flair-gg-vp-server/assets/EU.png'
          expect(last_response.status).to eq(404)
        end
      end
    end
  end
end
