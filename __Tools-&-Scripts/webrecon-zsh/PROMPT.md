# Prompt that generated this tool

## Initial prompt
```
Improve this promt so its so detaiñed that there is no room for errors, also fix any conflicting rules or requests and make sure it follows all of them avoiding an incomplete result.

Prompt:

Create a zsh scrpt tool based on curl (always including headers and other verbose information because is a scanning tool)  so that:
- given a url will make a verbose requests and search for any possibly interesting keywords and patterns like comments, urls, vulnerable functions or code patterns, etc
- it should accept a string url or a bunch of urls feeded stright from a dirsearch results (so it has to be peocessed)
- it has to have a cache feature creating a directory with the domain name with each of the requested enpoints as a file (raw contents so independed scanning tools can be ran against it)
- on each request the cache has to be consulted first unless specified --refresh/-r option (only overwritting the consulted files on that specific request / request bundle.
- it accepts a --refresh-all option that reruns all endpoints pressent in the "cache"
- the result has to be divides in sections (urls, comments, etc.) And allow to only check for one, multiple or all.
- the script keyword scan has to be easy to expand (in new keywords and new sections) by a person with ok knowledge in bash and zsh.
-help command should be dinnamic includding new sections added to the script
```

## Generated and final prompt 
~~~
### 1. Role and Objective

Act as a senior security tooling engineer with extensive experience in:

- Zsh scripting and Unix command-line tooling.
- HTTP protocol analysis and `curl`.
- Web reconnaissance and attack-surface enumeration.
- Static content analysis, regular expressions, and pattern matching.
- Filesystem-based caching, reliable file handling, and command-line interface design.
- Defensive programming, testing, and maintainable shell architecture.

Design and implement a complete, production-quality **Zsh-based web reconnaissance and response-analysis tool**.

The tool must accept individual URLs or batches of URLs obtained from tools such as Dirsearch, retrieve HTTP responses with `curl`, preserve the raw responses in a persistent cache, and analyze those responses using configurable collections of keywords, patterns, and heuristics.

The final deliverable must be a working implementation, not merely a design, pseudocode, a partial script, or a list of suggested improvements.

Prioritize correctness, predictable behavior, extensibility, data preservation, and transparent reporting.

---

### 2. Core Design Principles

The implementation MUST follow these principles:

1. **Zsh is the required scripting language.** The main executable must be a Zsh script and must not silently depend on Bash-specific syntax.
2. **`curl` is the HTTP client.** Do not replace it with Python, Node.js, a browser automation framework, or another HTTP client.
3. **Separate fetching, caching, and analysis.** These must be distinct logical operations so cached responses can be analyzed repeatedly without making new network requests.
4. **The cache is persistent and reusable.** A response already cached must not be fetched again unless the applicable refresh option explicitly requires it.
5. **Raw response data must remain intact.** Analysis output must never be mixed into the files holding the cached response data.
6. **Scanning sections must be modular and extensible.** Adding a section or detection pattern should not require rewriting the core processing engine.
7. **The help system must be generated dynamically.** Newly registered sections and their descriptions must appear automatically in the help output.
8. **Input handling must be deterministic.** Individual URLs, multiple URL arguments, files containing URLs, and Dirsearch output must be parsed without silently losing valid entries.
9. **Errors must be visible.** Network failures, malformed URLs, cache errors, unsupported inputs, and partial failures must be reported accurately.
10. **The tool must not silently claim that a scan is complete when some endpoints or analysis sections failed.**

Do not implement conflicting behaviors merely to satisfy the literal wording of an individual requirement. Resolve conflicts according to this specification and document the resulting behavior.

---

### 3. Scope and Operational Boundaries

The tool is intended for authorized web reconnaissance, security assessments, penetration testing, and analysis of HTTP responses.

It must perform HTTP retrieval and passive content analysis. It must not automatically exploit detected vulnerabilities, execute discovered code, submit forms, brute-force authentication, or initiate destructive requests.

Default request behavior must use HTTP GET, with no automatic crawling of discovered links and no automatic expansion into unprovided endpoints.

The tool may identify potentially interesting security-relevant artifacts, but it must distinguish a detected pattern from a verified vulnerability.

For example, finding a comment containing `TODO: authentication disabled` is a finding, not proof of an exploitable authentication bypass.

