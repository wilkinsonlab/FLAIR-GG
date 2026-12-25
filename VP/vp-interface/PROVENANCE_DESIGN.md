# Provenance for the MCP tools — design spike

> **Since then (implemented):** `collection_timing` stores a nanopub in the
> LDP (0.4.5, `lib/mcp_tools/timing/publication.rb`), and every DataService
> execution stores `<key>.nq` with one nanopub per provider next to its
> results (0.4.8, `lib/serviceoutput_processers/service_nanopubs.rb`). Both
> are stored and resolvable, not ephemeral `urn:` nanopubs as section 1
> proposed. They credit the endpoint; decision A (credit the DCAT
> publisher) is still open.
>
> **2026-12-25:** the MCP tools, `collection_timing` among them, moved to the
> Germplasm.NET MCP server (https://github.com/wilkinsonlab/germplasm.net,
> folder `mcp/`). The paths to `lib/mcp_tools/` below are history. The shared
> nanopub and LDP code the VP's own service nanopubs use is now
> `lib/provenance/`.

Status: **proposal for review, nothing implemented.** Written 2026-12-09;
updated the same day for the `species_location` tool and VP 0.4.2 (five tools
now: `keyword_search`, `sparql_query`, `iucn_endangerment_status`,
`species_location`, plus the shared `RawServiceTypeCall` base).

## 1. Goal and constraints

The MCP tools (`lib/mcp_tools/`) return bare JSON with no provenance. The data
is federated across independently run germplasm-bank FAIR Data Points, so the
agent (and the user reading its answer) should be able to say *which bank said
what, and when*.

Decisions already taken (discussion, 2026-12-09):

- **Purpose: credit and trust, not interoperability.** Each bank gets proper
  attribution. The data does not need converting to RDF.
