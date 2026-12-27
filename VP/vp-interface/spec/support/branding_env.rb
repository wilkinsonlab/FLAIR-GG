# frozen_string_literal: false

BRANDING_VARS = %w[VPTITLE VPLOGO VPLOGO_LINK VPLOGO_ALT VPLOGO_WIDTH VPTAGLINE VPFOOTER_HTML VPASSETS_DIR
                   VPNOTEBOOK_URL VPWORDCLOUD_SERVICES].freeze

# Sets branding environment variables for one example and puts the old values back afterwards.
module BrandingEnv
  def with_branding(vars)
    saved = BRANDING_VARS.to_h { |k| [k, ENV.fetch(k, nil)] }
    BRANDING_VARS.each { |k| ENV.delete(k) }
    vars.each { |k, v| ENV[k] = v }
    yield
  ensure
    saved.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
  end
end