---

### 4. Command-Line Interface

Implement a consistent CLI with explicit argument validation, predictable defaults, useful error messages, and a dynamically generated help page.

The following interface is the required baseline. Additional options may be introduced if they solve a concrete problem, but they must be documented and must not create ambiguous behavior.

#### 4.1 Input options

- `-u URL`, `--url URL`: process one URL.
- `-U URL [URL ...]`, `--urls URL [URL ...]`: process multiple URL arguments.
- `-i FILE`, `--input FILE`: read URLs from a file, including Dirsearch output.
- Support `-` as the input filename for standard input, if practical.
- Support multiple input sources in one invocation if their processing order and error behavior are clearly defined.

Do not confuse a positional URL with an option argument or a filename.

A URL containing query parameters, fragments, percent-encoded characters, or shell-sensitive characters must be handled correctly when passed as a properly quoted argument.

Do not evaluate input with `eval`.

#### 4.2 Analysis selection

- `-s SECTION`, `--section SECTION`: execute one analysis section.
- `-s SECTION_A,SECTION_B`, `--section SECTION_A,SECTION_B`: execute multiple sections.
- `-s all`, `--section all`: execute every registered section.
- `--list-sections`: display registered sections and their descriptions.

If no section is specified, run all registered sections by default.

Reject unknown section names with an actionable error that lists valid choices. Do not silently ignore invalid names.

If multiple sections are specified, execute each requested section once, even if it was supplied more than once.

#### 4.3 Cache controls

- `-c DIR`, `--cache-dir DIR`: override the cache root.
- `-r`, `--refresh`: force a new request for the endpoints explicitly supplied in this invocation, replacing only their corresponding cache entries.
- `--refresh-all`: force new requests for every endpoint already registered in the selected cache.
- `--no-cache`: bypass cache reads and writes for the current invocation, without deleting or modifying existing cache entries.
- `--cache-only`: perform analysis using cached responses only; do not make network requests.

The refresh options must be mutually exclusive with each other and with `--no-cache` and `--cache-only`, unless an alternative precedence is explicitly justified and tested.

**Important distinction:** `--refresh` means refreshing the current input set. `--refresh-all` means refreshing the entire endpoint inventory stored in the selected cache, not just the endpoints present in the current input.

If `--refresh-all` is used without new URLs, the tool must enumerate cached endpoint records and re-fetch their original URLs.

If no cached endpoints exist, report that fact and exit successfully if there was no other error.

#### 4.4 HTTP and output controls

Provide options for:

- `--timeout SECONDS`: maximum total time for an individual request.
- `--connect-timeout SECONDS`: connection-establishment timeout.
- `--retries N`: explicitly configured retry count, with a documented default.
- `--jobs N`: maximum number of concurrent requests, with a conservative default.
- `-o DIR`, `--output-dir DIR`: output location for scan reports.
- `-v`, `--verbose`: additional diagnostic logging.
- `-q`, `--quiet`: suppress nonessential progress messages while preserving findings, errors, and the final exit status.
- `-h`, `--help`: display the complete dynamically generated help.
- `--version`: display the tool version.

Do not invent flags that are inconsistent with the implemented behavior. Every advertised option must work.

The default output should be readable in a terminal. Optionally provide machine-readable JSON or JSON Lines reports, but only if they are implemented and validated properly.

---

### 5. URL Input and Dirsearch Parsing

The input layer must normalize supported input formats into a single internal endpoint representation.

#### 5.1 Accepted inputs

Support:

1. A single absolute HTTP or HTTPS URL.
2. Multiple absolute URLs supplied as arguments.
3. A text file containing one URL per line.
4. Standard Dirsearch output containing discovered paths and HTTP status codes.
5. A file containing a mixture of blank lines, comments, plain URLs, and recognized Dirsearch result lines.

Example plain URL input:

```text
https://example.test/
https://example.test/robots.txt
https://example.test/api/v1/
```

Example Dirsearch-style input:

```text
[06:10:00] 200 -  1KB - https://example.test/robots.txt
[06:10:01] 403 -  0B - https://example.test/admin/
[06:10:02] 301 -  0B - https://example.test/old-path
```

Treat these as illustrative formats, not an exhaustive list of Dirsearch versions.

#### 5.2 Parsing requirements

