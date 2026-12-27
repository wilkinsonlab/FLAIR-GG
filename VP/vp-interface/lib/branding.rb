# frozen_string_literal: true

require 'erb'

# What a deployment can rebrand without a code change: title, logo, tagline, footer, analytics link,
# and a folder of its own images. Every setting is optional; unset, the VP looks as it always has
# (FLAIR-GG). Read at render time rather than boot, so an edited footer file shows up without a
# restart. Modelled on the Lean FDP Index's branding (LEAN_FDP_INDEX_LOGO_URL / _LINK / _ALT and a
# mounted footer.html).
#
#   VPTITLE         page title and word-cloud heading (also VPConfig::VPTITLE)
#   VPLOGO          logo image URL: absolute, or /flair-gg-vp-server/assets/<file> from VPASSETS_DIR
#   VPLOGO_LINK     where the logo links to (default: the VP's resources page)
#   VPLOGO_ALT      the logo's alt text (default: VPTITLE)
#   VPLOGO_WIDTH    the logo's width in pixels (default: 400)
#   VPTAGLINE       a line of text under the logo (default: none)
#   VPFOOTER_HTML   path, inside the container, to an HTML file that replaces the whole footer
#   VPASSETS_DIR    path, inside the container, to a folder served at /flair-gg-vp-server/assets/
#   VPNOTEBOOK_URL  the analytics notebook link shown with a results key; {service} is replaced by
#                   the service label. Set it to an empty value to show no notebook link at all.
#   VPWORDCLOUD_SERVICES  false/no/0: build the word cloud without DataServices' themes and keywords
#                   (for a network whose services list thousands of entities each, e.g. SIMPATHIC's
#                   SKG query services; default: include them, as before)
#   HOMEPAGE, ACKNOWLEDGEMENT  used by the default (FLAIR-GG) footer only
module Branding
  DEFAULT_TITLE = 'FLAIR-GG Virtual Platform'
  DEFAULT_LOGO = '/images/flair-gg-logo.png'
  DEFAULT_LOGO_LINK = '/flair-gg-vp-server/resources'
  DEFAULT_NOTEBOOK_URL = 'https://wilkinsonlab.github.io/FLAIR-GG-Analytics/lab/index.html?path=FLAIR-GG%2F{service}.ipynb'
  ASSET_NAME = /\A[A-Za-z0-9][A-Za-z0-9._-]*\z/

  module_function

  def setting(name)
    value = ENV[name].to_s.strip
    value.empty? ? nil : value
  end

  def title = setting('VPTITLE') || DEFAULT_TITLE
  def logo_url = setting('VPLOGO') || DEFAULT_LOGO
  def logo_link = setting('VPLOGO_LINK') || DEFAULT_LOGO_LINK
  def logo_alt = setting('VPLOGO_ALT') || title
  def tagline = setting('VPTAGLINE')

  # Whole pixels only, as an <img width> attribute takes; anything else gives the default. An attribute
  # (not a style) on purpose: a deployment's own CSS can still override it.
  def logo_width
    width = setting('VPLOGO_WIDTH')
    width&.match?(/\A[1-9]\d{0,3}\z/) ? width : '400'
  end

  def wordcloud_services?
    !%w[false no 0 off].include?(setting('VPWORDCLOUD_SERVICES').to_s.downcase)
  end

  # The deployment's footer HTML (trusted: the operator's own file), or nil for the default footer.
  # A missing, unreadable or empty file falls back to the default rather than breaking every page.
  def footer_html
    path = setting('VPFOOTER_HTML')
    return nil unless path && File.file?(path) && File.readable?(path)

    html = File.read(path, encoding: 'UTF-8')
    html.strip.empty? ? nil : html
  rescue SystemCallError
    nil
  end

  # @return [String, nil] the notebook URL for this service label, or nil when VPNOTEBOOK_URL is set empty
  def notebook_url(servicelabel)
    template = ENV.fetch('VPNOTEBOOK_URL', DEFAULT_NOTEBOOK_URL).to_s.strip
    return nil if template.empty?

    template.gsub('{service}', ERB::Util.url_encode(servicelabel.to_s))
  end

  # @return [String, nil] the full path of a file in VPASSETS_DIR, or nil if the name is not a plain
  #   file name (no paths, no dot-files) or no such file exists there
  def asset_path(name)
    dir = setting('VPASSETS_DIR')
    return nil unless dir && name.to_s.match?(ASSET_NAME)

    path = File.join(dir, name)
    File.file?(path) ? path : nil
  end
end
