## Utility scripts for the FLAIR-GG Project


### Moving a bank's FDP to a Lean FDP on GitHub Pages

- `fdp_to_lean_fdp.py <old-fdp-url> <lean-fdp-repo>` crawls a bank's reference-implementation FDP and
  writes its metadata into the bank's fork of `FLAIR-GG/fdp-ecosystem-template`
  (`fdp/index/catalog.ttl` and `fdp/catalogs/catalog.ttl`). Run it once, then edit by hand.
- `check_lean_fdp_harvest.py <site-url> <built-_site-folder>` runs the Lean FDP Index's own ingest over
  the locally built site, then the VP's discovery queries, before anything is pushed.

Both need `rdflib`; the check also needs `requests`, `pyyaml` and a Lean-FDP-Index checkout. See each
script's docstring for the full steps. BGUSAL (FLAIR-GG/bgusal-fdp) was the first bank moved, on 2026-12-21.