- Strip leading and trailing whitespace.
- Ignore blank lines.
- Ignore comment lines in plain URL lists.
- Recognize supported Dirsearch output formats using explicit parsing rules.
- Extract the complete absolute URL from a recognized result line.
- Preserve query strings and percent-encoded path characters.
- Validate the resulting URL before scheduling a request.
- Support both HTTP and HTTPS.
- Reject unsupported schemes such as `file:`, `ftp:`, and arbitrary non-HTTP schemes.
- Report malformed entries with their source file and line number whenever available.
- Deduplicate equivalent input entries without making duplicate requests.
- Preserve the original URL for reporting and the actual request.
- Do not accidentally treat timestamps, response sizes, status codes, or other Dirsearch metadata as URLs.

If a Dirsearch format is not recognized, report the unparsed line when appropriate. Never silently discard a potentially valid endpoint because of an overly restrictive parser.

#### 5.3 Normalization and identity

Define a consistent endpoint identity for caching.

At minimum:

- Scheme and hostname must be included.
- The effective port must be accounted for.
- The path must be preserved.
- Query strings must be preserved because different query strings can produce different responses.
- Fragments must not be sent to the server; handle them consistently in URL identity and document the policy.
- Hostnames may be normalized for case and internationalized-domain handling, provided the original input is preserved for display.
- Do not decode or reorder path or query components merely to make URLs appear equivalent.
- Do not merge URLs that may represent different HTTP resources.

Deduplicate only when the implementation can establish that two inputs represent the same request under the chosen identity rules.

---

### 6. HTTP Retrieval with curl

All network retrieval must use `curl`.

#### 6.1 Required response information

For each request, capture and retain:

- The raw response body.
- Response headers, including relevant redirect response headers when available.
- HTTP status code.
- Effective URL.
- Content type.
- Download size.
- Request duration.
- Relevant connection and TLS diagnostics when available.
- A timestamp for the request.
- Curl exit status and a useful error description on failure.

Make request metadata available to the reporting and cache layers without injecting it into the raw body.

#### 6.2 Verbosity and diagnostic information

The tool is a reconnaissance utility, so HTTP metadata and diagnostics are first-class outputs.

However, **verbose terminal logging and raw response preservation are different requirements**.

Implement the following behavior:

- Capture response headers separately from the body.
- Record HTTP status, timing, effective URL, and other available metadata.
- Provide verbose diagnostics when `--verbose` is enabled.
- Make headers available for analysis regardless of whether verbose logging is enabled.
- Avoid sending curl's progress meter or diagnostic messages to standard output when they would corrupt reports or pipeline output.
- Do not use `curl -v` output as the only source of response headers.
- If `curl -v` is used for connection diagnostics, capture it separately from the body and response headers.
- Ensure a server error page, redirect, or HTML document is never accidentally combined with curl diagnostics in the body cache.

Use appropriate curl options such as header output, write-out metadata, connection timeouts, and total timeouts.

Do not assume that curl's exit code alone identifies the HTTP status. HTTP error responses and transport failures are distinct conditions.

#### 6.3 Request behavior

- Use GET by default.
- Do not follow redirects by default. Record the redirect response and its `Location` header.
- If redirect following is later introduced as an optional feature, preserve the intermediate response headers and document how the final body is associated with its originating URL.
- Do not automatically fetch a redirect target unless the user explicitly enables that behavior.
- Use a clearly documented User-Agent.
- Make TLS verification enabled by default.
- Never silently disable certificate verification.
- Do not automatically retry arbitrary HTTP errors.
- Apply retries to explicitly selected retryable failures and document the retry policy.
- Prevent retries from creating duplicate or corrupt cache files.
- Apply concurrency limits when multiple endpoints are processed.
- Ensure temporary files are unique per request and cleaned up safely.

The script must distinguish an HTTP response with status `403`, `404`, or `500` from a DNS failure, timeout, TLS failure, or other transport error.

A received HTTP response can still be cached even if its HTTP status is an error, provided the response was successfully received.

---

### 7. Persistent Cache Architecture

The cache is a core component, not an optional convenience.

It must support both independent analysis tools that consume raw response data and the tool's own scanning engine.

#### 7.1 Cache directory layout

Use a predictable directory structure based on the origin, with separate records for each endpoint.

