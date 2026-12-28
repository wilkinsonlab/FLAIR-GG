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

## Where results are saved: the LDP

When someone runs services, the VP saves the answers in a Linked Data Platform folder (Virtuoso WebDAV,
`/DAV/home/LDP/FLAIR/<key>`), with their nanopublications next to them (`<key>.nq`). The results page
links the file, and the nanopubs name it by its URL, so that URL must work for everyone, for ever.

| Setting | What it does |
|---|---|
| `LDP_HOST` | Where the VP writes: the LDP's public address, or one only this server can reach, such as `http://ldp:8890` (the `ldp` service in `docker-compose.yml`). |
| `LDP_PUBLIC_URL` | The LDP's public address, e.g. `https://ldp.linkeddata.systems`. Every link and nanopub IRI starts with it. Unset: `LDP_HOST`. **Set it whenever `LDP_HOST` is internal.** |
| `LDP_USERNAME`, `LDP_PASSWORD` | An account that may write to the folder. |

Writing internally keeps the LDP's write traffic, and its password, off the public address; the public
address then only needs to serve reads (GET). The Germplasm.NET MCP server (0.8.3 or later) has the same two
settings and shares the folder: set both services alike.

## Running services through the API, with provenance

The VP is also an API; its OpenAPI document is at `/flair-gg-vp-server` (linked from the footer). The
search routes (`keyword-search`, `ontology-search`, `retrieve-services`) only *find* services. What
happens next decides whether the run is recorded:

- **Call a found service's endpoint yourself:** the VP never sees the call. Nothing is saved and no
  nanopublication is written.
- **Ask the VP to run it** (`POST /flair-gg-vp-server/execute-data-services`): the VP makes the calls,
  saves the answers in the LDP and writes nanopublications recording which providers were called, with
  what, and what each answered. The web form does exactly this.

```
POST /flair-gg-vp-server/execute-data-services
Content-Type: application/json

{ "uri":           "<service type IRI>",
  "service_list":  ["<endpoint>", ...],
  "_request_body": { ... },          (optional: present = POST it to each endpoint; absent = GET)
  "accept":        "text/csv" }      (optional: the Accept header sent to each endpoint)
```

A GET service's parameters go in the endpoint's query string (`…/disease_to_genes?disease=…`).
The answer is `{location, jupyter, results, errors}`: `location` is the saved results, and `results` holds
each provider's answer exactly as it came, keyed by endpoint.

**Only registered services are run.** `uri` must be the service type's IRI, as `retrieve-services` gives
it, and every endpoint must be one that `retrieve-services` lists for that type (its `dcat:endpointURL` in
the FDP Index), optionally followed by query parameters. Anything else gets `400` with
`{"error": "<why>"}`, and nothing is called; `503` means the index couldn't be asked. The VP is not a
proxy for arbitrary URLs.

**Where the provenance is: the `Link` header.** The answer itself stays as it is; its metadata is
signposted (https://signposting.org) in an HTTP header, which the web form's responses carry too:

```
Link: <https://ldp.linkeddata.systems/DAV/home/LDP/FLAIR/<key>.nq>; rel="describedby"; type="application/n-quads"
```

It is exposed to browser clients (`Access-Control-Expose-Headers: Link`), and absent when nothing could
be saved (e.g. every provider failed). Any FAIR client that follows `describedby` finds the provenance
without knowing the VP's file-naming convention.

## MCP tools: not here

The VP contains no MCP code. The MCP tools (keyword_search, sparql_query, species_location,
collection_timing, the gap-analysis tools and others) are served by the Germplasm.NET MCP server:
https://github.com/wilkinsonlab/germplasm.net, folder `mcp/`. On vps80 it runs as its own container,
`germplasm-net-mcp`, in this folder's `docker-compose.yml`, at https://vp.linkeddata.systems/mcp.

The VP's old addresses only redirect there (`app/controllers/moved_routes.rb`): `/flair-gg-vp-server/mcp`
goes to `/mcp` (308, which keeps the POST), and `/flair-gg-vp-server/charts/...` to `/charts/...` (301),
so that chart links in nanopubs saved before the move still work.
