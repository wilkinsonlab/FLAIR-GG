# frozen_string_literal: false

require_relative '../spec_helper'

RSpec.describe Discoverable do
  let(:attrs) do
    { source: 'http://example.org/contact', resource: 'http://example.org/res/unique-1',
      title: 'Unique Test Resource', type: 'http://schema.org/Dataset', icon: 'dataset.svg',
      typetag: 'dataset' }
  end

  describe '#to_json' do
    it 'serializes all attributes as real fields, not a Ruby object-inspect string' do
      json = JSON.parse(described_class.new(**attrs).to_json)
      # #contact is #source (the contact page) without its http(s)://, not a passed-in attribute;
      # #homepage (the "Website" link) is the resource itself when none is given.
      expect(json).to eq(attrs.transform_keys(&:to_s).transform_values(&:to_s)
                              .merge('contact' => 'example.org/contact', 'homepage' => attrs[:resource]))
    end

    it 'serializes a given homepage' do
      json = JSON.parse(described_class.new(**attrs, homepage: 'https://bank.example/').to_json)
      expect(json['homepage']).to eq('https://bank.example/')
    end
  end

  describe '.create_or_retrieve' do
    it 'returns the same instance for a repeated source+resource pair instead of duplicating' do
      first = described_class.create_or_retrieve(**attrs)
      second = described_class.create_or_retrieve(**attrs)
      expect(second).to equal(first)
    end

    it "refreshes a known instance's title and homepage from the new answer" do
      first = described_class.create_or_retrieve(**attrs.merge(resource: 'http://example.org/res/refresh-1'))
      again = described_class.create_or_retrieve(**attrs.merge(resource: 'http://example.org/res/refresh-1',
                                                               title: 'Renamed', homepage: 'https://bank.example/'))
      expect(again).to equal(first)
      expect([again.title, again.homepage]).to eq(['Renamed', 'https://bank.example/'])
    end

    it 'forgets every known instance after .clear (force-refresh)' do
      first = described_class.create_or_retrieve(**attrs.merge(resource: 'http://example.org/res/clear-1'))
      described_class.clear
      expect(described_class.all).to be_empty
      expect(described_class.create_or_retrieve(**attrs.merge(resource: 'http://example.org/res/clear-1')))
        .not_to equal(first)
    end

    it 'creates a new instance for a different resource' do
      first = described_class.create_or_retrieve(**attrs)
      second = described_class.create_or_retrieve(**attrs.merge(resource: 'http://example.org/res/unique-2'))
      expect(second).not_to equal(first)
    end
  end

  describe '.find_by_type' do
    it 'finds only instances matching the given type' do
      described_class.create_or_retrieve(**attrs.merge(resource: 'http://example.org/res/unique-3'))
      matches = described_class.find_by_type(type: attrs[:type])
      expect(matches).to include(an_object_having_attributes(resource: 'http://example.org/res/unique-3'))
    end
  end
end