Illustrative layout:

```text
cache/
└── example.test__443/
    ├── manifest.json
    ├── endpoints/
    │   ├── 8f...a1/
    │   │   ├── body.bin
    │   │   ├── headers.txt
    │   │   ├── metadata.json
    │   │   └── diagnostics.log
    │   └── 9b...c4/
    │       ├── body.bin
    │       ├── headers.txt
    │       └── metadata.json
    └── index.json
```

This is an illustrative structure. You may choose a simpler layout if it preserves all required behavior and provides equivalent reliability.

#### 7.2 Domain and origin separation

- Separate caches by origin, including scheme and effective port.
- Do not use an unsanitized hostname as a filesystem path.
- Support IPv4, IPv6, non-default ports, and hostnames safely.
- Prevent filename collisions.
- Use a deterministic endpoint identifier, such as a cryptographic hash of the canonical request identity.
- Preserve the original request URL in the endpoint metadata.
- Do not include secrets such as URL credentials in directory names, reports, or logs.

A URL's query string may contain sensitive data. Therefore, do not expose full query strings unnecessarily in filenames or routine logs.

#### 7.3 Cache contents

For every successfully retrieved response, preserve:

1. `body.bin`: the exact response-body bytes delivered by curl after its configured HTTP transfer decoding.
2. `headers.txt`: the captured response headers, including all received response header blocks if the request encounters multiple responses.
3. `metadata.json`: request identity, original URL, timestamps, status, effective URL, content type, transfer size, timing, curl exit status, and cache schema version.
4. `diagnostics.log`: optional captured connection diagnostics, when enabled.

Do not append findings, scan summaries, terminal color codes, or explanatory text to raw response files.

If an HTTP response is textual, the body should still be preserved without formatting changes. Binary bodies must not be decoded, normalized, or corrupted.

Use an explicitly documented encoding and transfer-decoding policy. Do not claim that the cached body is a packet-level capture of the wire response.

#### 7.4 Cache lookup behavior

For each endpoint:

1. Resolve the endpoint's cache identity.
2. Look up its cache record.
3. Verify that the record is complete and usable.
4. If a valid cached response exists and refresh is not requested, use it without making a network request.
5. If the cache record is missing or incomplete, fetch the endpoint unless `--cache-only` is active.
6. If fetching fails, preserve any previously valid cache entry rather than replacing it with an empty or incomplete response.
7. If the fetch succeeds, commit the new response and metadata safely.
8. Run the requested analysis sections against the selected response.

A cache hit must not trigger a network request merely because the user selected a different analysis section.

#### 7.5 Refresh semantics

`--refresh`:

- Applies only to endpoints supplied in the current invocation.
- Fetches those endpoints again, regardless of whether valid cache entries exist.
- Replaces only the corresponding endpoint records after a successful retrieval.
- Leaves unrelated endpoints untouched.
- If a refresh fails, preserves the previous valid record and reports the refresh failure.
- Does not delete other endpoints from the cache.

`--refresh-all`:

- Enumerates all endpoint records registered in the selected cache.
- Re-fetches their original URLs.
- Applies the same atomic-update and failure-preservation rules.
- Leaves unrelated cache roots untouched.
- Must not delete records merely because an endpoint could not be reached.

If new URLs are also supplied with `--refresh-all`, define and document whether the current input set is added to the refresh inventory. The preferred behavior is to refresh the existing inventory and then process any newly supplied endpoints without refreshing any endpoint twice.

`--no-cache`:

- Neither reads nor writes persistent cache records.
- Does not delete or modify existing cache data.
- Uses temporary storage only as needed for the current invocation.

`--cache-only`:

- Never makes network requests.
- Scans existing cache records for the requested endpoints.
- Reports endpoints missing from the cache.
- With no explicit URL input, may scan the entire selected cache inventory.
- Returns a nonzero status when requested endpoint data is missing or unusable.

#### 7.6 Cache integrity and concurrency

- Write new response data into temporary files.
- Validate that the body, headers, and metadata have been successfully written.
- Commit the new endpoint record atomically where the filesystem permits.
- Never expose partially written cache records as valid entries.
- Use locking or another safe coordination mechanism when multiple script instances may update the same endpoint.
- Avoid lost updates to the endpoint inventory.
- Store a cache schema version and handle incompatible or malformed metadata gracefully.
- Do not execute cached content as code.
- Validate all filesystem paths derived from URLs or metadata.
- Handle interrupted requests and interrupted cache writes without corrupting existing entries.

