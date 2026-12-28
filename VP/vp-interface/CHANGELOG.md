# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

This file starts now (2026-08-06); earlier history (the MCP endpoint's
`keyword_search` and `sparql_query` tools, the FDP Index SPARQL migration,
the RSpec foundation, etc.) predates it and isn't backfilled — see git log
and `DEVELOPMENT_NOTES.md` for that history.

**Versioning bootstrap (2026-08-06):** this file briefly used an
independent `1.x` numbering (see git history of this file) before the
Docker image's own pre-existing `0.3.x` tag scheme was pointed out —
neither `1.1.0` nor `1.2.0` was ever actually built/tagged. Squashed
together below as `0.3.6`, incrementing from the last real image tag
(`0.3.5`), with `VERSION`, the gemspec, and `docker-compose.yml`'s image
tag now all aligned to this one number going forward.

## [Unreleased]

## [0.4.24] - 2026-12-28

### Security
- `execute-data-services` runs only registered services. The VP used to call any URL it was given, so
  anyone could use it to reach addresses that only the server can reach (its Docker network, the
  LDP's internal port, cloud metadata addresses). Now every endpoint must be one the FDP Index lists
  (`dcat:endpointURL`) for the given service type, optionally followed by query parameters, as on
  the web form. Anything else is refused with 400 and the reason (`{"error": "..."}`), and nothing is
  called. If the index can't be asked, the answer is 503. Both the JSON API and the web form are
  checked.

### Fixed
- A JSON request whose `uri` isn't an IRI (e.g. `"IUCN_categorization"`) used to save the results but
  not their nanopublications, with no error: the provenance was lost and only the container log said
  why. It is now refused with 400 before anything is called. So are a missing or empty `service_list`
  and a body that isn't a JSON object (they used to give 200 with nothing done, or a 500).

### Note
- A deployment whose FDP Index lists no services yet (SIMPATHIC's, until its FDP is registered) can't
  run any service through the VP: nothing is registered.

## [0.4.23] - 2026-12-27

### Changed
- Service-run nanopubs no longer call every provider a "FLAIR-GG DataService" or send readers to the
  "FLAIR-GG FDP Index": the provider is now "DataService", and the licence note names the FDP Index the VP
  is configured with (`FDPINDEX`, e.g. `https://index.simpathic.services`). Found in the first nanopubs
  the SIMPATHIC VP saved; "FLAIR-GG VP" still names the software, as Mark wants. Nanopubs already
  written are unchanged.

### Added (development notes)
- `DEVELOPMENT_NOTES.md`: Mark's idea of using the LDP as a real LDP (containers) and, one day, a Solid
  back-end instead of the custom LDP. Logged only, not started.

## [0.4.22] - 2026-12-27

### Added
- Signposting on service runs: every `POST /flair-gg-vp-server/execute-data-services` response (JSON API
  and web form alike) names the run's nanopublications in an HTTP header,
  `Link: <…/<key>.nq>; rel="describedby"; type="application/n-quads"`, exposed to browser clients
  (`Access-Control-Expose-Headers: Link`) and absent when nothing was saved. The answer itself is
  unchanged. Mark asked for it as "the FAIR way" to give metadata while the response stays pure,
  and made it a rule for all his projects.
- The `Link` header in the OpenAPI document (and `RSpec::OpenAPI.response_headers`, so a regeneration
  keeps it); README section "Running services through the API, with provenance": discovery alone
  records nothing, `execute-data-services` records everything, and where the provenance is.

### Changed
- `VP#execute_data_services_api` also returns the nanopubs' URL (a fourth value), like the form's
  `execute_data_services`.

## [0.4.21] - 2026-12-27

### Changed
- The OpenAPI document's description (served at `/flair-gg-vp-server`) no longer says the VP is
  about germplasm: it now reads "Interact with the FAIR Data Point Network via an API", so it fits
  any deployment (e.g. SIMPATHIC's). Mark spotted the FLAIR-specific wording when linking the API
  from the SIMPATHIC footer and gave the new text. Changed in `spec/spec_helper.rb` (its source)
  and in `doc/openapi.yaml` by hand, as a regeneration would bring back the hand-removed MCP entries.

## [0.4.20] - 2026-12-27

### Added
- **`LDP_PUBLIC_URL`: write to the LDP over an internal address, hand out the public one.** `LDP_HOST`
  was both where the VP writes results and nanopubs and the start of every URL it hands out: the results
  page's link, and the results IRI in the nanopubs. An internal `LDP_HOST` (e.g. `http://ldp:8890`) would
  have made those links and IRIs unopenable outside the server. Now the VP writes to `LDP_HOST`, and every
  URL starts with `LDP_PUBLIC_URL` (default `LDP_HOST`: nothing changes until it is set); an internal
  `Location` header is rewritten too. `docker-compose.yml` passes it to the VP and the MCP server (0.8.3,
  which has the same split). README: new section "Where results are saved: the LDP". Found when Mark
  Wilkinson pointed the FLAIR-GG deployment's `LDP_HOST` at the internal LDP; the split also lets the
  SIMPATHIC VP use its own LDP.

### Changed
- The results upload (`process_and_upload_output`) now goes through `Provenance::LdpStore`, like the
  nanopubs, instead of its own copy of the PUT. If the LDP sends no `Location` header, the VP now uses the
  URL it wrote to instead of losing the results' address.

## [0.4.19] - 2026-12-27

### Added
- `VPWORDCLOUD_SERVICES`: set to `false` to build the word cloud without DataServices' themes and
  keywords. SIMPATHIC's 18 SKG query services now list every entity they answer for as `dcat:theme` and
  `dcat:keyword` (up to 5,714 each), so keyword and URI search on the home page can tell the services
  apart; in the word cloud those lists would drown everything else. Default unchanged (included).
  Mark Wilkinson chose this design: every input entity on its service, with the word cloud protected.
- `VPLOGO_WIDTH`: the logo's width in pixels (default 400, as before). Asked for by Mark Wilkinson, after
  a smaller logo file still drew at 400 pixels.

### Fixed
- A `.webp` file in the branding assets folder was served as `application/octet-stream`; it is now
  `image/webp`.

## [0.4.18] - 2026-12-27

### Added
- **Branding per deployment.** Another project (first: SIMPATHIC, vp.simpathic.services) can now give
  the VP its own title, logo, logo link and alt text, tagline, footer and images without a code change:
  `VPTITLE`, `VPLOGO`, `VPLOGO_LINK`, `VPLOGO_ALT`, `VPTAGLINE`, a footer file (`VPFOOTER_HTML`) and an
  images folder served at `/flair-gg-vp-server/assets/<file>` (`VPASSETS_DIR`). `docker-compose.yml`
  mounts an optional `./branding/` folder for the footer and images. With nothing set, the VP looks as
  before. See README.md "Branding a deployment". Modelled on the Lean FDP Index's branding. Asked for by
  Mark Wilkinson, who found that only the title and logo could be changed, and that the footer (FLAIR-GG's
  grant, copyright line and TED logo), the word-cloud page title and the analytics link were fixed.
- `VPNOTEBOOK_URL`: the analytics-notebook link on the results page (default: the FLAIR-GG-Analytics
  notebooks, as before). Set it empty for a deployment with no notebooks; the page then shows the key only.

### Fixed
- The word-cloud page's title was always "FLAIR-GG Virtual Platform"; it now follows `VPTITLE`.
- The default footer's "Project Homepage" link had a stray `%>` after its `href`.
- `VPTITLE=` or `VPLOGO=` set to an empty value (as docker compose's `${VPTITLE:-}` does) gave an empty
  title or a broken logo; an empty value now means the default.
- The test suite deleted the tracked `cache/ontology_annotations.json` and `cache/servicetypes.json` (specs
  that test cache misses remove them), so every test run left the working tree dirty. `spec/spec_helper.rb`
  now copies `cache/` before the suite and puts it back afterwards, removing files the specs created.
  Asked for by Mark Wilkinson.

## [0.4.17] - 2026-12-26

### Fixed
- The test suite deleted the tracked `cache/ontology_annotations.json` and `cache/servicetypes.json` (specs
  that test cache misses remove them), so every test run left the working tree dirty. `spec/spec_helper.rb`
  now copies `cache/` before the suite and puts it back afterwards, removing files the specs created.
  Asked for by Mark Wilkinson.

## [0.4.17] - 2026-12-26

### Fixed
- **Uneven blank lines in the Catalogs, Datasets, Distributions and Services tabs.** Since 0.4.16 these
  tabs group resources by contact page, and each group still ended with two extra blank lines, so the
  gaps between entries varied. Every entry is now followed by the same space.
- **A resource's new title or landing page did not appear until the VP restarted.** `Discoverable`
  keeps one object per resource for the life of the process, and `create_or_retrieve` returned a known
  one unchanged. `/force-refresh` does not clear that store, so it did not help either: on 2026-12-26,
  after the five Lean-FDP bank catalogues were retitled and the index had re-read them, the live VP
  (0.4.16) still showed six catalogues titled "Germplasm Bank Collections" after a force-refresh. Now
  force-refresh empties the store (`Discoverable.clear`, called from `VP.restart`), and a known object is
  also refreshed from each new answer (title, type, icon, homepage), so changes show without either.
- A resource with several types (a Germplasm.NET map layer is a `dcat:Dataset` and a `MapLayer`) comes
  back on several rows in no set order, so its tab depended on row order. The DCAT type now decides
  (`VP#one_row_per_resource`): the 17 map layers stay under Datasets. Found by the 0.4.17 image test,
  where refreshing from every row had moved them to Other.
- `Discoverable.all` misspelled its class variable (`@@alldisoverables`) and would have raised if called.
- docker-compose: VP 0.4.17.

### Credits
- Mark Wilkinson spotted the uneven gaps on the live VP, and asked for the bank catalogues to be retitled,
  which exposed the stale titles; he pointed out that force-refresh should empty the resource store.

## [0.4.16] - 2026-12-26

### Fixed
- **The "Other" tab's group headings ("SOURCE:") were always empty.** The discovery query read each
  resource's contact page through `vcard:hasURL` / `vcard:url`, a path no record uses, and never selected
  it. The resources in the index give it directly, as `dcat:contactPoint [ vcard:url <page> ]`. The query
  now reads `vcard:url` (or `vcard:hasURL`, the other spelling), and every listing groups resources by
  their contact page, one per resource, without a final slash (`Homepages.contact_pages`). The Other tab
  heads each group "Contact: <page>" ("No contact page given" when there is none), and each entry shows
  its kind (FAIR Data Point, Dataset Series…) and its "Website" link, like the other tabs.
- **Resources were listed once per query row**, so a resource with two landing pages, for example, was
  listed twice, and the tab counts were too high. On the live index on 2026-12-26, 103 resources were
  listed as 122. Each resource is now listed once.
- The tab labels ended in `}` instead of `)` ("Catalogs (10}").
- `Discoverable#contact` (the contact page without `http(s)://`, in the JSON listing) kept the
  `http(s)://`: its pattern lacked the colon.
- docker-compose: VP 0.4.16.

### Credits
- Mark Wilkinson asked for this fix when it was offered, after the 0.4.15 release; I found the bug while
  checking 0.4.15's "Website" links.

## [0.4.15] - 2026-12-25

### Removed
- **All MCP code.** The MCP tools now live only in the Germplasm.NET MCP server
  (https://github.com/wilkinsonlab/germplasm.net, folder `mcp/`), which runs beside the VP as the
  `germplasm-net-mcp` service in this folder's `docker-compose.yml`, at https://vp.linkeddata.systems/mcp.
  The VP's own copies were out of date and could confuse anyone reading this code. Removed:
  - `app/controllers/mcp_routes.rb`, `app/views/mcp_layout.erb` and `lib/mcp_tools/`;
  - their specs, and `doc/mcp_architecture.svg`;
  - `CommonQueries.execute_raw_sparql`, which only the old `sparql_query` tool used.
- The MCP endpoint's entries in `doc/openapi.yaml` (removed by hand: regenerating with rspec-openapi
  added 14,000 lines of per-example paths).

### Changed
- The old addresses redirect to the MCP server (`app/controllers/moved_routes.rb`), so old links keep
  working:
  - `/flair-gg-vp-server/mcp` goes to `/mcp` (308, which keeps the POST);
  - `/flair-gg-vp-server/charts/collection-timing…` goes to `/charts/collection-timing…` (301).
  Nanopubs saved before the move name their charts by the old address; the MCP server reads the same
  LDP folder and decodes the same chart data, so it draws the same chart.
- The nanopub and LDP code that the VP's own service nanopubs use moved from `lib/mcp_tools/provenance/`
  to `lib/provenance/`, as module `Provenance` (was `McpTools::Provenance`). It works the same way.
- docker-compose: VP 0.4.15.

### Fixed
- **The "Website" link in the resource listings went to the resource's own metadata (a Turtle file on
  a Lean FDP), not to a page for people.** It now goes to the resource's real home page, with the
  FDP's opening page only as a last resort (`lib/homepages.rb`):
  1. the resource's own `dcat:landingPage`, if it is a web page and not a metadata file;
  2. its contact point's page (`dcat:contactPoint` / `vcard:url`), on the bank's own site;
  3. the home page of the FAIR Data Point it belongs to (a Lean FDP's root page);
  4. the resource itself.
  Checked against the live index: catalogues link to each bank's site, and the other resources link to
  their landing pages or their bank's contact page. No resource links to a Turtle file, and none needed
  step 3. `Discoverable` has a `homepage` field, also in the JSON listing.
- The discovery query never returned landing pages: it bound `?resourceHomePage` but selected
  `?resourceHomepage` (SPARQL variable names are case-sensitive).

### Credits
- Mark Wilkinson asked to purge the MCP code from the VP. He also spotted the "Website" link going to the
  Turtle file, and set the rule: the real home page first (he pointed to the contact field), and the
  FDP's opening page only as the fallback.

## [0.4.14] - 2026-12-25

### Changed
- The reference-notebook hint (`RawServiceTypeCall::REFERENCE_NOTEBOOK_HINT`) no longer tells an agent
  whose fetch tool is restricted to look for another tool with broader network access, which invited
  agents to work around their client's limits. Reading the notebook is now optional; an agent that
  cannot read it presents the data plainly. Flagged by Claude on claude.ai; passed on by Mark Wilkinson.
  The same fix is in the Germplasm.NET MCP server 0.3.1.
- docker-compose: Germplasm.NET MCP 0.3.1.

## [0.4.13] - 2026-12-25

### Fixed

- A provider whose service fails no longer breaks the whole run. Before,
  any answer other than 2xx (or no answer) from one provider raised out of
  `execute_data_services`, the user got a bare 500 page, and the other
  providers' results were lost. Now the failure is caught per provider
  (`Service::FAILURES`): the others' results are saved and shown as before,
  and the results page lists the "Sources that failed", each with the
  service's own message when it sent one (a JSON `{"error": ...}`, as the
  Germplasm.NET tools do), or else what happened ("answered HTTP 502",
  "did not answer"). Failed providers are left out of the saved results and
  the nanopubs, so the saved data keeps the shape the notebooks read. When
  every provider fails nothing is saved, and the page says so instead of
  "CACHING SERVER IS DOWN". The JSON answer (Mode 1) gains an `errors` field.
- The results boxes escape what a provider sent, as the services form has
  done since 0.4.11.

### Changed

- The footer's copyright reads 2023–2027 (Mark's request).
- Germplasm.NET MCP 0.2.5 (docker-compose): a failed source answers 503
  (Cloudflare replaced its 502 with its own page, hiding the message), says
  plainly when the fault is at the publisher, and retries brief failures.

### Credits

- Mark decided how a failing publisher should be handled: a status that
  reaches the VP form, plain words saying where the fault is, a short retry,
  a search for a second distribution, and no caching of publishers' data
  (republishing and licence risks); uptime monitoring later, as its own
  service. The VP change follows from his first decision: without it no
  status code could have reached the form.

## [0.4.12] - 2026-12-24

### Fixed

- The services form fills a JSON-valued parameter with its example too.
  OpenAPI 3 describes such a parameter (a list of objects, say) under
  `content`, not `schema`, and the form read only `schema`, so
  assign_units' `points` stayed empty (`Service.parameter_example`). A
  provider's document that is invalid at that point now leaves the field
  empty instead of breaking the form.
- The compose file deploys Germplasm.NET MCP 0.2.3, whose documents give
  every argument a working example and describe only the GET.

### Credits

- Mark checked the live form after 0.4.11 and pointed out that it still
  did not pre-fill every field, which is what he had asked for.

## [0.4.11] - 2026-12-24

### Changed

- The image is built on Ruby 3.4 (`ruby:3.4-slim`) instead of Ruby 3.2,
  which has reached end of life. The Dockerfile's old warning, that the
  json-ld libraries clash with the json gem from Ruby 3.3 on, no longer
  holds with the gem versions in `Gemfile.lock` (json 2.19, json-ld 3.3).
  The runtime stage also runs `apt-get upgrade`, so OS security fixes
  released after the base image are included.
- Conservative gem updates for known vulnerabilities: actionpack,
  actionview and activesupport 8.1.4.1, concurrent-ruby 1.3.8, crass 1.0.10,
  faraday 2.17.0, faraday-http-cache 3.0.1, jwt 3.5.0, rack 2.2.26, and the
  nokogiri (1.19.8), loofah and rails-html-sanitizer updates they pulled in.
  faraday-http-cache is a major version jump, allowed by metainspector
  5.17.3; the VP does not call metainspector or faraday itself.

  Checked: the test suite (184 examples) passes under Ruby 3.2.4 and 3.4.13.
  The new image and the 0.4.10 image were booted side by side and gave the
  same status codes and byte counts on the main pages (home, resources,
  service types, keyword and ontology search, MCP tool list). Trivy, HIGH
  and CRITICAL: OS packages 155 (80 fixable) → 74 (none fixable yet); gems
  23 → 2. The two left are Sinatra 2.2 and rack-protection, fixed only in
  Sinatra 4, which is a larger upgrade for another release.

### Fixed

- The services form starts each field with the parameter's example even
  when the example is not text. A provider's OpenAPI document may give a
  number, a list or an object (the Germplasm.NET tools now do, e.g.
  map_layers' bounding_box); the form tested it with `=~`, which Ruby 3.2
  and later do not define for those, so the page failed. Lists and objects
  are written as JSON (`Service.example_text`), which those tools accept
  from a form. Examples are now HTML-escaped, since they come from a
  provider's document, and the stray `value=` attribute on the textareas
  is gone.
- The compose file deploys Germplasm.NET MCP 0.2.2 (examples in each
  tool's OpenAPI document; empty form fields and JSON lists accepted).

### Credits

- Mark asked for the base-image upgrade alongside the Germplasm.NET MCP
  move to Ruby 3.4, and for it to be checked before release. He also asked
  for example inputs in the tools' OpenAPI documents, as UniProt's SPARQL
  description has, which is how the form problem came to light.

## [0.4.10] - 2026-12-22

### Fixed

- The VP boots when pointed at the Lean FDP Index. At start-up it asked the
  index for `/index/entries/all`, a reference-implementation route that the
  Lean FDP Index does not have (404), and a failure there stopped the
  server. The list is used only by `VP.restart`, the old crawl-every-FDP
  refresh that is no longer routed, so a failure is now logged and the list
  stays empty. Nothing changes against the old index.

  Checked before switching: two local copies of the VP were run side by
  side, one on each index, and compared route by route (resources, keyword
  and ontology search, service types, retrieve-services, and the MCP tools
  keyword_search, iucn_endangerment_status, species_location and
  collection_timing). Nothing was lost. Differences: new IRIs for the 5
  migrated banks; their corrected titles and contacts; the 4 bank SPARQL
  distributions and URJC's catalog are now discoverable; and result order.
  Mark asked for this no-loss check before moving the VP off the old index.
  He then caught 0.4.9 crashing at start-up on the Lean index (404 on
  `/index/entries/all`) in his deployment log: that image predates this fix.

## [0.4.9] - 2026-12-21

### Fixed

- `wfo_name_match` says when World Flora Online is down, instead of
  reporting every name as unmatched. Since about 2026-12-21, WFO's whole
  site has answered automated clients with a Cloudflare challenge
  (HTTP 403), from vps80 too. With two or more names, the tool answered
  "WFO's server failed on this name (RestClient::Forbidden)" for each one.
  It now stops at the first refusal and returns "World Flora Online is not
  answering properly (HTTP 403). Try again later; do not guess WFO IDs."
  A timeout or refused connection gives the same message. WFO's habit of
  returning an HTML page with status 200 still triggers the per-name retry.
  This fixes only the message: while WFO blocks automated clients, the
  tool cannot map names.

### Changed

- The services page (choose providers, then execute) has an "Execute
  Selected Services" button both under the heading "Which service
  providers should be invoked?" and at the bottom of the form (it was
  "Let's do this!", at the bottom only), and a "Select all" box above the
  provider list. "Select all" ticks or clears every provider, and
  shows as partly ticked when only some are; it is never submitted. The
  form's stray `<form>` closing tag is now `</form>`.
- `wfo_name_match` names the project in its User-Agent:
  `germplasm-net-mcp (+https://github.com/wilkinsonlab/germplasm.net; FLAIR-GG VP)`.
  This is the same name and URL that the Germplasm.NET MCP server's copy
  sends, so if WFO agrees to let us through, one rule covers both. Before,
  the VP sent rest-client's default User-Agent, which named nothing.
- When WFO rejects a whole batch, the tool asks again in halves rather than
  name by name. One bad name in 50 costs about 12 extra requests instead
  of 50, and a call sends at most 20 extra requests (24 in all for 200
  names). Names not asked about again are marked "Not checked". WFO's API
  page asks users not to scrape it. The data itself is CC0.

Mark Wilkinson asked for the message fix after we found the block while
moving the tool to the Germplasm.NET MCP server. After we checked WFO's
licence and terms together, he asked for the User-Agent and the retry
cap, and for the VP to send the same name as the new server.
Mark Wilkinson also asked for the second submit button, its new label,
and the "Select all" box.

## [0.4.8] - 2026-12-19

### Added

- DataService executions now save nanopublications next to their results.
  The results are saved as before (`<key>` in the LDP, provider endpoint →
  response body, the same secret key), and `<key>.nq` beside them holds
  one nanopub per provider, in N-Quads. Both the HTML form and the JSON
  API (`POST /flair-gg-vp-server/execute-data-services`) do this.
  - Same model as `collection_timing`'s nanopub (0.4.5), built with the
    same `Provenance::Nanopub` and `LdpStore` code. The assertion names the
    results file and the provider's part of it by SHA-256 (the bytes the
    provider sent, which the VP stores unchanged). The provenance gives
    the endpoint, the service type, the GET parameters or POST body, and
    start and end times. The pubinfo names the VP and its version.
  - A provider that does not answer still gets a nanopub that says so.
  - The nanopub IRIs are `<key>.nq#np1`, `#np2`, …, so they resolve to
    the file. `Nanopub` gained a `sub:` prefix option and `to_nquads` for
    this.
  - If the nanopubs cannot be saved, the error is logged and the
    execution answers as before. The JSON response and the notebooks are
    unchanged.
- The HTML results page links `<key>.nq` under the secret key and explains
  that it is a nanopublication file, one per data source, recording who
  answered, what was asked, when, and a SHA-256 of the answer. The line is
  shown only when the file was saved.

### Changed

- The Dockerfile builds in two stages. The image is 314 MB instead of
  741 MB, and a release that only changes code rebuilds in seconds and
  ships one ~7 MB layer.
  - Before, `vp-interface.gemspec` was copied in with the Gemfile. The
    Gemfile does not use it, but its version changes every release, so
    every release reinstalled every gem and shipped a new 158 MB layer.
    Gems are now reinstalled only when `Gemfile` or `Gemfile.lock` change.
  - Compilers and `-dev` headers stay in the build stage. Before, they
    were purged in a later layer, which removes nothing from the image,
    so they shipped and were scanned. The runtime image adds only the
    shared libraries the gems link against (`libxml2`, `libxslt1.1`,
    `libyaml-0-2`, `libraptor2-0`).
  - Checked: nokogiri, bcrypt, linkeddata and rdf-raptor load, there is
    no `gcc`/`make` in the image, and the server boots like 0.4.7's.

Mark Wilkinson asked for this and chose the approach: keep the key, add
`<key>.nq`, and follow the `collection_timing` nanopubs. He also asked for
the line on the results page and for the Dockerfile to reuse its layers.

## [0.4.7] - 2026-12-10

### Changed

- The `collection_timing` key is now shown to the user as text. In the
  first 0.4.6 run Hermes gave the four links but no key, because the key
  was only a JSON field and the agent folded it into the link names.
  - When the files were saved, `summary` now ends with "Notebook key:
    <key> (paste it into a FLAIR-GG Jupyter notebook to load the
    records)."
  - The description tells the agent to give that line word for word, and
    to write the key out in full as plain text.

- Seed evidence now says how many distinct years it comes from.
  `bank_seed_collections` and `gbif_seed_samples` carry `years`, and the
  summary says e.g. "14 collections in 4 years, 1966-2010" or "20 GBIF seed
  samples, all from 2015, likely one trip". The deployed 0.4.6 answer had
  told the user to go to Almería in May on the strength of 20 seed samples
  that are one 2015 trip by the Oslo DNA bank. The description now asks
  the agent to say when the evidence is a single trip.

Mark Wilkinson spotted the missing key in the deployed 0.4.6 answer and
agreed to the trip count.

Known limit: in the first Hermes test of 0.4.7 the agent showed the
Notebook key, links and chart, but paraphrased the summary and dropped
"likely one trip" (Almería) and "in 4 years" (Albacete). The caveats are
in the tool's answer and its saved JSON, not always in the agent's words.

## [0.4.6] - 2026-12-10

### Added

- `collection_timing` returns the files' shared `key` under `records`, and
  the agent is told to give it to the user. That way it can be pasted
  into a FLAIR-GG Jupyter notebook, as with the VP's federated query keys
  (Mark Wilkinson's request). The files are `<key>.csv`, `<key>.json` and
  `<key>.trig` under `https://ldp.linkeddata.systems/DAV/home/LDP/FLAIR/`.

### Fixed

- `collection_timing` chart links broke in Hermes. The link carried all the
  counts in about 600 characters of compressed data. The model garbled it
  while copying it into its answer: the first ~60% was intact, then the
  characters changed and the rest was missing. The chart route rejected it
  ("invalid chart data").
  - When the answer is saved in the LDP, the link is now short:
    `/flair-gg-vp-server/charts/collection-timing/<key>.svg`. The VP reads
    the saved `<key>.json` and draws the chart from it, which is the same
    checksummed snapshot the nanopub describes.
  - The long link is used only when the save fails.
  - The tool description now asks the agent to copy every link exactly.

Mark Wilkinson found the broken chart in the first Hermes run of 0.4.5 and
sent the failing link, which showed where the corruption began.

## [0.4.5] - 2026-12-10

### Added

- `collection_timing` MCP tool (`lib/mcp_tools/collection_timing.rb`,
  helpers in `lib/mcp_tools/timing/`). Given a plant species and up to
  five Spanish provinces or autonomous communities (or a point and a
  radius), it returns 12 monthly counts per source, all years pooled:
  - the FLAIR-GG banks' own collecting dates (MCPD collecting date,
    `fao:0000132`);
  - GBIF herbarium specimens, seed/living samples and other observations;
  - iNaturalist observations, plus those tagged as flowering or fruiting.

  Sources stay separate rows: bank collection dates and seed samples are
  direct seed evidence, while the rest mostly show the flowering season.
  - **Bank data:** one fixed, pre-written SPARQL query goes to every
    bank's existing SPARQL data service, found through the FDP Index. The
    agent never composes a query, and the banks need no new service.
  - **Bank dates:** year-only dates, 1 January placeholders and missing
    dates are counted as set aside, never placed in a month.
  - **Avoiding double counts:** iNaturalist's research-grade records in
    GBIF are subtracted so they are not counted twice.
  - **Thin areas:** a province with fewer than 30 GBIF records gets its
    autonomous community (then Spain) added as a labelled wider area.
  - **This season:** the answer also lists iNaturalist sightings from the
    last 30 days (configurable).
  - **Provenance:** sources, taxon IDs, GADM area IDs and each bank
    service's record count or error.
- `collection_timing` also starts its answer with `summary`: one sentence
  per area, worked out by the tool, giving the main flowering months (peak
  and sample size) and the months seed was collected (bank collections, or
  else GBIF seed samples and iNaturalist fruit photos), with years and
  sample sizes. Example from the live data: "Eruca vesicaria in Albacete
  (Castilla-La Mancha): flowering mainly Apr-May, peak May (46 records);
  FLAIR-GG bank seed collections mainly Jul-Aug, peak Jul/Aug (May-Aug, 14
  collections, 1966-2010)."
- **Records with coordinates for ecogeographical maps, with a nanopub.**
  Each call saves three public files in the LDP
  (`/DAV/home/LDP/FLAIR/<key>.csv|.json|.trig`, like the federated
  query results) and returns their links under `records`. The files are:
  - **CSV:** one row per record with coordinates in the areas, from the
    banks (every collecting site, dated or not), GBIF (without
    iNaturalist's copies) and iNaturalist.
    - Columns are Darwin Core terms (`decimalLatitude`,
      `decimalLongitude`, `eventDate`, `basisOfRecord`, `license`,
      `recordedBy`, ...) plus `source`, `area` and `phenology`. That is the
      shape the FLAIR-GG-Analytics notebooks build GeoDataFrames from.
    - Bank rows keep the bank's own coordinate strings next to the
      converted ones.
    - Caps per area: 1,000 GBIF and 600 iNaturalist records. `capped`
      says when a cap was hit.
  - **JSON:** the answer itself.
  - **TriG nanopub** about both files, the first nanopublication the VP
    stores:
    - the assertion names the two files with their SHA-256;
    - the provenance lists every source queried, the fixed SPARQL query,
      the retrieval times and the VP's own derivation steps;
    - the pubinfo names the VP and its version.

  The nanopub is unsigned, and the files are public by URL. If the LDP
  refuses the files, the answer still comes back, with `records.error`.
  New reusable pieces for the coming VP-wide nanopub work:
  `lib/mcp_tools/provenance/nanopub.rb` (builder, `rdf-trig` writer) and
  `lib/mcp_tools/provenance/ldp_store.rb`.
- Chart route `GET /flair-gg-vp-server/charts/collection-timing.svg?d=...`.
  - The tool returns a `chart_url`. The counts are packed into the URL
    itself, so nothing is stored.
  - The route checks the data (known rows, bounded integers, escaped
    text) and draws one heat strip per area and source: orange for seed
    evidence, blue for flowering/presence, with hover counts and dark
    mode.

The question came from Santiago (curator, BGV): when should a seed-collecting
trip for *Eruca vesicaria* go to Burgos, Albacete or Almería? Mark Wilkinson
shaped the design:
- He asked for flowering and fruiting both to be reported, and for a
  current-season check alongside the long-term pattern.
- He chose one purpose-built tool.
- He checked that collecting dates are in the banks' data model, and ran
  the federated queries that showed about 97% of collection events carry
  one.
- He proposed sending a fixed query to the banks' existing SPARQL services
  instead of building new bank services.
- He asked for the chart.
- He corrected two wrong turns along the way: the TPF route, and
  mislabelling the Oslo DNA-bank seed samples in GBIF as genebank data.
- He asked for the records' coordinates, so the same call also feeds the
  ecogeographical analysis of which populations to sample, and for a
  quick summary before the download.
- He decided that this tool's nanopubs are stored in the LDP and public.
  That reverses the "ephemeral, never stored" line in
  `PROVENANCE_DESIGN.md` for this tool; the VP-wide nanopub work is next.

Known limits:
- Bank records without coordinates cannot be placed in an area. That is
  96 of BGV's 196 *E. vesicaria* accessions.
- iNaturalist fruit tags are sparse.
- Bank collection events are labelled `basisOfRecord = LIVING_SPECIMEN`,
  following GBIF's practice for seed-bank accessions. This is an
  assumption, still to be confirmed.
- The nanopub credits each bank by its SPARQL endpoint, not by its DCAT
  publisher (open decision A in `PROVENANCE_DESIGN.md`).

## [0.4.4] - 2026-12-09

Includes `0.4.3` below, which was built but never deployed (superseded by
this release the same day).

### Changed

- `species_location`'s description now says what to do when no bank
  returns any rows and the name may be a synonym, a misspelling or from
  another taxonomy: tell the user and offer a `wfo_name_match` lookup,
  then search again with the WFO accepted name. The agent must ask first,
  so the WFO lookup is a fallback the user agrees to, not a step before
  every search. Searching only by the accepted name could miss records,
  since some banks may hold names that WFO lists as synonyms.

Mark Wilkinson raised the question of pointing other tools at the WFO
mapping and chose the fallback-hint form. Proposed, not yet decided: a
future tool whose input really is a WFO ID would point at
`wfo_name_match` in that parameter's own description.

## [0.4.3] - 2026-12-09

### Added

- `wfo_name_match` MCP tool (`lib/mcp_tools/wfo_name_match.rb`): gets
  World Flora Online taxon IDs for a list of plant names (up to 200, or
  WFO IDs/URIs to look up), for a user whose names come from another
  source and must be converted to WFO before use with FLAIR-GG. Each input
  gets one best guess (its WFO ID, name, role and accepted name) with a
  confidence of high, medium, low or none and a plain-language note, plus
  up to five other WFO names as low-confidence alternatives. The
  description tells the agent to show these to the user and let them
  choose, not to treat them as matches, and not to pass the results to
  another tool unless asked. It is scoped to "when WFO taxon IDs are
  required", so a plant name in a question doesn't trigger it.

  Queries WFO's own GraphQL API (list.worldfloraonline.org, 2026-06
  classification), 50 names per request, not TNRS, which Alberto
  Cámara's BGV/Driada mapping notebooks used (`UPM-Germplasm-Bank/Mappings`,
  `Jupyter Notebooks/BGV_transformation.ipynb`). TNRS serves a 2023-06
  WFO snapshot that rewrites *Narcissus bujei* to *N. bugei*, a name the
  banks don't use. WFO's own homonym/genus fallbacks are left off
  (they turn "Quercus ilex" into the genus *Quercus*); homonyms are ranked
  here instead, accepted first. Before sending, "sp."/"spp." and
  "cf."/"aff." are dropped and a hybrid "x" becomes "×". Blank names are
  never sent, because they make WFO's server fail the whole request, and
  if WFO fails a batch the names are retried one by one.

The requirements came from Mark Wilkinson: the tool serves users bringing
their own lists of taxa, it maps in and out and does nothing else unless
the user asks, it returns a best guess with clearly labelled
low-confidence alternatives for the user to choose from, and its
description restricts it to cases where WFO taxon IDs are required, so it
isn't triggered by mistake.

## [0.4.2] - 2026-12-04

### Fixed

- The reference-notebook hint shared by every MCP tool with a notebook
  (`RawServiceTypeCall::REFERENCE_NOTEBOOK_HINT`) was written for
  `iucn_endangerment_status` and misdescribed `species_location`: it said
  the notebook "plots category counts", that the tool "returns only raw
  provider data", and told the agent to "replicate" the notebook's
  processing - which for `species_location` means its coordinate parser,
  the one that misplaces stripped-decimal points. The hint is now generic
  (follow the notebook's presentation "except where this tool's
  description above says otherwise"), so each tool's own summary decides.
  New `spec/mcp_tool_descriptions_spec.rb` pins this, and checks that both
  tools carry the notebook's full raw URL, not just its filename.

Mark Wilkinson caught this by asking whether the agent would see the
notebook's full URL or only its filename, just before deploying 0.4.1
(never deployed; superseded by this release).

## [0.4.1] - 2026-12-04

First image built since `0.3.10` (2026-09-18, the `LDP_*` settings, never
recorded here as its own entry): includes `0.4.0` below, which was committed
but not built. A `0.3.11` on branch `vp-network-resilience` was never built
or released and will need a new number when merged.

### Changed

- `FDPINDEX` in `docker-compose.yml` (and the README's local-run example)
  now points at `https://index.linkeddata.systems/`. The old
  `https://index.bgv.cbgp.upm.es/` no longer completes a TLS handshake from
  outside, and the app reads the Index at startup, so a fresh start against
  it fails before serving anything.


### Added

- `species_location` MCP tool (`lib/mcp_tools/species_location.rb`):
  collecting-site coordinates for a species from every live
  `Coordinates_by_species` provider, found through the VP's own service
  discovery. Takes `species_name` (case-insensitive substring match, as
  the banks' shared Shallot query does). Each provider's CSV is parsed
  and every row gains `decimal_latitude`, `decimal_longitude` and
  `coordinate_format`; the bank's raw values are kept alongside. One
  failing bank returns `{"error": ...}` without affecting the others.
- `McpTools::CoordinateParser` (`lib/mcp_tools/coordinate_parser.rb`),
  which converts the encodings found in live bank data to decimal
  degrees: decimal, MCPD degrees/minutes(/seconds), spaced D M S,
  decimals whose point was lost (placed by requiring the site to fall in
  mainland Spain/Balearics or the Canary Islands), and cells listing
  several sites (split into one point each). UTM values with no zone,
  ambiguous lost-point values and unreadable values come back as `null`
  with the reason in `coordinate_format`, so nothing is silently guessed.
  On BGV's data (3,857 rows, the only bank so far not using plain
  decimals) about 94% of rows convert. The FLAIR-GG-Analytics notebook
  `coordinates_by_species.ipynb`'s own `parse_coord` places many lost-point
  values wrongly (e.g. `-5971337` as -59.7 instead of -5.97); the tool's
  description tells the calling LLM to use the converted fields instead.

Mark Wilkinson made the design calls: convert coordinates on the reading
side rather than asking banks to reload (many banks are expected to prefer
degrees/minutes), and the three policies for ambiguous data (Spain-region
placement of lost decimal points, refuse UTM without a zone, split
multi-site cells). Alberto is correcting BGV's source data in parallel.

## [0.4.0] - 2026-11-30

### Added

- The app now loads `VP/vp-interface/.env` itself (via the `dotenv` gem, in
  `config/environment.rb`), and `app/controllers/application_controller.rb`
  now starts the server when run directly as a script. Previously only
  `docker compose` read `.env` (and only `run.rb` called `run!`), so
  `ruby app/controllers/application_controller.rb` outside Docker crashed
  with `undefined method 'gsub!' for nil` in `lib/configuration.rb`
  (`FDPINDEX` unset) or, once that was worked around, exited immediately
  without serving anything. Motivation: being able to run and debug the VP
  locally from the command line or an IDE debugger without Docker. Variables
  already present in the environment (e.g. those injected by `docker compose`)
  are never overridden, so Docker deployments behave as before. Run from
  `VP/vp-interface/`, since Bundler and the cache use paths relative to it.

## [0.3.9] - 2026-08-06

### Changed

- `RawServiceTypeCall::REFERENCE_NOTEBOOK_HINT` (`lib/mcp_tools/raw_service_type_call.rb`,
  shared by every tool with a reference notebook - currently just
  `iucn_endangerment_status`) now tells a calling LLM explicitly what to
  do if its first attempt to fetch the reference notebook URL fails:
  don't give up or guess, try a different available tool with its own
  outbound HTTP access (a sandboxed shell/code-execution tool often has
  a separate, more permissive network allowlist covering
  raw.githubusercontent.com even when a dedicated fetch tool is
  restricted to previously-seen URLs) before concluding the reference
  material is genuinely unreachable. Prompted by a real failure observed
  in a Claude.ai session: its web-fetch tool refused the URL since it
  hadn't appeared in a prior search/fetch result, and the session
  stopped there instead of trying its separate shell tool, which did
  have the access needed. Deliberately phrased tool-agnostically (no
  specific tool names) since this same base class's tools get called by
  different MCP clients with different tool sets.

## [0.3.8] - 2026-08-06

### Changed

- `ServiceCollection#collect_similar_services`: a provider whose
  DCAT-registered endpoint doesn't match any path in its OpenAPI document
  is no longer excluded from `retrieve-services` results - it's still
  listed (checkbox and all), with `Service#successful` false and a
  per-provider warning shown inline (`services_layout.erb`) plus in the
  aggregate warnings list, worded to say what's actually at risk
  ("parameters could not be verified... may fail if it requires
  parameters not shared by other matched providers"). Execution was
  never affected by this match either way - `Service#execute_get`/`_post`
  always hit the raw DCAT-registered endpoint directly, never anything
  derived from the OpenAPI match - so excluding was strictly worse than
  warning: a provider whose real endpoint genuinely can't be expressed as
  a single non-templated OpenAPI path (e.g. one needing a path variable,
  see `species_by_ena_id.yaml`) was indistinguishable from an actually
  broken one, and either had to be hidden or have a fake endpoint value
  spoofed into its DCAT record just to make it reappear. The minimized
  JSON collection (`ServiceCollection#minimize_service_collection`) also
  gained a `verified` field per service, so API/MCP consumers see the
  same signal, not just the HTML form.

## [0.3.7] - 2026-08-06

### Fixed

- `wordcloud.erb` wasn't rendering, or rendered inconsistently across
  browsers/environments, for two real reasons found once the 0.3.6 cache
  fix let a full label-resolution run actually complete for the first
  time:
  - Three competing jQuery loads, two over plain `http://` on an HTTPS
    page (mixed-content-blocked by most browsers) - including one that
    reloaded a *different* jQuery version at the bottom of the page,
    after the jQCloud plugin had already attached itself to the first
    one. Collapsed to a single HTTPS jQuery load; also dropped a dead
    IE6/`chrome-frame` compatibility block.
  - Word labels (pulled from external, uncontrolled ontology services)
    were interpolated into the inline `<script>` block as raw,
    unescaped JS string literals - a label containing so much as a `"`
    broke the JS syntax and silently killed the entire script, cloud
    included. Now built via `.to_json` (plus escaping `/` so a label
    containing `</script>` can't prematurely close the tag either).
    Previously this rarely triggered since a full resolution run had
    never actually completed; now that it reliably does, real external
    labels hit it far more often. New spec asserts a label containing
    quotes, a backslash, and a `</script>` sequence round-trips as valid
    JSON rather than breaking the page.

## [0.3.6] - 2026-08-06

### Added

- `GET /flair-gg-vp-server/mcp` — human-readable rendering of the MCP tool
  catalogue (same data as `tools/list`, no JSON-RPC envelope), so the tools
  available at this endpoint can be read in a browser, or shared as a
  plain link, without an MCP client or a read of the source code.
- `lib/mcp_tools/` — MCP tool metadata (name, description, input schema)
  and implementation now live one file per tool in this folder, rather
  than being embedded in `app/controllers/mcp_routes.rb`. The router only
  knows how to list `MCP_TOOL_CLASSES` and dispatch a call to whichever
  tool was named.
- `iucn_endangerment_status` MCP tool — executes a raw `GET` against every
  live `IUCN_categorization` data service currently discoverable in the
  FLAIR-GG VP network. Providers are found via the VP's own
  service-discovery search (`VP#retrieve_sevices`), not a hand-written
  SPARQL query, so newly added or relocated providers are picked up
  automatically. Deliberately skips the LDP-upload/notebook wiring the
  human UI and ComfyUI workflow integration use — an MCP caller gets the
  raw provider responses back directly. One provider failing (e.g. a
  mid-migration host) surfaces as `{"error": "..."}` for that provider's
  key; it doesn't sink the whole call.
- `lib/mcp_tools/raw_service_type_call.rb` — reusable base class behind
  `iucn_endangerment_status`, for any future "one MCP tool per DCAT
  service type" tool whose interface takes no parameters (a fixed lookup,
  per the FLAIR-GG convention that every provider under the same `dc:type`
  implements the same interface). Also builds each tool's `DESCRIPTION`
  from a `summary:` plus an optional `reference_notebook_filename:`,
  appending a pointer to that FLAIR-GG-Analytics notebook's **raw**
  (fetchable-as-JSON) GitHub URL — not `VP#notebook_url`'s JupyterLite
  viewer link, which is an HTML app an LLM can't read as content — so a
  tool-calling LLM has a documented reference implementation to consult
  for how this kind of data is normally analyzed (categorized, plotted,
  etc.), without the tool itself returning any notebook content.
- `lib/mcp_tools/README.md` — contributor guide for adding a new MCP tool,
  covering both shapes (plain standalone tool vs. `RawServiceTypeCall`
  subclass), how to find a service type's `SERVICE_TYPE_URI`, and a
  load-order gotcha specific to this folder's `require_rel` usage. Linked
  from the main `README.md`.

### Fixed

- Word-cloud/service-type-label refresh was slow at scale: `ontology_annotations(uri:)`
  re-resolved every distinct annotation URI via a live external HTTP call
  (EBI, Ontobee, NCBO, ...) on every single refresh, even though the
  underlying SPARQL queries already `SELECT DISTINCT` and an ontology
  term's label is effectively permanent. Added a process-wide cache
  (`OntologyAnnotationCache`, backed by `./cache/ontology_annotations.json`,
  same thaw/freeze pattern as the existing keyword/service-type caches) so
  only genuinely new URIs pay the network cost - a cold cache behaves
  exactly as before, every subsequent refresh is fast.

### Changed

- `mcp_call_tool`'s error handling generalized from a per-tool exception
  whitelist to one `rescue StandardError` at the dispatch level, now that
  tool implementations are decoupled from the router — a new tool doesn't
  need the router to know which exception classes it might raise.
- Merged the `fdp-index-sparql` branch into `main` now that the
  linkeddata.systems/CESVIMA server migration is complete: the RSpec
  foundation (89 examples), the routes.rb/lib business-logic extraction,
  the generated OpenAPI doc, the SPARQL-injection fix, and the full MCP
  tool refactor above. Two DESCRIPTION improvements that had been made
  independently on `main` (sparql_query's contact/curator-lookup example
  and web-search-fallback guidance; keyword_search's pointer to
  sparql_query for anything beyond a simple keyword match) were ported
  forward into the merged per-file tool structure rather than lost.

- `GET /flair-gg-vp-server/mcp` — human-readable rendering of the MCP tool
  catalogue (same data as `tools/list`, no JSON-RPC envelope), so the tools
  available at this endpoint can be read in a browser, or shared as a
  plain link, without an MCP client or a read of the source code.
- `lib/mcp_tools/` — MCP tool metadata (name, description, input schema)
  and implementation now live one file per tool in this folder, rather
  than being embedded in `app/controllers/mcp_routes.rb`. The router only
  knows how to list `MCP_TOOL_CLASSES` and dispatch a call to whichever
  tool was named.
- `iucn_endangerment_status` MCP tool — executes a raw `GET` against every
  live `IUCN_categorization` data service currently discoverable in the
  FLAIR-GG VP network. Providers are found via the VP's own
  service-discovery search (`VP#retrieve_sevices`), not a hand-written
  SPARQL query, so newly added or relocated providers are picked up
  automatically. Deliberately skips the LDP-upload/notebook wiring the
  human UI and ComfyUI workflow integration use — an MCP caller gets the
  raw provider responses back directly. One provider failing (e.g. a
  mid-migration host) surfaces as `{"error": "..."}` for that provider's
  key; it doesn't sink the whole call.
- `lib/mcp_tools/raw_service_type_call.rb` — reusable base class behind
  `iucn_endangerment_status`, for any future "one MCP tool per DCAT
  service type" tool whose interface takes no parameters (a fixed lookup,
  per the FLAIR-GG convention that every provider under the same `dc:type`
  implements the same interface). Also builds each tool's `DESCRIPTION`
  from a `summary:` plus an optional `reference_notebook_filename:`,
  appending a pointer to that FLAIR-GG-Analytics notebook's **raw**
  (fetchable-as-JSON) GitHub URL — not `VP#notebook_url`'s JupyterLite
  viewer link, which is an HTML app an LLM can't read as content — so a
  tool-calling LLM has a documented reference implementation to consult
  for how this kind of data is normally analyzed (categorized, plotted,
  etc.), without the tool itself returning any notebook content.
- `lib/mcp_tools/README.md` — contributor guide for adding a new MCP tool,
  covering both shapes (plain standalone tool vs. `RawServiceTypeCall`
  subclass), how to find a service type's `SERVICE_TYPE_URI`, and a
  load-order gotcha specific to this folder's `require_rel` usage. Linked
  from the main `README.md`.

### Changed

- `mcp_call_tool`'s error handling generalized from a per-tool exception
  whitelist to one `rescue StandardError` at the dispatch level, now that
  tool implementations are decoupled from the router — a new tool doesn't
  need the router to know which exception classes it might raise.
