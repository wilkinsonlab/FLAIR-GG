require 'sinatra/base'

# Addresses the VP used to serve itself and that now belong to the
# Germplasm.NET MCP server (https://github.com/wilkinsonlab/germplasm.net,
# folder mcp/). The VP no longer contains any MCP code: these routes only
# redirect, so that old links keep working:
#
# - collection_timing charts: nanopubs saved in the LDP before the move name
#   them by their old address. The MCP server reads the same LDP folder and
#   decodes the same chart tokens, so the redirect gives the same picture.
# - the MCP endpoint: an MCP client still configured with the old address is
#   sent to the new one, which has the same tools (and more). 308 keeps the
#   POST and its body.
#
# The Location headers are relative: behind the proxy, the VP does not know
# its public host name, and the MCP server is under the same host.
class VPRoutes < Sinatra::Base
  get %r{/flair-gg-vp-server/charts/(collection-timing(?:/\h{8}-\h{4}-\h{4}-\h{4}-\h{12})?\.svg)} do |path|
    query = request.query_string.to_s
    moved_to("/charts/#{path}#{"?#{query}" unless query.empty?}", 301)
  end

  get %r{/flair-gg-vp-server/mcp/?} do
    moved_to('/mcp', 308)
  end

  post %r{/flair-gg-vp-server/mcp/?} do
    moved_to('/mcp', 308)
  end

  private

  def moved_to(location, code)
    headers 'Location' => location
    halt code, "Moved to #{location} (the Germplasm.NET MCP server)\n"
  end
end