A cache failure must be reported explicitly; it must not silently cause the tool to use stale or unrelated response data.

---

### 8. Dynamic Analysis Section Framework

The analysis engine must be modular and data-driven.

**Do not implement sections as a large, hard-coded chain of `if`/`elif` statements that must be edited every time a new category is introduced.**

A developer with moderate Bash/Zsh knowledge should be able to add a section by following a documented template and editing a clearly identified registry or configuration file.

#### 8.1 Required initial sections

Implement at least these sections:

| Section | Purpose |
|---|---|
| `urls` | Extract absolute URLs, relative paths, API endpoints, source-map references, and other link-like strings from cached response bodies. |
| `comments` | Detect HTML, JavaScript, CSS, XML, and other supported comment formats. |
| `scripts` | Identify script references, inline JavaScript indicators, source-map directives, and potentially interesting client-side code patterns. |
| `api` | Identify API route references, endpoint patterns, GraphQL indicators, OpenAPI/Swagger references, and related API artifacts. |
| `secrets` | Detect possible hardcoded credentials, tokens, API keys, private-key markers, and other sensitive-looking strings using conservative patterns. |
| `debug` | Identify debug statements, verbose error output, stack traces, development-mode indicators, and debugging artifacts. |
| `errors` | Detect application errors, exception traces, framework errors, and potentially revealing server-side error messages. |
| `files` | Identify references to configuration files, backup files, source maps, archives, logs, and potentially sensitive filenames. |
| `security` | Identify potentially relevant security configurations, missing or weak security indicators visible in the response, and references to security-related endpoints. |
| `all` | Special selector that runs every registered analysis section. It is not an independent detector. |

You may include additional sections, such as `forms`, `headers`, `comments-html`, or `frameworks`, when implemented meaningfully.

Do not create empty sections solely to satisfy the section count.

#### 8.2 Section registration

Each section must declare:

- A unique section identifier.
- A human-readable name.
- A concise description.
- Supported input sources, such as body, response headers, or metadata.
- One or more detection patterns or a handler function.
- A severity or informational classification where appropriate.
- A result formatter or a shared standard result format.
- Optional references to documentation.

Use a registry structure or configuration format that the core engine can enumerate dynamically.

The preferred design is a central registry with reusable pattern definitions and optional dedicated handler functions for more complex detectors.

Simple sections should be configurable without editing the main request, cache, or dispatch logic.

For example, adding a new keyword to `debug` should require editing only the debug pattern configuration. Adding a new section should require adding a registry entry and the associated detector definition or handler.

#### 8.3 Pattern definitions

Pattern definitions must support:

- Literal string matching.
- Case-insensitive matching where appropriate.
- Extended regular expressions.
- Multiple patterns per section.
- A description explaining why each pattern matters.
- A configurable severity or confidence label.
- Optional allowlists or exclusion patterns for reducing false positives.

Use a pattern engine that is reliably available in the declared runtime dependencies, such as `grep` with a supported regular-expression mode, or a small dedicated matching helper if required.

Do not assume that Bash regex features or GNU-only options are available on every Zsh system.

If GNU-specific utilities are required, declare and validate them as explicit dependencies.

Do not attempt to execute arbitrary shell code embedded in a configuration file.

#### 8.4 Detection accuracy

- Treat matches as indicators requiring review, not confirmed vulnerabilities.
- Avoid excessively broad patterns that generate huge amounts of irrelevant output.
- Distinguish confidence from severity.
- Include the matching pattern or a human-readable explanation in each finding.
- Handle binary or non-text responses without crashing.
- Detect and report when a section skips content because it is binary, oversized, or otherwise unsupported.
- Avoid printing entire response bodies when a short contextual excerpt is sufficient.
- Provide an option to include additional context around a match, with a documented default.
- Deduplicate repeated findings appropriately without erasing meaningful distinctions between separate locations or endpoints.

For secret-like matches, redact the matched value by default. Provide an explicit opt-in for displaying sensitive values, and clearly warn that reports may contain secrets.

For large responses, define configurable size limits and ensure that the tool reports truncation or skipped analysis instead of implying complete coverage.

