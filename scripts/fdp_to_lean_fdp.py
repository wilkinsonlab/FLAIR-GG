#!/usr/bin/env python3
"""Move a bank's metadata from its reference-implementation FDP into its Lean FDP repository.

    python3 scripts/fdp_to_lean_fdp.py https://bgusal.linkeddata.systems ../FLAIR-GG-STATIC-SITES/bgusal-fdp

The target is a clone of the bank's fork of FLAIR-GG/fdp-ecosystem-template, already rebased with
`scripts/set-base.sh https://flair-gg.github.io/<repository>/fdp/`. This script:

1. crawls the live FDP one resource at a time (FDP -> catalog -> dataset -> distribution -> data
   services), because a reference-implementation FDP never bundles a resource's children;
2. writes <target>/fdp/index/catalog.ttl (the FDP) and <target>/fdp/catalogs/catalog.ttl (catalog,
   dataset, distribution, data services), with IRIs under the target's fdp.config.json baseIri.

Kept: everything the FDP Index and the VP read (titles, descriptions, service types, endpoints,
OpenAPI links, themes, keywords, contact points, publishers, licences, dates, vpConnection).
Dropped: reference-implementation internals (LDP containers, profiles, metrics, identifier nodes,
software version, rdfs:label copies of titles) and links into the old FDP, which is shut down.
Renamed: fdp-o metadataIssued/Modified -> dcterms:issued/modified, dcterms:keyword (not a DCMI
term) -> dcat:keyword, foaf:homePage (not a FOAF term) -> dcat:landingPage.

Then run the target's `python3 scripts/validate.py` and check the result with
scripts/check_lean_fdp_harvest.py before pushing. It overwrites both files: run it once, then edit by hand.
Needs rdflib.
"""
import json
import re
import sys
import urllib.request
from collections import Counter
from datetime import date
from pathlib import Path

from rdflib import BNode, Graph, Literal, Namespace, URIRef
from rdflib.namespace import DCTERMS, FOAF, RDF, RDFS, XSD

DCAT = Namespace("http://www.w3.org/ns/dcat#")
FDPO = Namespace("https://w3id.org/fdp/fdp-o#")
LDP = Namespace("http://www.w3.org/ns/ldp#")
R3D = Namespace("http://www.re3data.org/schema/3-0#")
PIM = Namespace("http://www.w3.org/2000/10/swap/pim/doc#")
EJP = Namespace("https://w3id.org/ejp-rd/vocabulary#")
VCARD = Namespace("http://www.w3.org/2006/vcard/ns#")
EDAM = Namespace("http://edamontology.org/")
FLAIR = Namespace("https://w3id.org/flair-gg-app/flair-gg-application-ontology.owl#")
SIO = Namespace("http://semanticscience.org/resource/")

# Cloudflare in front of the bank hosts answers 403 to Python's default User-Agent.
USER_AGENT = "curl/7.81.0"
CHILD_LINKS = [FDPO.metadataCatalog, DCAT.dataset, DCAT.distribution, DCAT.accessService, DCAT.service]
SERVICE_SLUG = {EDAM.format_3790: "service-sparql", FLAIR.IUCN_categorization: "service-iucn",
                FLAIR.Coordinates_by_species: "service-species-location"}
DROP = {RDFS.label, FDPO.metadataIdentifier, R3D.repositoryIdentifier, FDPO.fdpSoftwareVersion,
        SIO.SIO_000628, DCTERMS.hasVersion, FDPO.metadataCatalog, DCTERMS.isPartOf}
RENAME = {FDPO.metadataIssued: DCTERMS.issued, FDPO.metadataModified: DCTERMS.modified,
          URIRef(str(DCTERMS) + "keyword"): DCAT.keyword, URIRef(str(FOAF) + "homePage"): DCAT.landingPage}
FDP_PATHS = ("catalog/", "dataset/", "distribution/", "dataservice/", "dataquery/", "profile/", "metrics/")  # JBO: dataquery/
IANA = "https://www.iana.org/assignments/media-types/"


def slug(text):
    return re.sub(r"[^a-z0-9]+", "-", str(text).lower()).strip("-")


