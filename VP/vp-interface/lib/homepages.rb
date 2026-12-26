# The "Website" link the resource listings show for each resource.
#
# The real home page of the resource comes first (Mark Wilkinson, 2026-12-25),
# then the FDP's opening page, only as a last resort:
# 1. The resource's own dcat:landingPage, when it is a web page. A bank's
#    catalogue usually names the bank's own site this way.
# 2. Its contact point's page (dcat:contactPoint / vcard:url), when it is a
#    web page: a page on the bank's own site. In the index on 2026-12-25 every
#    discoverable resource has one.
# 3. The home page of the FAIR Data Point the resource belongs to: the
#    landing page of the FDP whose landing page the resource's IRI starts
#    with. For a Lean FDP that is its root page
#    (https://flair-gg.github.io/<bank>-fdp/).
# 4. Failing all of these, the resource's own IRI, as before.
#
# A landing page that is a metadata file (a .ttl, for example) is not a web
# page for this purpose: some records point at their own Turtle.
module Homepages
  METADATA_FILE = /\.(ttl|rdf|owl|nt|nq|n3|trig|jsonld)\z/i
  FDP_TYPE = 'https://w3id.org/fdp/fdp-o#FAIRDataPoint'.freeze

  module_function

  # @param url [String, nil]
  # @return [Boolean] an http(s) address that is not a metadata file
  def web_page?(url)
    url = url.to_s
    return false unless url.match?(%r{\Ahttps?://\S+\z}i)

    !url.sub(/[?#].*\z/m, '').match?(METADATA_FILE)
  end

  # @param results [Enumerable] rows of the discovery query (+:resource+,
  #   +:resourceHomepage+, +:contactPage+); one resource may span several rows
  # @return [Hash{String => String}] resource IRI => its own landing page if one
  #   is a web page, else its contact page if that is
  def own_pages(results)
    pages = first_web_pages(results, :resourceHomepage)
    first_web_pages(results, :contactPage).merge(pages)
  end

  # @param results [Enumerable] rows of the discovery query
  # @return [Hash{String => String}] resource IRI => its contact point's page
  #   (one per resource, the first that is a web page), without a final slash.
  #   The listings group resources by it ("Contact:").
  def contact_pages(results)
    first_web_pages(results, :contactPage).transform_values { |page| page.sub(%r{/+\z}, '') }
  end

  def first_web_pages(results, column)
    results.to_a.each_with_object({}) do |row, pages|
      page = row[column].to_s
      pages[row[:resource].to_s] ||= page if web_page?(page)
    end
  end

  # @param results [Enumerable] rows of the discovery query
  # @return [Array<String>] the landing pages of the FAIR Data Points among them
  def fdp_roots(results)
    # to_a: the index answers with RDF::Query::Solutions, whose #select is SPARQL projection
    results.to_a.select { |row| row[:resourceTypeURI].to_s == FDP_TYPE }
                .map { |row| row[:resourceHomepage].to_s }
                .select { |page| web_page?(page) }.uniq
  end

  # @param resource [String] the resource's IRI
  # @param roots [Array<String>] FDP home pages
  # @return [String, nil] the longest home page that the IRI lies under
  def root_of(resource, roots)
    roots.select { |root| under?(resource, root) }.max_by(&:length)
  end

  # @return [String] the address for the resource's "Website" link
  def website(resource, own: nil, roots: [])
    own || root_of(resource, roots) || resource
  end

  # True when +resource+ is +root+ or lies below it as a path: a root without
  # a final slash must not claim a sibling (…/jbo-fdp vs …/jbo-fdp2/…).
  def under?(resource, root)
    return false if root.empty? || !resource.start_with?(root)

    root.end_with?('/') || resource.length == root.length || '/#?'.include?(resource[root.length])
  end
end