#### 8.5 Section isolation

The core dispatcher must:

1. Resolve the selected section identifiers.
2. Load the cached response and associated metadata.
3. Execute each selected section against the appropriate response sources.
4. Collect structured findings.
5. Report section-level errors without preventing unrelated sections from running, when safe.
6. Summarize results and failures at the end.

A failure in one analysis section must not automatically prevent the remaining sections from processing the same cached response.

The tool must distinguish between a section that found no matches, a section that failed, and a section that could not inspect the content.

---

### 9. Dynamic Help and Discoverability

The help system must be generated from the actual CLI and section registries.

It must not depend on manually maintained copies of section names that can become outdated.

The `--help` output must include:

1. Tool name, purpose, and version.
2. Usage syntax.
3. Supported input methods.
4. All implemented options, with accurate descriptions.
5. Default behavior.
6. Cache behavior and refresh semantics.
7. Available analysis sections and their descriptions.
8. Examples of common invocations.
9. Runtime dependencies.
10. Exit-code meanings.
11. Important limitations and security considerations.

The `--list-sections` output must be generated from the same registry used by the dispatcher.

When a developer adds a new registered section, both commands must display it automatically without additional edits.

Ensure that the help text reflects the actual defaults and supported combinations of options. Do not document functionality that has not been implemented.

---

### 10. Output and Reporting

Provide clear output divided into sections matching the selected analysis categories.

Example:

```text
Target: https://example.test/
Source: cache
HTTP Status: 200
Content-Type: text/html
Cache: HIT

[URLs]
  - https://example.test/api/v1/
  - /static/app.js

[COMMENTS]
  - Line 42: TODO: review authentication behavior

[SCRIPTS]
  - /static/app.js
  - Source-map reference detected

[SECRETS]
  - Line 91: Possible API token (value redacted)

[SUMMARY]
  Endpoints processed: 1
  Cache hits: 1
  Network requests: 0
  Sections executed: 4
  Findings: 4
  Errors: 0
```

This is illustrative output, not a requirement to reproduce these exact findings.

The reporting layer must:

- Identify the target endpoint.
- State whether data came from cache or a new request.
- Include available HTTP metadata.
- Group findings by section.
- Include file or endpoint identity and location information when available.
- Include a short contextual excerpt where appropriate.
- Distinguish informational indicators from potentially security-relevant findings.
- Report skipped sections, errors, and incomplete analysis.
- Summarize total endpoints, cache hits, network requests, findings, and failures.
- Work with one endpoint or a large batch.
- Avoid mixing progress messages with machine-readable output.
- Escape terminal control characters in untrusted response content.
- Avoid accidentally exposing credentials, cookies, authorization headers, or sensitive URL parameters.

Support an option to save reports separately from the raw response cache. Report generation must never overwrite raw response files.

---

### 11. Error Handling and Exit Codes

Implement explicit error handling and document the exit status of every major failure category.

At minimum, distinguish:

- Invalid CLI arguments.
- Invalid or unsupported URLs.
- Input-file read errors.
- HTTP transport failures.
- HTTP responses with error status codes.
- Cache read or write failures.
- Missing cache entries in cache-only mode.
- Analysis-section failures.
- Partial batch failures.
- Successful completion with no findings.
- Successful completion with findings.

Do not treat an HTTP `404` as equivalent to a DNS failure.

Do not treat a successful scan with zero findings as an error.

For batch operations, continue processing independent endpoints after a recoverable failure and return an appropriate final status indicating partial failure.

Use a documented exit-code scheme. For example:

- `0`: completed successfully, including zero findings.
- `1`: one or more endpoints or analysis operations failed.
- `2`: invalid arguments or usage error.
- `3`: required input or cache data unavailable.
- `4`: unrecoverable internal or cache-integrity error.

If a different scheme is more appropriate, document it and test every defined code.

Do not let `set -e`, pipeline exit behavior, or command substitution cause silent premature termination or hide the actual failing command.

---

### 12. Zsh Implementation Quality

The implementation must be idiomatic, maintainable Zsh.

Requirements:

