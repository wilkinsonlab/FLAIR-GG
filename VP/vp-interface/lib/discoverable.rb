class Discoverable
  @@alldiscoverables = []

  attr_accessor :source, :contact, :resource, :title, :type, :icon, :typetag, :homepage

  # @param homepage [String, nil] the address of its "Website" link (see Homepages); the resource itself if nil
  def initialize(source:, resource:, title:, type:, icon:, typetag:, homepage: nil)
    @source = source # this is the vcard url
    @contact = source.gsub(%r{^https?//}, '') # get rid of the http part of the url
    @resource = resource # this is the address of the resource itself
    @title = title
    @type = type
    @icon = icon
    @typetag = typetag
    @homepage = homepage || resource
    @@alldiscoverables << self
  end

  def self.find_by_typetag(typetag:)
    @@alldiscoverables.select { |d| d.typetag == typetag }
  end

  def self.find_by_type(type:)
    @@alldiscoverables.select { |d| d.type == type }
  end

  def self.find_by_source(source:)
    @@alldiscoverables.select { |d| d.source == source }
  end

  def to_json(*args)
    {
      source: source,
      contact: contact,
      resource: resource,
      title: title,
      type: type,
      icon: icon,
      typetag: typetag,
      homepage: homepage
    }.to_json(*args)
  end

  def self.all_sources
    sources = @@alldiscoverables.map(&:contact)
    sources.uniq.sort
  end

  def self.all
    @@alldisoverables
  end

  # we need to avoid duplicates in the @@alldiscoverables
  def self.create_or_retrieve(source:, resource:, title:, type:, icon:, typetag:, homepage: nil)
    @@alldiscoverables.each do |d|
      # this is probably redundant, unless another site is pointing to your resource
      return d if d.source == source && d.resource == resource
    end
    Discoverable.new(source: source, resource: resource, title: title, type: type, icon: icon, typetag: typetag,
                     homepage: homepage)
  end
end