- **Nanopublication object model** (the lab's convention), but **ephemeral**:
  fake `urn:` IRIs, unsigned, never stored, never resolvable, never published.
- **Design only.** No code, no new tool, no storage, no signing.

## 2. What the server knows today

| Tool | Returns now | Provenance implicitly there | Missing |
|---|---|---|---|
| `keyword_search` | array of `Discoverable` (`source`, `contact`, `resource`, `title`, …) | the matching resource and its vCard URL | index queried, time, keyword echo, VP version |
| `sparql_query` | array of bare rows | nothing | the query as run (the `LIMIT` is added silently), index, time |
| `iucn_endangerment_status` (via `RawServiceTypeCall`) | object keyed by provider endpoint URL → raw body or `{"error"}` | the endpoint URL | time, HTTP status, content type, service-type URI, who the bank *is* |
| `species_location` (standalone, added in 0.4.1) | object keyed by provider endpoint URL → `{records, without_coordinates, rows}` or `{"error"}`; rows are the bank's CSV fields **plus VP-computed** `decimal_latitude`/`decimal_longitude`/`coordinate_format`/`multi_site` | the endpoint URL; the description explains the added columns, but the output does not mark them | time, HTTP status, the `species_name` asked, which fields are the bank's and which the VP's, who the bank *is* |

`species_location` differs from the IUCN tool in two ways that matter here: it
takes a parameter, and it does **not** return the bank's bytes. `CoordinateParser`
rewrites each row, so the VP is a *derivation step* between the bank and the
agent. See section 5b.

Two kinds of provenance, deliberately separated:

- **Retrieval provenance** (about this response): known to the server today —
  VP version (`VERSION`), `VPConfig::FDPINDEX`/`FDPSPARQL`, tool and arguments,
  timestamps, per-provider endpoint/status/content type, service-type URI.
- **Source provenance** (about the bank and its data): lives in the FDP/DCAT
  record the service was discovered under. A cached IUCN data-service record
  (jbo) shows what is there: `dct:publisher`, `dct:license`
  (CC BY-NC-ND 3.0), `fdp-o:metadataIssued`/`metadataModified`, the bank's title,
  `dcat:endpointURL`. The tools do not read any of it today. Provider *response
  bodies* are opaque, so this design makes **no claims about their content**.

One observation from the same cache: it records the jbo endpoint as
`https://jbo.bgv.cbgp.upm.es`, while the live index lists
`https://jbo.linkeddata.systems`. Hosts move (the ongoing migration), so a bare
host is a weak identity for credit. See open decision A.

## 3. The pattern: one nanopub per provider response, opaque payload

For each provider that answers, one nanopub:

| Graph | Contents | Notes |
|---|---|---|
| assertion | a minted node `sub:output` with the raw payload as a literal (`sio:SIO_000300`, has-value), `dct:format` (media type from the response) and a `sha256:` digest | no claim about what the payload *means* |
| provenance | `prov:wasAttributedTo` the bank (its DCAT publisher node), `prov:wasDerivedFrom` the provider endpoint, `prov:wasGeneratedBy` a `prov:Activity` (time, service-type URI, tool, HTTP status) | **credit lives here** |
| pubinfo | creator = the VP (`urn:` agent + version), created, licence | the bank is deliberately **not** `dct:creator`: it did not author or sign this nanopub |

Choices worth reviewing:

- **Minted IRI instead of a blank node** (`sub:output`, not `_:abc123`): stable
  for any later skolemization/hashing, and the provenance graph can refer to it.
- **Digest** so a payload that is truncated, or left out to save tokens, can
  still be tied to the exact bytes that were retrieved.
- **`prov:Entity` as the node type.** I could not verify the exact SIO "output"
  class IRI offline; `sio:SIO_000300` (has-value) is already used 13 times in
  this repo. Swap in the SIO output class once checked — nothing else changes.
- **Licence.** The cached records carry CC BY-NC-ND 3.0 (and CC BY 4.0 for the
  BGV root FDP). The example copies the source licence into pubinfo rather than
  having the VP assert its own. Whether a wrapped redistribution is compatible
  with an ND licence is a question for the lab, not something this design
  decides.

### Honest limits

Unsigned and unresolvable means this is an **attribution statement made by the
VP**, not verifiable proof, and nobody can dereference it. That is acceptable for
the stated purpose (credit, not trust-by-cryptography), but the tool
description should not oversell it.

## 4. Worked example

> **Illustrative.** The live index (`index.linkeddata.systems`) returned
> Cloudflare 522 while this was written, so no real provider response could be
> fetched. The payload rows are placeholders. The endpoint, licence and the
> general shape come from a real cached DCAT record; time and "HTTP 200" are
> example values.

### (a) Today

```json
{"https://jbo.linkeddata.systems/...": "scientificName,iucnCategory\nExample species 1,VU\nExample species 2,EN\n"}
```

### (b) One unsigned nanopub per provider (TriG)

```trig
@prefix this: <urn:flair-gg:np:f47ac10b-58cc-4372-a567-0e02b2c3d479> .
@prefix sub: <urn:flair-gg:np:f47ac10b-58cc-4372-a567-0e02b2c3d479#> .
@prefix np: <http://www.nanopub.org/nschema#> .
@prefix prov: <http://www.w3.org/ns/prov#> .
@prefix dct: <http://purl.org/dc/terms/> .
@prefix xsd: <http://www.w3.org/2001/XMLSchema#> .
@prefix sio: <http://semanticscience.org/resource/> .

sub:Head {
  this: a np:Nanopublication ;
    np:hasAssertion sub:assertion ;
    np:hasProvenance sub:provenance ;
    np:hasPublicationInfo sub:pubinfo .
}

sub:assertion {
  sub:output a prov:Entity ;
    dct:format "text/csv" ;
    dct:identifier "sha256:d8c4a3f2b7cebc161d03de77bd5bbf2e97a706643579be2d187c09caa3127b1d" ;
    sio:SIO_000300 """scientificName,iucnCategory
Example species 1,VU
Example species 2,EN
""" .
}

sub:provenance {
  sub:assertion prov:wasAttributedTo <https://jbo.bgv.cbgp.upm.es#publisher> ;
    prov:wasDerivedFrom <https://jbo.bgv.cbgp.upm.es> ;
    prov:wasGeneratedBy sub:retrieval .
  sub:retrieval a prov:Activity ;
    prov:startedAtTime "2026-12-09T11:17:25Z"^^xsd:dateTime ;
    prov:used <https://w3id.org/flair-gg-app/flair-gg-application-ontology.owl#IUCN_categorization> ;
    dct:description "iucn_endangerment_status: GET against the provider's IUCN_categorization data service, HTTP 200" .
}

sub:pubinfo {
  this: dct:creator <urn:flair-gg:vp:flair-gg-vp-server> ;
    dct:created "2026-12-09T11:17:25Z"^^xsd:dateTime ;
    dct:license <http://rdflicense.appspot.com/rdflicense/cc-by-nc-nd3.0> .
  <urn:flair-gg:vp:flair-gg-vp-server> dct:hasVersion "0.4.2" .
}
```

Checked while writing: the TriG parses with `RDF::TriG::Reader` (4 graphs,
19 quads), and the payload literal round-trips byte-for-byte and matches its
SHA-256.

### Cost

For this 70-byte payload the nanopub is 1,595 bytes: about **1.5 KB fixed
overhead per provider** (about 1.1 KB without the `@prefix` lines). With six
providers that is roughly 9 KB (very roughly 2–3k tokens) per call, regardless
of payload size, so it matters for small payloads and is negligible for large
ones. Two cheap levers: shorten or drop prefixes the agent doesn't need, and
share one prefix block across all of a call's nanopubs.

## 5. The two index-derived tools

`keyword_search` and `sparql_query` are answered from the FDP Index, not from
one bank, so "credit each bank" does not map one-to-one.

- **Recommendation:** return a *small plain provenance object* alongside the
  rows (index URL, tool, the exact query/keyword as executed including the
  auto-added `LIMIT`, retrieved-at, VP version). The rows already name their
  resources and sources, which is where per-bank credit comes from.
- **Alternative:** one nanopub per call, rows as an opaque JSON literal,
  provenance = index + query. Consistent with section 3, but the rows are
  structured data the agent has to reason over, and wrapping them in a TriG
  string literal makes them harder to read for little attribution gain.

## 5b. `species_location`: per-bank credit, but not an opaque payload

This tool is per-bank like the IUCN one, so section 3's credit model applies.
The payload part does not, for two reasons:

- **The VP changes the data.** Each bank's CSV is parsed and the VP adds
  `decimal_latitude`, `decimal_longitude`, `coordinate_format` (and
  `multi_site`). Credit must say which fields are the bank's own and which the
  VP computed, or a wrong conversion would be attributed to the bank. In PROV
  terms: the delivered rows `prov:wasDerivedFrom` the bank's response *via* a
  second activity (coordinate normalisation by `CoordinateParser`, VP
  version), alongside the retrieval activity from section 3. The digest should
  be of the bank's original CSV bytes (what the bank actually said), which
  means it can no longer be a digest of the literal that is delivered.
- **The payload is structured JSON the agent must compute over** (plot, map,
  count rows left off). Wrapping it in a TriG string literal means escaping
  every backslash and quote in the JSON, which is error-prone for a model to
  read back and costs tokens for no gain.

**Recommendation:** for this tool keep the JSON shape and add a `provenance`
key *inside each bank's value*, next to `records`/`rows`, carrying the same
facts the nanopub's provenance and pubinfo graphs would: the attributed bank,
endpoint, retrieved-at, `species_name` as asked, digest of the bank's original
bytes, and a `derived_fields` list naming the VP-added columns. Fields are
named from the same PROV/DCT terms, so it can be rendered as a section 3
nanopub later (assertion = the rows, provenance/pubinfo = this block) if
nanopubs become the exchange format. The IUCN tool, whose payload really is
opaque text, is the better first candidate for the full nanopub form.

Note the same split now exists across the tools: opaque text → nanopub;
structured data the agent computes over → plain provenance block. That is a
deliberate split, not an inconsistency, but it should be a conscious decision
(see G).

## 6. Open decisions

| | Question | Recommendation |
|---|---|---|
| A | How is a bank identified for credit? | The DCAT record's `dct:publisher` node as the attributed agent, plus the endpoint as `wasDerivedFrom`. The FDP record graphs appear to be cached already (`cache/*.marsh`), so this may need no extra network call — to confirm. The endpoint host alone is weaker because hosts move. |
| B | Granularity | One nanopub per provider response (not per call, not per row). |
| C | `urn:` scheme | `urn:flair-gg:np:<uuid>` for nanopubs and `urn:flair-gg:vp:<name>` for the VP agent, as in the example. Never resolvable by design. |
| D | Output shape for the index-derived tools | Plain small provenance object (section 5). |
| E | Does the nanopub *replace* the bare payload? | Yes for raw service calls: sending both would double the tokens. The agent reads data and credit together. This changes the output shape, so tool descriptions, a version bump and a changelog entry come with it. |
| F | Signing, trusty URIs, storage, a `get_provenance` tool | Out of scope. Unsigned `urn:` nanopubs need none of them. Revisit only if re-publishable nanopubs become a goal. |
| G | One provenance form for every tool, or one per payload type? | Per payload type (section 5b): full nanopub for opaque text (IUCN), plain provenance block for structured data (`species_location`, `keyword_search`, `sparql_query`). One shared builder supplies the common facts to both. |
| H | How should VP-derived fields be credited? | Name them explicitly in the provenance (`derived_fields`) and record the derivation as its own activity, so the bank is never credited with the VP's conversion. Applies to any future tool that post-processes provider data. |

## 7. Implementation sketch (not for now)

- A small builder under `lib/mcp_tools/` (e.g. `Provenance::Nanopub.for_response`)
  using the `linkeddata` gem's `RDF::TriG` writer, which is already in the
  bundle, so no new gem is expected (to confirm).
- `RawServiceTypeCall.call` returns one nanopub per provider in place of the
  raw body; failed providers get a nanopub whose assertion is the error
  string, so a dead bank is still credited/identified.
- `SpeciesLocation.call` (which does not inherit from `RawServiceTypeCall`,
  but reuses its discovery and `Service.execute_get`) gets the per-bank
  `provenance` block from section 5b. The builder should take the bank's
  original response body, so the digest covers what the bank sent, before
  `rows_from_csv` rewrites it.
- Update each tool's `DESCRIPTION` so the agent knows how to read the new
  shape and to credit banks by name. Descriptions are behaviour here:
  `spec/mcp_tool_descriptions_spec.rb` already pins wording per tool, and the
  provenance wording should get the same treatment. Add routing/tool specs in
  `spec/mcp_routes_spec.rb` using the existing `stub_vp` pattern.
- Version bump + `CHANGELOG.md` entry (the output shape changes).