- Use `#!/usr/bin/env zsh`.
- Use appropriate quoting for all variable expansions.
- Use arrays for argument collections and endpoint lists.
- Avoid unsafe word splitting and unintended glob expansion.
- Use safe line-reading techniques.
- Preserve whitespace and special characters in URLs and paths.
- Do not use `eval`.
- Do not rely on unquoted command substitutions.
- Handle filenames containing spaces.
- Use predictable temporary-file cleanup.
- Use traps for cleanup when appropriate.
- Avoid global mutable state where it is not needed.
- Separate CLI parsing, input normalization, HTTP fetching, cache management, analysis, reporting, and help generation into understandable functions or modules.
- Include useful comments that explain non-obvious decisions.
- Avoid unnecessary abstractions that make the script harder for a shell user to maintain.
- Validate required external dependencies at startup.
- Provide a clear installation and execution method.

If using multiple source files, provide the complete directory structure and all required files. The project must not depend on undocumented files, hidden configuration, or an assumed preconfigured environment.

---

### 13. Security and Reliability Requirements

Treat URLs, response headers, response bodies, Dirsearch output, cache metadata, and user-provided configuration as untrusted input.

Implement the following protections:

- Validate schemes and reject unsupported URL protocols.
- Do not execute response content or evaluate downloaded data.
- Do not source arbitrary cache metadata as shell code.
- Prevent path traversal through URLs, metadata, or configuration.
- Sanitize terminal output.
- Redact sensitive information by default.
- Avoid logging authorization headers, cookies, or URL credentials.
- Protect temporary files with restrictive permissions.
- Avoid following redirects automatically.
- Enforce request timeouts and concurrency limits.
- Validate cache metadata before trusting it.
- Handle malformed responses and unexpected encodings safely.
- Avoid destructive cache cleanup behavior.
- Preserve previous valid cache data if a refresh fails.

To reduce the risk of accidental server-side request forgery, restrict requests to explicitly supplied HTTP/HTTPS targets by default. Do not introduce automatic crawling, implicit redirect traversal, or access to unrelated destinations.

Document the operational implications of scanning internal networks and systems, and recommend using the tool only against systems the operator is authorized to assess.

---

### 14. Required Test Suite

Deliver automated tests for the major features. Use a local mock HTTP server or another deterministic local test fixture so that the tests do not depend on public websites.

Do not require a live Internet connection for the core test suite.

#### 14.1 CLI tests

Verify:

- `--help` works.
- `--version` works.
- `--list-sections` works.
- Every documented option is parsed correctly.
- Missing option arguments produce useful errors.
- Unknown options and unknown sections are rejected.
- Conflicting options are rejected.
- The default section selection is `all`.
- Newly registered sections automatically appear in help and section listings.

#### 14.2 Input tests

Verify:

- A single URL is accepted.
- Multiple URLs are accepted.
- Plain URL files are parsed.
- Standard input is handled if implemented.
- Supported Dirsearch output is parsed correctly.
- Blank lines and comments are ignored.
- Duplicate endpoints do not generate duplicate requests.
- Invalid URLs are reported.
- Query strings and percent-encoded paths are preserved.
- Input files with spaces in their filenames work.
- One malformed line does not silently invalidate all otherwise valid entries.

#### 14.3 HTTP tests

Verify:

- Response bodies are captured correctly.
- Response headers are captured separately.
- Redirects are recorded without being followed by default.
- HTTP `403`, `404`, and `500` responses are distinguished from transport failures.
- Timeout and connection errors are reported correctly.
- TLS verification remains enabled by default.
- Retries follow the documented policy.
- Verbose output does not contaminate cached bodies.
- Concurrent requests respect the configured limit.

#### 14.4 Cache tests

Verify:

1. The first request fetches and caches the response.
2. A second identical invocation uses the cache without a network request.
3. Different query strings produce separate entries.
4. Different schemes and ports produce separate origins.
5. `--refresh` refreshes only supplied endpoints.
6. `--refresh-all` refreshes the entire cached endpoint inventory.
7. Refreshing one endpoint leaves unrelated cache entries unchanged.
8. A failed refresh preserves a previously valid response.
9. `--no-cache` does not read or modify persistent cache entries.
10. `--cache-only` does not make network requests.
11. Missing cache entries are reported.
12. Corrupted metadata is detected and handled safely.
13. Interrupted writes do not expose incomplete cache records as valid.
14. Concurrent invocations do not corrupt the cache.

