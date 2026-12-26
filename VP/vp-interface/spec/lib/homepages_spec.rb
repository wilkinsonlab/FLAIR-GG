# frozen_string_literal: false

require_relative '../spec_helper'

# The "Website" link of each listed resource (lib/homepages.rb). The
# addresses follow the live Lean FDPs' shapes.
RSpec.describe Homepages do
  root = 'https://flair-gg.github.io/bgusal-fdp/'
  catalog = "#{root}fdp/catalogs/catalog.ttl#catalog"

  describe '.web_page?' do
    it 'accepts a web site and refuses metadata files and non-addresses' do
      expect(described_class.web_page?('https://bancodegermoplasma.usal.es/web/')).to be(true)
      expect(described_class.web_page?('https://x.org/api/#/IUCN/get')).to be(true)
      expect(described_class.web_page?("#{root}fdp/catalogs/catalog.ttl#dataset")).to be(false)
      expect(described_class.web_page?('https://x.org/record.jsonld?x=1')).to be(false)
      expect(described_class.web_page?('mailto:someone@example.org')).to be(false)
      expect(described_class.web_page?('')).to be(false)
      expect(described_class.web_page?(nil)).to be(false)
    end
  end

  describe '.root_of' do
    it 'finds the FDP home page a resource lies under, and not a sibling' do
      roots = ['https://flair-gg.github.io/jbo-fdp', root]
      expect(described_class.root_of(catalog, roots)).to eq(root)
      expect(described_class.root_of('https://flair-gg.github.io/jbo-fdp2/fdp/x.ttl', roots)).to be_nil
      expect(described_class.root_of('https://flair-gg.github.io/jbo-fdp/fdp/x.ttl', roots))
        .to eq('https://flair-gg.github.io/jbo-fdp')
    end
  end

  describe '.website' do
    it 'prefers the own page, then the FDP home page, then the resource itself' do
      expect(described_class.website(catalog, own: 'https://bank.example/', roots: [root])).to eq('https://bank.example/')
      expect(described_class.website(catalog, roots: [root])).to eq(root)
      expect(described_class.website('https://other.example/r.ttl', roots: [root])).to eq('https://other.example/r.ttl')
    end
  end

  describe '.own_pages and .fdp_roots' do
    it 'read the discovery rows' do
      rows = [
        { resource: catalog, resourceHomepage: "#{root}fdp/catalogs/catalog.ttl#dataset" },
        { resource: catalog, resourceHomepage: 'https://bancodegermoplasma.usal.es/web/' },
        { resource: "#{root}fdp/index/catalog.ttl#fdp", resourceTypeURI: described_class::FDP_TYPE,
          resourceHomepage: root }
      ]
      expect(described_class.own_pages(rows)[catalog]).to eq('https://bancodegermoplasma.usal.es/web/')
      expect(described_class.fdp_roots(rows)).to eq([root])
    end

    it 'read the RDF::Query::Solutions the index answers with' do
      solutions = RDF::Query::Solutions.new(
        [RDF::Query::Solution.new(resource: RDF::URI("#{root}fdp/index/catalog.ttl#fdp"),
                                  resourceTypeURI: RDF::URI(described_class::FDP_TYPE),
                                  resourceHomepage: RDF::URI(root),
                                  contactPage: RDF::URI('https://bank.example/contacto'))]
      )
      expect(described_class.fdp_roots(solutions)).to eq([root])
      expect(described_class.own_pages(solutions).values).to eq([root])
    end
  end
end

