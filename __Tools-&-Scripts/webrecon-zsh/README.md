# webrecon-zsh

A Zsh-first, curl-based passive HTTP response collector and content-analysis utility for authorized assessments. It performs GET requests only, does not crawl, does not follow redirects, and treats findings as indicators rather than verified vulnerabilities.

## Status and requirements

**Version:** 1.0.0 (initial implementation; see `docs/REQUIREMENTS-AUDIT.md` for verified gaps). Runtime dependencies: Zsh 5.3+, curl, jq, GNU `sha256sum`, and common Unix tools (`grep`, `sed`, `awk`, `find`, `mktemp`, `date`, `wc`, `tail`, `cut`). Python 3 is required only for the local test fixture. No public Internet connection is needed for tests.

Install by copying this directory to a stable location and adding `webrecon.zsh` to your `PATH` (or create a symlink named `webrecon`). Keep `config/` beside the script. The executable uses `#!/usr/bin/env zsh`.

```sh
chmod +x webrecon.zsh
./webrecon.zsh --help
./webrecon.zsh -u 'https://example.test/'
./webrecon.zsh -i tests/fixtures/dirsearch.txt -s urls,comments,secrets
```

## CLI

See `./webrecon.zsh --help` for the generated options and registry descriptions. Inputs can be supplied using `-u`, `-U`, `-i`, or positional URL arguments. Input files accept one absolute HTTP(S) URL per line, comments and blank lines, or the supported Dirsearch form shown in `tests/fixtures/dirsearch.txt`. Fragments are stripped before the request; query strings and percent-encoded paths are retained. Unsupported/malformed lines are reported rather than silently accepted.

Cache modes are mutually exclusive: `--refresh`, `--refresh-all`, `--no-cache`, and `--cache-only`. Normal mode reuses a valid cache record. `--refresh` refreshes supplied endpoints. `--refresh-all` loads the stored endpoint inventory and refreshes it, plus any newly supplied endpoints. `--no-cache` uses temporary records only. `--cache-only` does not make network requests and reports missing records. HTTP 4xx/5xx responses are valid HTTP responses and are cached; curl transport failures are distinct.

`--timeout` and `--connect-timeout` are seconds. `--retries` applies only to selected transient curl exit codes (DNS, connect, timeout, empty reply, send/receive failures), not HTTP status codes. The `--jobs` option is accepted for CLI compatibility, but this initial implementation processes endpoints sequentially; it does not currently provide parallel requests. This limitation is called out explicitly in the audit.

## Cache and data handling

Default cache: `${XDG_CACHE_HOME:-$HOME/.cache}/webrecon-zsh`. Origin and endpoint directory names are SHA-256 identifiers, not raw hostnames or URLs. Each endpoint record contains `body.bin`, `headers.txt`, and `metadata.json`; `diagnostics.log` is written when verbose mode is enabled. Body bytes are captured as curl delivers them after HTTP transfer decoding; this is not a packet capture. Curl TLS verification remains enabled. Redirects are recorded but not followed.

Reports are written separately to `./webrecon-reports` (override with `-o`). Sensitive-looking values are redacted by default; `--show-secrets` opts into displaying more of the matched line and should be used only when reports can be protected appropriately. Avoid placing credentials in URLs; URL credentials are rejected, and query strings should be treated as sensitive.

## Extending analysis

`config/sections.tsv` is the registry. Fields are tab-separated: identifier, display name, description, handler function, and supported source description. Add a function named by the handler in `webrecon.zsh`, or reuse `detect_patterns`, then add a registry row. The same registry drives help and `--list-sections`. Add pattern rows to `config/patterns.tsv`: section, unique pattern ID, `literal` or `regex`, expression, explanation, severity, confidence, and flags. Header-source patterns use `headers` in the flags column. Do not put executable shell fragments in configuration. The current pattern loader treats the registry/config files as trusted project configuration; protect them from untrusted modification.

## Tests

```sh
python3 -m unittest discover -s tests -v
```

The suite starts a loopback-only mock HTTP server and checks CLI smoke behavior, response/cache separation, cache reuse, refresh, redirect behavior, HTTP error responses, redaction, and invalid-option handling. Tests are skipped if Zsh is unavailable. See the audit for scenarios not yet covered or not executable in this environment.

## Exit statuses

- `0`: successful completion, including zero findings.
- `1`: partial failure (request, input entry, or section issue).
- `2`: invalid CLI usage.
- `3`: reserved for missing required input/cache data (currently some cache-only missing-data cases are surfaced as partial failure; see audit).
- `4`: missing dependency, internal failure, or cache integrity/write failure.

Only assess systems within your authorization and agreed scope. Even passive GET requests can create logs, trigger application behavior, or expose internal services.