#### 14.5 Analysis tests

Verify:

- Each required section detects representative test fixtures.
- Section selection works for one, multiple, and all sections.
- Adding a test section requires no modification to the central dispatcher.
- Findings contain correct section names and locations.
- Duplicate findings are handled predictably.
- False-positive reduction mechanisms work.
- Secret values are redacted by default.
- Binary content is handled safely.
- Oversized content is reported as partially analyzed or skipped.
- One failing section does not prevent unrelated sections from running.
- Zero findings is reported as a successful scan.

#### 14.6 Regression and integration tests

Include at least one end-to-end test covering:

1. Loading a Dirsearch output file.
2. Parsing and deduplicating endpoints.
3. Fetching the endpoints.
4. Creating the origin-specific cache.
5. Running selected analysis sections.
6. Verifying the raw cached bodies and headers.
7. Re-running without network requests.
8. Refreshing one selected endpoint.
9. Refreshing the full cache inventory.
10. Generating the expected summary and exit status.

All tests must be runnable using documented commands.

---

### 15. Deliverables

Provide the complete project, including:

1. The main executable Zsh script.
2. Any required supporting source files.
3. The analysis-section registry and default pattern definitions.
4. The complete cache implementation.
5. The test suite and its fixtures.
6. A README with installation, dependencies, usage, examples, limitations, and troubleshooting.
7. Documentation explaining how to add a keyword, pattern, or entirely new section.
8. A sample Dirsearch input file.
9. A sample scan report.
10. A sample cache layout with representative metadata.
11. A changelog or version declaration.
12. Exact commands to install, run, and test the tool.

If the environment supports creating files, create the actual project files and make them available to the user. Do not substitute a collection of snippets for the complete project.

If file creation is unavailable, output every required file in full, clearly labeled with its relative path, so the project can be reconstructed without guessing missing components.

Do not omit implementation details on the assumption that the user will fill them in.

---

### 16. Implementation Workflow

Follow this workflow to avoid an incomplete result:

**Phase 1 — Architecture**

- Resolve CLI semantics and option conflicts.
- Define the endpoint identity scheme.
- Define the cache layout and metadata schema.
- Define the section registry and finding format.
- Establish the dependency list.
- Explain any remaining trade-offs briefly.

**Phase 2 — Core implementation**

- Implement argument parsing and help generation.
- Implement input parsing and URL validation.
- Implement curl retrieval and metadata capture.
- Implement cache lookup, atomic updates, and refresh behavior.
- Implement the section dispatcher and default detectors.
- Implement reporting and exit-code handling.

**Phase 3 — Testing**

- Create deterministic fixtures.
- Implement unit and integration tests.
- Run the tests and fix discovered defects.
- Verify the script using the declared Zsh version and dependencies.

**Phase 4 — Delivery**

- Provide the complete project.
- Provide installation and usage instructions.
- Provide representative commands and output.
- Summarize the implemented behavior and any genuine limitations.

Do not stop after the architecture or after creating the first working version of the script.

---

### 17. Definition of Done

The project is complete only when all of the following are true:

- The script executes under Zsh without syntax errors.
- All advertised CLI options work as documented.
- Individual URLs and supported Dirsearch batches are processed correctly.
- The cache is persistent, origin-specific, endpoint-specific, and reusable.
- Cached responses are not fetched again unless the chosen mode requires it.
- `--refresh` and `--refresh-all` have distinct, tested semantics.
- Failed refreshes do not destroy valid previous cache data.
- Response bodies, headers, and metadata remain separate.
- Analysis sections are selectable individually, in groups, or collectively.
- The section registry drives both dispatch and dynamic help.
- New sections can be added without rewriting the central processing engine.
- Detection results are contextualized and not misrepresented as confirmed vulnerabilities.
- Network, cache, and analysis errors are reported accurately.
- Reports cannot corrupt the raw response cache.
- Tests cover the required functional and failure scenarios.
- Installation, usage, and extension instructions are complete.
- No required deliverable is missing.
- Any test that could not be executed is explicitly identified, rather than being presented as passed.

**Final instruction:** Before delivering the project, audit the implementation against every requirement in this specification. Report each requirement as implemented and tested, implemented but not tested, partially implemented, or not implemented. Do not claim complete compliance unless the evidence supports that claim.
~~~
