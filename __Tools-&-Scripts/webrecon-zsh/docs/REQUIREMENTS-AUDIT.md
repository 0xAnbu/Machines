# Requirements audit — version 1.0.0

This audit is intentionally conservative. A requirement is **implemented and tested** only when the implementation and a test in `tests/` provide evidence. The build environment used for this delivery did not contain Zsh, so the Zsh executable and integration tests could not be run here.

| Area | Status | Evidence / gap |
|---|---|---|
| Zsh executable, curl HTTP client, GET-only passive behavior | Implemented, not tested | `webrecon.zsh`; Zsh unavailable in build environment |
| CLI help/version/list sections | Implemented, not tested | Dynamic help reads `config/sections.tsv`; smoke tests require Zsh |
| URL arguments, URL files, stdin, Dirsearch parsing | Partially implemented | URL arguments, files and stdin paths exist; parser currently recognizes one common Dirsearch format only; validation is structural, not a complete RFC URL parser |
| Input errors and deduplication | Partially implemented | Duplicate request strings are deduplicated; normalization does not fully canonicalize equivalent host/port spellings; malformed entries are reported |
| Query and percent-encoded path identity | Implemented, not tested | Request identity preserves request string and query; fragments are removed |
| HTTP body/header/metadata separation | Implemented, not tested | Separate files and curl `--dump-header` / `--output` / `--write-out` |
| Redirects not followed; HTTP error responses distinct from transport errors | Implemented, not tested | No `--location`; HTTP status stored independently from curl exit code |
| Curl diagnostics and TLS verification | Partially implemented | TLS verification defaults to curl's secure default; diagnostics saved only in verbose mode; connection metadata is limited |
| Persistent origin/endpoint cache | Partially implemented | SHA-256 directory identifiers, endpoint record and metadata validation; origin `index.json`/manifest inventory not implemented, inventory is reconstructed by walking metadata files |
| Atomic cache refresh and failed-refresh preservation | Partially implemented | Stage directory and endpoint lock; replacement uses backup/rename sequence, not a single atomic directory exchange; stale lock recovery and robust cross-process inventory coordination are limited |
| `--refresh` semantics | Implemented, not tested | Refreshes supplied endpoints only |
| `--refresh-all` semantics | Partially implemented | Reconstructs inventory from metadata and merges supplied URLs; no explicit empty-inventory message and some corrupt metadata handling is best-effort |
| `--no-cache` | Partially implemented | Uses temporary record path and removes it; fetching still uses the same cache-write routine against the temporary location |
| `--cache-only` | Partially implemented | Does not fetch when record is absent; exit code currently may be `1` rather than documented `3` |
| `--jobs` concurrency | Not implemented | Option is parsed but requests are sequential; it must not be interpreted as parallel execution |
| Retry policy | Partially implemented | Retries a selected set of curl transport exit codes; exact behavior has not been executed in this environment |
| Section registry and dynamic help | Partially implemented | Registry drives help and handler lookup, but adding a section with a new handler still requires adding a Zsh function to the main file |
| Pattern configuration | Partially implemented | TSV pattern registry supports literal/regex patterns, explanations, severity and confidence; allowlists/exclusions are not implemented |
| Required analysis sections | Partially implemented | All nine named detectors are registered and pattern-backed; URL extraction reports matching lines rather than structured URL objects, and security-header detector reports observed headers rather than assessing absence/weakness comprehensively |
| Binary and oversized bodies | Partially implemented | Size limit check exists; binary detection is heuristic and needs validation; skip is reported |
| Secret redaction | Partially implemented | Redacts long token-like substrings in excerpts, but is not a comprehensive secret-specific redaction engine and should be strengthened before production use |
| Terminal control sanitization | Partially implemented | Excerpts replace selected controls and truncate output; broader ANSI/control escaping is not fully implemented |
| Reports separate from cache | Implemented, not tested | Reports written under output directory; raw record files are not used for report output |
| Report confidentiality / query redaction | Not implemented | Target URL output may include query strings; operators should avoid sensitive query parameters until redaction is added |
| Exit-code distinctions | Partially implemented | Usage and internal errors have dedicated statuses; status `3` is documented but not consistently returned |
| Deterministic local tests | Implemented, not tested | `tests/mock_server.py`, `tests/test_webrecon.py`; could not run because Zsh is absent |
| Full requested regression coverage | Not implemented | Tests do not yet cover concurrency, TLS failures, timeouts, retries, cache corruption, interrupted writes, cross-process races, all options, or every required analysis section |
| Installation, extension docs, sample input and changelog | Implemented | README, fixture, changelog and this audit are included |

## Release assessment

**Not fully compliant with the original Definition of Done.** The project files are delivered as a useful initial implementation, but the missing Zsh runtime prevented syntax/integration verification, and the audit identifies substantive gaps (especially concurrency, comprehensive redaction, exit-code consistency, and broader cache/error tests). Do not describe this version as production-validated until those gaps are resolved and the full test matrix passes on a supported Zsh system.
