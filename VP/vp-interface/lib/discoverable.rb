class Discoverable
  @@alldiscoverables = []

  attr_accessor :source, :contact, :resource, :title, :type, :icon, :typetag, :homepage

  # @param homepage [String, nil] the address of its "Website" link (see Homepages); the resource itself if nil
  def initialize(source:, resource:, title:, type:, icon:, typetag:, homepage: nil)
    @source = source # its contact page (dcat:contactPoint / vcard:url); '' if none
    @contact = source.sub(%r{\Ahttps?://}, '') # the same, without the http(s)://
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
    @@alldiscoverables
  end

  # Forget every resource seen so far: force-refresh (VP.restart) starts from the index again.
  def self.clear
    @@alldiscoverables.clear
  end

  # One instance per source+resource for the life of the process (no duplicates in
  # @@alldiscoverables). A known one is refreshed from the current index answer: before
  # 0.4.17 it was returned unchanged, so a publisher's new title or landing page only
  # showed after the VP restarted.
  def self.create_or_retrieve(source:, resource:, title:, type:, icon:, typetag:, homepage: nil)
    known = @@alldiscoverables.find { |d| d.source == source && d.resource == resource }
    if known
      known.refresh(title: title, type: type, icon: icon, typetag: typetag, homepage: homepage)
    else
      Discoverable.new(source: source, resource: resource, title: title, type: type, icon: icon,
                       typetag: typetag, homepage: homepage)
    end
  end

  # @return [Discoverable] self, with the fields the index can change set anew
  def refresh(title:, type:, icon:, typetag:, homepage: nil)
    @title = title
    @type = type
    @icon = icon
    @typetag = typetag
    @homepage = homepage || resource
    self
  end
end