RSpec.describe VP do
  subject(:vp) { described_class.current_vp }

  root = 'https://flair-gg.github.io/homepage-spec-fdp/'

  def row(resource, type, homepage = nil)
    { resource: resource, resourceName: resource, resourceTypeURI: type, ServiceType: 'http://x/type',
      resourceHomepage: homepage }
  end

  describe '#build_from_results: grouping by contact page (the Other tab)' do
    it "takes each resource's contact page, once, without a final slash, even over several rows" do
      fdp = "#{root}g.ttl#fdp"
      rows = [row(fdp, Homepages::FDP_TYPE).merge(contactPage: RDF::URI('https://bank.example/contacto/')),
              row(fdp, Homepages::FDP_TYPE).merge(contactPage: RDF::URI('https://bank.example/other'))]
      listed = vp.build_from_results(results: rows)
      expect(listed.map(&:source)).to eq(['https://bank.example/contacto'])
      expect(listed.first.contact).to eq('bank.example/contacto')
    end

    it 'puts a resource with several types under its DCAT type, whatever the row order' do
      layer = "#{root}m.ttl#layer"
      allow(vp).to receive(:fdp_homepages_query).and_return([])
      rows = [row(layer, 'https://w3id.org/germplasm-net/vocab/map-layers#MapLayer'),
              row(layer, 'http://www.w3.org/ns/dcat#Dataset')]
      [rows, rows.reverse].each do |ordered|
        expect(vp.build_from_results(results: ordered).map(&:typetag)).to eq(['dataset'])
      end
    end

    it 'leaves the contact empty when the record gives none' do
      rows = [row("#{root}h.ttl#series", 'http://www.w3.org/ns/dcat#DatasetSeries', 'https://bank.example/')]
      expect(vp.build_from_results(results: rows).first.source).to eq('')
    end
  end

  describe '#build_from_results: the Website link' do
    it "uses a catalogue's own web site" do
      rows = [row("#{root}a.ttl#catalog", 'http://www.w3.org/ns/dcat#Catalog', 'https://bank.example/')]
      expect(vp.build_from_results(results: rows).first.homepage).to eq('https://bank.example/')
    end

    it "uses the contact point's page when the own landing page is a Turtle file" do
      dataset = "#{root}b0.ttl#dataset"
      rows = [row(dataset, 'http://www.w3.org/ns/dcat#Dataset', "#{root}b0.ttl#fdp")
        .merge(contactPage: RDF::URI('https://bank.example/contacto'))]
      expect(vp.build_from_results(results: rows).first.homepage).to eq('https://bank.example/contacto')
    end

    it 'prefers a landing page found on any row to a contact page' do
      dataset = "#{root}b1.ttl#dataset"
      rows = [row(dataset, 'http://www.w3.org/ns/dcat#Dataset').merge(contactPage: 'https://bank.example/contacto'),
              row(dataset, 'http://www.w3.org/ns/dcat#Dataset', 'https://bank.example/')]
      expect(vp.build_from_results(results: rows).first.homepage).to eq('https://bank.example/')
    end

    it 'uses the FDP home page from the same results when there is nothing better' do
      rows = [
        row("#{root}b.ttl#dataset", 'http://www.w3.org/ns/dcat#Dataset', "#{root}b.ttl#fdp"),
        row("#{root}index.ttl#fdp", Homepages::FDP_TYPE, root)
      ]
      expect(vp).not_to receive(:fdp_homepages_query)
      dataset = vp.build_from_results(results: rows).find { |d| d.typetag == 'dataset' }
      expect(dataset.homepage).to eq(root)
    end

    it 'asks the index for the FDP home pages once when the results do not include them (searches)' do
      rows = [row("#{root}c.ttl#dist1", 'http://www.w3.org/ns/dcat#Distribution'),
              row("#{root}c.ttl#dist2", 'http://www.w3.org/ns/dcat#Distribution')]
      expect(vp).to receive(:fdp_homepages_query).once.and_return([{ resourceHomepage: RDF::URI(root) }])
      expect(vp.build_from_results(results: rows).map(&:homepage)).to eq([root, root])
    end

    it 'falls back to the resource itself when the index cannot say' do
      rows = [row('https://elsewhere.example/d.ttl#x', 'http://www.w3.org/ns/dcat#Dataset')]
      allow(vp).to receive(:fdp_homepages_query).and_raise(StandardError, 'index down')
      expect(vp.build_from_results(results: rows).first.homepage).to eq('https://elsewhere.example/d.ttl#x')
    end
  end
end
