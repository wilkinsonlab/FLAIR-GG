# To Run the VP front-end

FDPINDEX=https://germplasm.linkeddata.systems FDPSPARQL=https://germplasm.linkeddata.systems/sparql FDPINDEX_API_TOKEN=... bundle exec ruby run.rb

## MCP tools: not here

The VP contains no MCP code. The MCP tools (keyword_search, sparql_query, species_location,
collection_timing, the gap-analysis tools and others) are served by the Germplasm.NET MCP server:
https://github.com/wilkinsonlab/germplasm.net, folder `mcp/`. On vps80 it runs as its own container,
`germplasm-net-mcp`, in this folder's `docker-compose.yml`, at https://vp.linkeddata.systems/mcp.

The VP's old addresses only redirect there (`app/controllers/moved_routes.rb`): `/flair-gg-vp-server/mcp`
goes to `/mcp` (308, which keeps the POST), and `/flair-gg-vp-server/charts/...` to `/charts/...` (301),
so that chart links in nanopubs saved before the move still work.
