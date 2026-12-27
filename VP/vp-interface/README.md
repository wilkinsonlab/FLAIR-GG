# To Run the VP front-end

FDPINDEX=https://germplasm.linkeddata.systems FDPSPARQL=https://germplasm.linkeddata.systems/sparql FDPINDEX_API_TOKEN=... bundle exec ruby run.rb

## Branding a deployment

Another project can run this VP under its own name and look, with no code change. Every setting is
optional; with none set, the VP looks as FLAIR-GG's does. Set them in `.env` next to `docker-compose.yml`
(the compose file passes them through), and put the footer and images in a `branding/` folder there,
which is mounted read-only at `/branding`:

```
branding/
  footer.html      # replaces the whole footer (FLAIR-GG's grant text and TED logo)
  assets/          # images for the logo and footer, served at /flair-gg-vp-server/assets/<file>
    project-logo.png
    funder-emblem.png
```

| Setting | What it does | Default |
|---|---|---|
| `VPTITLE` | page title, also on the word-cloud page | `FLAIR-GG Virtual Platform` |
| `VPLOGO` | logo image: a full URL, or `/flair-gg-vp-server/assets/<file>` | the FLAIR-GG logo |
| `VPLOGO_LINK` | where the logo links to | the VP's resources page |
| `VPLOGO_ALT` | the logo's alt text | `VPTITLE` |
| `VPLOGO_WIDTH` | the logo's width in pixels (whole number, 1-9999) | `400` |
| `VPTAGLINE` | a line of text under the logo | none |
| `VPFOOTER_HTML` | the footer file (compose sets `/branding/footer.html`) | FLAIR-GG's footer |
| `VPASSETS_DIR` | the images folder (compose sets `/branding/assets`) | none |
| `VPNOTEBOOK_URL` | the analytics-notebook link shown with a results key; `{service}` becomes the service label. Set it empty (`- VPNOTEBOOK_URL=` in the compose file's `environment:`) to offer the results as a download only | the FLAIR-GG-Analytics notebooks |
| `VPWORDCLOUD_SERVICES` | `false` builds the word cloud without the DataServices' themes and keywords: for a network whose services each list thousands of entities (SIMPATHIC's SKG query services), which would otherwise drown the cloud. Keyword and URI search still find the services | include them |
| `HOMEPAGE`, `ACKNOWLEDGEMENT` | used only by the default FLAIR-GG footer | FLAIR-GG's |

Example `.env` lines:

```
VPTITLE=SIMPATHIC Virtual Platform
VPLOGO=/flair-gg-vp-server/assets/simpathic-logo.webp
VPLOGO_LINK=https://simpathic.eu
VPLOGO_ALT=SIMPATHIC
VPTAGLINE=Drug repurposing in rare diseases
VPLOGO_WIDTH=200
VPWORDCLOUD_SERVICES=false
```

`footer.html` is your own trusted HTML and is inserted as it is; the other settings are escaped. The
footer is read on every page, so an edit shows without a restart; the other settings need
`docker compose up -d`. A missing or empty `footer.html` gives the default footer. Asset names must be
plain file names (letters, digits, `.`, `_`, `-`; no paths, no dot-files).

## MCP tools: not here

The VP contains no MCP code. The MCP tools (keyword_search, sparql_query, species_location,
collection_timing, the gap-analysis tools and others) are served by the Germplasm.NET MCP server:
https://github.com/wilkinsonlab/germplasm.net, folder `mcp/`. On vps80 it runs as its own container,
`germplasm-net-mcp`, in this folder's `docker-compose.yml`, at https://vp.linkeddata.systems/mcp.

The VP's old addresses only redirect there (`app/controllers/moved_routes.rb`): `/flair-gg-vp-server/mcp`
goes to `/mcp` (308, which keeps the POST), and `/flair-gg-vp-server/charts/...` to `/charts/...` (301),
so that chart links in nanopubs saved before the move still work.
