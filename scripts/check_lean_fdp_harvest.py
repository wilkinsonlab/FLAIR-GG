#!/usr/bin/env python3
"""Check, before pushing, that a Lean FDP will be harvested and found as the VP expects.

    python3 scripts/check_lean_fdp_harvest.py https://flair-gg.github.io/bgusal-fdp/ ../FLAIR-GG-STATIC-SITES/bgusal-fdp/_site

Runs Lean-FDP-Index's own ingest (traversal, QC, splitting) over the locally built site
(scripts/build-site.sh in the Lean FDP repository), reading every URL under the site address from
that folder instead of the web, then runs the VP's discovery queries over what the index stored.
Nothing is sent to the real index. Endpoint liveness checks do go to the bank's real API and SPARQL endpoint.

Needs rdflib, requests and pyyaml, and a Lean-FDP-Index checkout: LEAN_FDP_INDEX_SRC
(default ~/CODE/Lean-FDP-Index/src). If the FDP's IRIs are a w3id that redirects to the site's fdp/
folder (SIMPATHIC: https://w3id.org/simpathic/fdp/), set BASE_IRI to it; IRIs under it are then read
from the built site too, and the FDP is ingested at its w3id IRI. FAIR Champion QC, if the real index runs it, is not simulated.
"""
import os
import pathlib
import sys

sys.path.insert(0, os.environ.get("LEAN_FDP_INDEX_SRC", os.path.expanduser("~/CODE/Lean-FDP-Index/src")))
import rdflib  # noqa: E402
from lean_fdp_index import failure_log, fetch, ingest, registry  # noqa: E402

if len(sys.argv) != 3:
    sys.exit(__doc__)
SITE_URL, SITE_DIR = sys.argv[1].rstrip("/") + "/", pathlib.Path(sys.argv[2])
BASE_IRI = os.environ.get("BASE_IRI")  # a w3id redirecting to SITE_URL + "fdp/"


def local_fetch(url, timeout=15):
    url = url.split("#")[0]
    if BASE_IRI and url.startswith(BASE_IRI):
        url = SITE_URL + "fdp/" + url[len(BASE_IRI):]
    path = SITE_DIR / url[len(SITE_URL):] if url.startswith(SITE_URL) else None
    if not path or not path.is_file():
        raise fetch.FetchError(f"not in the built site: {url}")
    return path.read_text(), "turtle"


fetch.fetch_rdf = local_fetch
entries, failures = {}, []
registry.upsert_on_success = lambda store, uri, url, report, now, **kw: entries.__setitem__(
    uri, (report.verdict.value, kw.get("resource_type"), kw.get("title"), report.warnings))
failure_log.log_failure = lambda url, reason, now: failures.append((url, reason))


class Store:
    def __init__(self):
        self.ds = rdflib.Dataset()

    def put_graph(self, uri, turtle):
        g = self.ds.graph(rdflib.URIRef(uri))
        g.remove((None, None, None))
        g.parse(data=turtle, format="turtle")


store = Store()
index_file = (BASE_IRI or SITE_URL + "fdp/") + "index/catalog.ttl"
result = ingest.ingest(index_file + "#fdp", index_file, store)
print("Index entries:")
for uri, (verdict, rtype, title, warnings) in sorted(entries.items()):
    print(f"  {verdict:22} {str(rtype):14} {uri}  [{title}]")
    for w in warnings:
        print("      warning:", w[:200])
for f in failures:
    print("  REJECTED:", *f)

union = rdflib.Graph()
for g in store.ds.graphs():
    union += g
P = """PREFIX dcat: <http://www.w3.org/ns/dcat#> PREFIX dcterms: <http://purl.org/dc/terms/>
PREFIX ejp: <https://w3id.org/ejp-rd/vocabulary#> PREFIX fdp: <https://w3id.org/fdp/fdp-o#>
PREFIX vcard: <http://www.w3.org/2006/vcard/ns#> """
print("\nVP: top-level FDPs")
for r in union.query(P + "SELECT DISTINCT ?r ?t WHERE { ?r a fdp:FAIRDataPoint ; dcterms:title ?t ; "
                         "ejp:vpConnection ejp:VPDiscoverable }"):
    print("  ", r.r, "|", r.t)
print("VP: data services by type (collect_similar_services_query)")
for r in union.query(P + """SELECT DISTINCT ?type ?title ?endpoint ?openapi ?contact WHERE {
  ?s ejp:vpConnection ejp:VPDiscoverable ; a dcat:DataService ; dcterms:title ?title ;
     dcat:endpointURL ?endpoint ; dcat:endpointDescription ?openapi ; dcterms:type ?type .
  OPTIONAL { ?s dcat:contactPoint ?c . ?c vcard:url ?contact } }"""):
    print("  ", str(r.type).split("#")[-1].split("/")[-1], "|", r.title, "|", r.endpoint, "|", r.openapi, "|", r.contact)
print("VP: other discoverable resources")
for r in union.query(P + """SELECT DISTINCT ?r ?type ?title WHERE { ?r ejp:vpConnection ejp:VPDiscoverable ;
  dcterms:title ?title ; a ?type . FILTER(?type IN (dcat:Catalog, dcat:Dataset, dcat:Distribution)) }"""):
    print("  ", str(r.type).split("#")[-1], "|", r.title)
sys.exit(1 if failures else 0)