def crawl(root):
    """Every resource of the FDP, each fetched on its own, merged into one graph."""
    graph, seen, queue = Graph(), set(), [root]
    while queue:
        url = queue.pop(0)
        if url in seen or not url.startswith(root):
            continue
        seen.add(url)
        req = urllib.request.Request(url, headers={"Accept": "text/turtle", "User-Agent": USER_AGENT})
        g = Graph().parse(data=urllib.request.urlopen(req, timeout=30).read().decode(), format="turtle",
                          publicID=url)
        graph += g
        for p in CHILD_LINKS:
            queue += [str(o) for o in g.objects(URIRef(url), p)]
    print(f"crawled {len(seen)} resources from {root}")
    return graph


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    old_root, target = sys.argv[1].rstrip("/"), Path(sys.argv[2])
    cfg = json.loads((target / "fdp.config.json").read_text())
    base, site, repo = cfg["baseIri"], cfg["siteUrl"], cfg["repository"]
    src = crawl(old_root)

    root_old = URIRef(old_root)
    catalogs = sorted(src.objects(root_old, FDPO.metadataCatalog))
    empty = [c for c in catalogs if not list(src.objects(c, DCAT.dataset))]
    catalogs = [c for c in catalogs if c not in empty]  # an empty catalog is not carried over (SIMPATHIC had two)
    assert len(catalogs) == 1, f"expected one non-empty catalog, found {catalogs}"
    cat_old = catalogs[0]
    datasets = sorted(src.objects(cat_old, DCAT.dataset))
    dists = sorted(d for ds in datasets for d in src.objects(ds, DCAT.distribution))
    services = sorted({s for d in dists for s in src.objects(d, DCAT.accessService)})
    resources = [cat_old, *datasets, *dists, *services]

    index_ns = base + "index/catalog.ttl#"  # the FDP and its nodes: hash IRIs in the index file
    doc = base + "catalogs/catalog.ttl"
    this = Namespace(doc + "#")
    root_new = URIRef(index_ns + "fdp")

    # Old IRI -> new IRI. Catalog-level resources become hash IRIs in fdp/catalogs/catalog.ttl.
    new = {root_old: root_new, cat_old: this.catalog}
    for i, d in enumerate(datasets):
        new[d] = this["dataset" if len(datasets) == 1 else f"dataset-{i + 1}"]
    def is_download(d):  # a file to download (SIMPATHIC's cell lines), not the banks' SPARQL distribution
        return src.value(d, DCAT.downloadURL) is not None and not any(
            src.value(s, DCTERMS.type) == EDAM.format_3790 for s in src.objects(d, DCAT.accessService))
    for i, d in enumerate(dists):
        kind = "download" if is_download(d) else "sparql"
        new[d] = this[f"distribution-{kind}" if sum(is_download(x) == is_download(d) for x in dists) == 1
                      else f"distribution-{i + 1}"]
    for s in services:
        new[s] = this[SERVICE_SLUG.get(src.value(s, DCTERMS.type)) or "service-" + slug(src.value(s, DCTERMS.title))]
    # Hash nodes the reference implementation hangs off each resource (#publisher, #accessRights). A resource
    # copied from an older one in the old FDP can still point at that one's #accessRights (JBO's dataset).
    for old in list(new):
        for p, o in src.predicate_objects(old):
            borrowed = p == DCTERMS.accessRights and isinstance(o, URIRef) and "#" in str(o) \
                and str(o).startswith(old_root + "/") and (o, DCTERMS.description, None) in src
            if isinstance(o, URIRef) and (str(o).startswith(str(old) + "#") or borrowed) and p not in DROP:
                frag = str(o).split("#", 1)[1]
                ns = Namespace(index_ns) if old == root_old else this
                name = slug(frag) if old == root_old else f"{str(new[old]).split('#')[1]}-{slug(frag)}"
                if p == DCTERMS.accessRights:  # identical rights statements: one node per document
                    desc = str(src.value(o, DCTERMS.description))
                    name = "access-rights" if old == root_old else (
                        "access-open" if "no access restriction" in desc else f"access-{slug(desc)[:40]}")
                new[o] = ns[name]

    def in_old_fdp(o):
        """The old FDP's own resources - not the bank's API and SPARQL endpoints on the same host."""
        s = str(o)
        return s.rstrip("/") == old_root or s.startswith(old_root + "#") or \
            any(s.startswith(f"{old_root}/{p}") for p in FDP_PATHS)

    # The bank's own contact page, for contact points that pointed at the old FDP itself: the root's own,
    # else the one its catalogs, datasets and services use most (JBCLM's root named only the old FDP).
    def contact_urls(subjects):
        return [u for s in subjects for c in src.objects(s, DCAT.contactPoint) for u in src.objects(c, VCARD.url)
                if not in_old_fdp(u)]
    others = Counter(contact_urls(resources)).most_common(1)
    bank_contact = next(iter(contact_urls([root_old])), others[0][0] if others else None)

    index, cat = Graph(), Graph()
    for g in (index, cat):
        for prefix, ns in [("dcat", DCAT), ("dcterms", DCTERMS), ("foaf", FOAF), ("xsd", XSD), ("fdp", FDPO),
                           ("r3d", R3D), ("ldp", LDP), ("pim", PIM), ("vcard", VCARD), ("ejp", EJP),
                           ("edam", EDAM), ("flair", FLAIR)]:
            g.bind(prefix, ns)
    index.bind("", Namespace(index_ns))
    cat.bind("this", this)
    cat.bind("am", Namespace(base + "vocab/access-methods.ttl#"))
    notes = []

    def copy(old, out, seen):
        for p, o in src.predicate_objects(old):
            if p in DROP or (p == RDF.type and o == DCAT.Resource):
                continue
            if old == root_old and (p in (DCAT.endpointURL, DCAT.endpointDescription) or
                                    (p == RDF.type and o == DCAT.DataService)):
                continue  # the reference FDP's own service and its API docs; the static FDP is not a service
            if p == DCTERMS.conformsTo and str(o).startswith(old_root + "/profile/"):
                continue
            p = RENAME.get(p, p)
            if p == DCAT.mediaType and isinstance(o, Literal):
                o = URIRef(IANA + str(o))
            if p == DCAT.keyword and isinstance(o, URIRef):  # dcat:keyword is a literal; an IRI is a theme
                p = DCAT.theme
            if isinstance(o, Literal) and o.datatype is None and str(o) != " ".join(str(o).split()):
                o = Literal(" ".join(str(o).split()), lang=o.language)  # stray newlines, double spaces
            if p == VCARD.url and in_old_fdp(o) and bank_contact:
                notes.append(f"contact {o} (the old FDP) -> {bank_contact}")
                o = bank_contact
            o = new.get(o, o)
            if isinstance(o, URIRef) and in_old_fdp(o):
                notes.append(f"dropped {p} {o} (points into the old FDP)")
                continue
            out.add((new.get(old, old), p, o))
            if isinstance(o, BNode) and o not in seen:
                seen.add(o)
                copy(o, out, seen)

    copy(root_old, index, set())
    for old, n in new.items():  # root-level hash nodes (publisher, access rights)
        if str(n).startswith(index_ns) and n != root_new:
            copy(old, index, set())
    for old in resources:
        copy(old, cat, set())
    for old, n in new.items():  # catalog-level hash nodes
        if str(n).startswith(doc + "#") and old not in resources:
            copy(old, cat, set())

    # The FDP: types, links to its catalog, and the Lean FDP template's own statements.
    for t in (FDPO.MetadataService, FDPO.FAIRDataPoint, R3D.Repository):
        index.add((root_new, RDF.type, t))
    index.set((root_new, FDPO.hasCatalog, this.catalog))
    index.set((root_new, FDPO.metadataCatalog, this.catalog))
    index.set((root_new, LDP.contains, URIRef(doc)))
    index.set((root_new, DCTERMS.hasPart, URIRef(base + "index/contributors.ttl")))
    index.set((root_new, DCAT.landingPage, URIRef(site)))
    index.set((root_new, PIM.persistencePolicy, URIRef(f"https://github.com/{repo}/blob/main/PERSISTENCE.md")))
    for i in dict.fromkeys([str(root_new), site]):
        index.add((root_new, DCTERMS.identifier, Literal(i)))

    # The distribution: the template's access method, accessURL and "How to get it" recipe.
    for d_old in dists:
        d = new[d_old]
        if is_download(d_old):
            url, media = src.value(d_old, DCAT.downloadURL), src.value(d_old, DCAT.mediaType)
            rdf = str(media).rsplit("/", 2)[-2:] in (["text", "turtle"], ["application", "n-triples"],
                                                     ["application", "n-quads"], ["application", "rdf+xml"],
                                                     ["application", "ld+json"])
            cat.set((d, DCTERMS.type, URIRef(base + "vocab/access-methods.ttl#" + ("rdf-dump" if rdf else "bulk-download"))))
            cat.set((d, DCAT.accessURL, url))
            old_desc = cat.value(d, DCTERMS.description)
            fmt = str(media).split("media-types/")[-1] if media else "file"
            recipe = f"How to get it: download {url} ({fmt})."
            cat.set((d, DCTERMS.description, Literal(f"{recipe} {old_desc}" if old_desc else recipe)))
            continue
        sparql = [s for s in src.objects(d_old, DCAT.accessService) if src.value(s, DCTERMS.type) == EDAM.format_3790]
        endpoint = src.value(sparql[0], DCAT.endpointURL) if sparql else None
        cat.set((d, DCTERMS.type, URIRef(base + "vocab/access-methods.ttl#sparql-endpoint")))
        if endpoint:
            cat.set((d, DCAT.accessURL, endpoint))
        old_desc = cat.value(d, DCTERMS.description)
        recipe = (f"How to get it: send SPARQL 1.1 queries to {endpoint}. The bank's REST lookups are listed as "
                  f"further access services.")
        cat.set((d, DCTERMS.description, Literal(f"{recipe} {old_desc}" if old_desc else recipe)))

    # The address the website serves each resource at: what the FAIR tests look for.
    site_fdp = site.rstrip("/") + "/fdp/"
    for old in resources:
        n = new[old]
        for i in dict.fromkeys([str(n), site_fdp + str(n)[len(base):]]):
            cat.add((n, DCTERMS.identifier, Literal(i)))
    cat.add((URIRef(doc), FOAF.primaryTopic, this.catalog))

    header = f"# Migrated on {date.today().isoformat()} from the reference-implementation FDP at {old_root}\n" \
             f"# by FLAIR-GG/scripts/fdp_to_lean_fdp.py.\n\n"
    for folder, g in (("index", index), ("catalogs", cat)):
        (target / "fdp" / folder).mkdir(parents=True, exist_ok=True)
        (target / "fdp" / folder / "catalog.ttl").write_text(header + g.serialize(format="turtle"))
    print(f"wrote fdp/index/catalog.ttl ({len(index)} triples) and fdp/catalogs/catalog.ttl ({len(cat)} triples)")
    for n in notes:
        print("  note:", n)


if __name__ == "__main__":
    main()
