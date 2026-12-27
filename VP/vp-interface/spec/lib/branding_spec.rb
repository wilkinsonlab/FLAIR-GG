# frozen_string_literal: false

require_relative '../spec_helper'
require_relative '../support/branding_env'
require 'tmpdir'

RSpec.describe Branding do
  include BrandingEnv

  it 'looks like FLAIR-GG when nothing is set' do
    with_branding({}) do
      expect(described_class.title).to eq('FLAIR-GG Virtual Platform')
      expect(described_class.logo_url).to eq('/images/flair-gg-logo.png')
      expect(described_class.logo_link).to eq('/flair-gg-vp-server/resources')
      expect(described_class.logo_alt).to eq('FLAIR-GG Virtual Platform')
      expect(described_class.tagline).to be_nil
      expect(described_class.footer_html).to be_nil
      expect(described_class.notebook_url('operation_3436')).to eq(
        'https://wilkinsonlab.github.io/FLAIR-GG-Analytics/lab/index.html?path=FLAIR-GG%2Foperation_3436.ipynb'
      )
    end
  end

  it 'treats blank settings as unset' do
    with_branding('VPTITLE' => '  ', 'VPTAGLINE' => '') do
      expect(described_class.title).to eq('FLAIR-GG Virtual Platform')
      expect(described_class.tagline).to be_nil
    end
  end

  it 'uses the deployment settings, alt text defaulting to the title' do
    with_branding('VPTITLE' => 'SIMPATHIC Virtual Platform', 'VPLOGO' => '/flair-gg-vp-server/assets/logo.png',
                  'VPLOGO_LINK' => 'https://simpathic.eu', 'VPTAGLINE' => 'Drug repurposing in rare diseases') do
      expect(described_class.title).to eq('SIMPATHIC Virtual Platform')
      expect(described_class.logo_url).to eq('/flair-gg-vp-server/assets/logo.png')
      expect(described_class.logo_link).to eq('https://simpathic.eu')
      expect(described_class.logo_alt).to eq('SIMPATHIC Virtual Platform')
      expect(described_class.tagline).to eq('Drug repurposing in rare diseases')
    end
  end

  describe '.notebook_url' do
    it 'fills {service} into a deployment template, URL-encoded' do
      with_branding('VPNOTEBOOK_URL' => 'https://nb.example/{service}.ipynb') do
        expect(described_class.notebook_url('a b')).to eq('https://nb.example/a%20b.ipynb')
      end
    end

    it 'is nil when VPNOTEBOOK_URL is set empty (no notebook link)' do
      with_branding('VPNOTEBOOK_URL' => '') do
        expect(described_class.notebook_url('anything')).to be_nil
      end
    end
  end

  describe '.footer_html' do
    it "reads the deployment's footer file" do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, 'footer.html'), '<p>Funded by the EU</p>')
        with_branding('VPFOOTER_HTML' => File.join(dir, 'footer.html')) do
          expect(described_class.footer_html).to eq('<p>Funded by the EU</p>')
        end
      end
    end

    it 'falls back to the default footer for a missing or empty file' do
      Dir.mktmpdir do |dir|
        with_branding('VPFOOTER_HTML' => File.join(dir, 'missing.html')) do
          expect(described_class.footer_html).to be_nil
        end
        File.write(File.join(dir, 'empty.html'), "  \n")
        with_branding('VPFOOTER_HTML' => File.join(dir, 'empty.html')) do
          expect(described_class.footer_html).to be_nil
        end
      end
    end
  end

  describe '.asset_path' do
    it 'finds a plain file name in VPASSETS_DIR, and nothing else' do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, 'EU.png'), 'png')
        File.write(File.join(dir, '.secret'), 'x')
        with_branding('VPASSETS_DIR' => dir) do
          expect(described_class.asset_path('EU.png')).to eq(File.join(dir, 'EU.png'))
          expect(described_class.asset_path('missing.png')).to be_nil
          expect(described_class.asset_path('.secret')).to be_nil
          expect(described_class.asset_path('../etc/passwd')).to be_nil
          expect(described_class.asset_path('..')).to be_nil
        end
      end
    end

    it 'is nil when no assets folder is configured' do
      with_branding({}) { expect(described_class.asset_path('EU.png')).to be_nil }
    end
  end

  describe '.logo_width' do
    it 'is 400 by default, the deployment value when it is whole pixels, and 400 for anything else' do
      with_branding({}) { expect(described_class.logo_width).to eq('400') }
      with_branding('VPLOGO_WIDTH' => '200') { expect(described_class.logo_width).to eq('200') }
      ['200px', '0', '-5', '20000', '50%', '200" onload="x'].each do |bad|
        with_branding('VPLOGO_WIDTH' => bad) { expect(described_class.logo_width).to eq('400'), bad }
      end
    end
  end

  describe '.wordcloud_services?' do
    it 'includes DataServices by default and leaves them out when switched off' do
      with_branding({}) { expect(described_class.wordcloud_services?).to be true }
      with_branding('VPWORDCLOUD_SERVICES' => 'true') { expect(described_class.wordcloud_services?).to be true }
      %w[false FALSE no 0 off].each do |off|
        with_branding('VPWORDCLOUD_SERVICES' => off) { expect(described_class.wordcloud_services?).to be(false), off }
      end
    end
  end
end
