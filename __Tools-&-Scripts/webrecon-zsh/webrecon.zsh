#!/usr/bin/env zsh
# webrecon-zsh: passive HTTP response collection and content analysis.
emulate -LR zsh
setopt NO_UNSET PIPE_FAIL EXTENDED_GLOB
umask 077

readonly VERSION='1.1.1'
readonly TOOL='webrecon'
readonly USER_AGENT='webrecon-zsh/1.1.1 (authorized passive assessment)'

SCRIPT_DIR=${0:A:h}
REGISTRY="$SCRIPT_DIR/config/sections.tsv"
PATTERNS="$SCRIPT_DIR/config/patterns.tsv"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/webrecon-zsh"
OUTPUT_DIR='./webrecon-reports'

TIMEOUT=20
CONNECT_TIMEOUT=5
RETRIES=1
JOBS=2
CONTEXT=80
MAX_BODY=5242880
VERBOSE=0
QUIET=0
SHOW_SECRETS=0
CACHE_MODE='normal'
REFRESH_ALL=0

typeset -a INPUT_URLS INPUT_FILES SECTIONS HTTP_HEADERS
INPUT_URLS=()
INPUT_FILES=()
SECTIONS=()
HTTP_HEADERS=()

typeset -A SEEN_URLS
SEEN_URLS=()

ERRORS=0
INPUT_ERRORS=0
CACHE_HITS=0
NETWORK_REQUESTS=0
ENDPOINTS=0
FINDINGS=0
SECTION_ERRORS=0

log() {
  (( QUIET )) || print -r -- "$*" >&2
}

debug() {
  (( VERBOSE )) && print -r -- "[debug] $*" >&2
  return 0
}

err() {
  print -r -- "[error] $*" >&2
  (( ERRORS++ ))
  return 0
}

usage_error() {
  print -r -- "${TOOL}: $*" >&2
  print -r -- "Try '$TOOL --help'." >&2
  exit 2
}

need_value() {
  (( $# >= 2 )) || usage_error "option $1 requires an argument"
}

sections_list() {
  [[ -r "$REGISTRY" ]] || {
    print -u2 -- "Cannot read section registry: $REGISTRY"
    return 4
  }

  while IFS=$'\t' read -r id name desc handler sources; do
    [[ -z "$id" || "$id" == \#* ]] && continue
    printf '  %-12s %-24s %s\n' "$id" "$name" "$desc"
  done < "$REGISTRY"
}

help() {
  cat <<HELP
$TOOL $VERSION — passive HTTP reconnaissance and response analysis

Usage: $TOOL [INPUTS] [OPTIONS]
Inputs: -u URL | -U URL [URL ...] | -i FILE (repeatable; '-' means stdin)

Options:
  -u, --url URL               Process one absolute HTTP(S) URL
  -U, --urls URL [URL ...]    Process URL arguments until the next option
  -i, --input FILE            Read URLs or recognized Dirsearch output
  -s, --section LIST          Comma-separated sections; default: all
      --list-sections         List registered sections
  -c, --cache-dir DIR         Cache root
  -r, --refresh               Refresh supplied endpoints
      --refresh-all           Refresh all cached endpoints and process new inputs
      --no-cache              Do not read or write persistent cache
      --cache-only            Analyze cache only; never make network requests
      --timeout SECONDS       Request timeout (default: $TIMEOUT)
      --connect-timeout SEC   Connection timeout (default: $CONNECT_TIMEOUT)
      --retries N             Retry count for selected curl failures
      --jobs N                Maximum concurrent requests (currently sequential)
  -H, --header HEADER         Add an HTTP request header
      --headers-file FILE     Read headers from a file
  -o, --output-dir DIR        Report directory
      --context BYTES         Context excerpt limit
      --max-body BYTES        Maximum body size analyzed
      --show-secrets          Display secret-like matched values
  -v, --verbose               Show diagnostics and processing details
  -q, --quiet                 Suppress progress messages
  -h, --help                  Show help
      --version               Show version

Cache behavior:
  Successful HTTP responses, including 4xx/5xx, are cached.
  Transport failures never replace a valid existing cache record.
  Redirects are not followed.
  URL fragments are removed before requests and cache identity calculation.
  Cache identity includes configured request headers; header values are hashed.

  --refresh, --refresh-all, --no-cache, and --cache-only are mutually exclusive.

Registered sections:
HELP

  sections_list

  cat <<'HELP'

Examples:
  webrecon -u 'https://example.test/'
  webrecon -i dirsearch.txt -s urls,comments,secrets
  webrecon -u 'https://example.test/private' -H 'Authorization: Bearer TOKEN'
  webrecon -u 'https://example.test/' --headers-file ./headers.txt
  webrecon --refresh-all --cache-dir ./cache
  webrecon -i urls.txt --cache-only -o ./reports

Dependencies: Zsh 5.3+, curl, jq, sha256sum, grep, sed, awk, find, mktemp,
cmp, tr, tail, cut, wc, date, head, cp, mv, rm, mkdir, rmdir, sleep.

Exit codes:
  0 success
  1 partial/network/analysis failure
  2 CLI/usage error
  3 required input or cache data unavailable
  4 internal/cache integrity failure

Limitations: passive GET only; no crawling, exploitation, form submission, or
redirect traversal. Bodies are saved after curl transfer decoding.
Secret-like values are redacted by default.
HELP
}

strip_fragment() {
  print -rn -- "${1%%\#*}"
}

validate_url() {
  local u="$1"
  local rest authority scheme

  [[ "$u" == http://* || "$u" == https://* ]] || return 1
  [[ "$u" != *[$'\r\n\t ']* ]] || return 1

  scheme="${u%%://*}"
  rest="${u#*://}"
  authority="${rest%%[/?#]*}"

  [[ -n "$authority" && "$authority" != *@* ]] || return 1
  [[ "$authority" != *'['*']'*'['* ]] || return 1

  [[ "$scheme" == http || "$scheme" == https ]] || return 1

  # Reject an empty explicit port.
  [[ "$authority" != *: ]] || return 1

  return 0
}

add_url() {
  local raw="$1" source="$2" line="$3" u

  raw="${raw##[[:space:]]#}"
  raw="${raw%%[[:space:]]#}"

  [[ -z "$raw" || "$raw" == \#* ]] && return 0

  local dirsearch_re='^\[[^]]+\][[:space:]]+[0-9]{3}[[:space:]]+-[[:space:]]+.*-[[:space:]]+(https?://[^[:space:]]+)[[:space:]]*$'

  if [[ "$raw" =~ $dirsearch_re ]]; then
    u="${match[1]}"
  elif [[ "$raw" == http://* || "$raw" == https://* ]]; then
    u="$raw"
  else
    err "$source${line:+:$line}: unrecognized input line: ${(V)raw}"
    (( INPUT_ERRORS++ ))
    return 0
  fi

  u="$(strip_fragment "$u")"

  if ! validate_url "$u"; then
    err "$source${line:+:$line}: invalid or unsupported URL: ${(V)u}"
    (( INPUT_ERRORS++ ))
    return 0
  fi

  if [[ -n "${SEEN_URLS[$u]-}" ]]; then
    return 0
  fi

  SEEN_URLS[$u]=1
  INPUT_URLS+=("$u")
}

read_input_file() {
  local file="$1"
  local line url
  local n=0

  if [[ "$file" != "-" && (! -f "$file" || ! -r "$file") ]]; then
    err "cannot read input file: $file"
    (( INPUT_ERRORS++ ))
    return
  fi

  while IFS= read -r line || [[ -n "$line" ]]; do
    (( n++ ))

    # Skip empty lines and comments.
    [[ "$line" =~ '^[[:space:]]*(#|$)' ]] && continue

    # Extract all HTTP(S) URLs from the line.
    while [[ "$line" =~ '(https?://[^[:space:]]+)' ]]; do
      url="$MATCH"

      # Remove trailing punctuation, if present.
      url="${url%%[\)\],;]*}"

      add_url "$url" "$([[ "$file" == "-" ]] && print -r -- '<stdin>' || print -r -- "$file")" "$n"

      # Remove the matched URL to avoid an infinite loop.
      line="${line#*"$MATCH"}"
    done
  done < "$([[ "$file" == "-" ]] && print -r -- /dev/stdin || print -r -- "$file")"
}


# Hash the origin separately from the endpoint.
# Header values affect endpoint identity but are never stored in the path.
endpoint_parts() {
  local u="$1"
  local rest authority scheme host port origin_key endpoint_key

  scheme="${u%%://*}"
  rest="${u#*://}"
  authority="${rest%%[/?#]*}"

  if [[ "$authority" == \[*\]* ]]; then
    host="${authority%%\]*}"
    host="${host#\[}"
    port="${authority#*\]}"
    port="${port#:}"
  else
    host="${authority%%:*}"
    port="${authority#*:}"
    [[ "$port" == "$authority" ]] && port=''
  fi

  host="${host:l}"

  if [[ -z "$port" ]]; then
    [[ "$scheme" == https ]] && port=443 || port=80
  fi

  origin_key="$(
    print -rn -- "$scheme|$host|$port" |
      sha256sum | awk '{print $1}'
  )"

  endpoint_key="$(
    {
      print -r -- "$u"
      printf '%s\n' "${HTTP_HEADERS[@]}"
    } | sha256sum | awk '{print $1}'
  )"

  REPLY="$origin_key $endpoint_key"
}

record_path() {
  endpoint_parts "$1"
  local -a parts
  parts=(${=REPLY})

  print -r -- "$CACHE_DIR/origins/${parts[1]}/endpoints/${parts[2]}"
}

# Validate all files and metadata required for a usable cache entry.
# An empty body is valid, but the file itself must exist.
valid_record() {
  local dir="$1"

  [[ -d "$dir" ]] || return 1
  [[ -s "$dir/metadata.json" ]] || return 1
  [[ -f "$dir/body.bin" ]] || return 1
  [[ -f "$dir/headers.txt" ]] || return 1

  jq -e '
    .schema_version == 1
    and (.request_url | type == "string")
    and (.curl_exit | type == "number" and . == 0)
    and (.http_status | type == "number" and . >= 100 and . <= 599)
  ' "$dir/metadata.json" >/dev/null 2>&1
}

fetch_url() {
  local url="$1" dest="$2"
  local temp curl_rc=0 attempt=0
  local meta_file diag_file body_file headers_file
  local http_status_code effective ctype size time_total
  local remote_ip ssl_verify request_ts
  local stage lock backup safe_diag
  local tries=0 header

  temp="$(mktemp -d "${TMPDIR:-/tmp}/webrecon.XXXXXXXX")" || {
    err "cannot create temporary directory"
    return 4
  }

  chmod 700 "$temp"

  body_file="$temp/body.bin"
  headers_file="$temp/headers.txt"
  meta_file="$temp/writeout.txt"
  diag_file="$temp/diagnostics.log"
  safe_diag="$temp/diagnostics-redacted.log"

  while true; do
    : > "$body_file"
    : > "$headers_file"
    : > "$diag_file"
    : > "$meta_file"

    local -a curl_args
    curl_args=(
      --silent
      --show-error
      --request GET
      --user-agent "$USER_AGENT"
      --connect-timeout "$CONNECT_TIMEOUT"
      --max-time "$TIMEOUT"
      --dump-header "$headers_file"
      --output "$body_file"
      --write-out $'\n__WEBRECON__\n%{http_code}\n%{url_effective}\n%{content_type}\n%{size_download}\n%{time_total}\n%{remote_ip}\n%{ssl_verify_result}\n'
    )

    for header in "${HTTP_HEADERS[@]}"; do
      curl_args+=(--header "$header")
    done

    (( VERBOSE )) && curl_args+=(--verbose)
    curl_args+=(-- "$url")

    curl "${curl_args[@]}" > "$meta_file" 2> "$diag_file"
    curl_rc=$?

    if (( curl_rc == 6 || curl_rc == 7 || curl_rc == 28 ||
          curl_rc == 52 || curl_rc == 55 || curl_rc == 56 )) &&
       (( attempt < RETRIES )); then
      (( attempt++ ))
      debug "retry $attempt/$RETRIES for $url (curl exit $curl_rc)"
      continue
    fi

    break
  done

  (( NETWORK_REQUESTS++ ))

  # Never expose request header values in verbose diagnostics.
  sed -E 's/^([<>] [^:]+:).*/\1 [REDACTED]/' \
    "$diag_file" > "$safe_diag"

  if (( curl_rc != 0 )); then
    err "request failed for $url (curl exit $curl_rc): $(tail -n 2 "$safe_diag" | tr '\n' ' ' | cut -c1-300)"
    rm -rf -- "$temp"
    return 1
  fi

  # IMPORTANT: do not use the reserved Zsh parameter name "status".
  http_status_code="$(sed -n '/^__WEBRECON__/{n;p;}' "$meta_file" | head -n1)"
  effective="$(sed -n '/^__WEBRECON__/{n;n;p;}' "$meta_file" | head -n1)"
  ctype="$(sed -n '/^__WEBRECON__/{n;n;n;p;}' "$meta_file" | head -n1)"
  size="$(sed -n '/^__WEBRECON__/{n;n;n;n;p;}' "$meta_file" | head -n1)"
  time_total="$(sed -n '/^__WEBRECON__/{n;n;n;n;n;p;}' "$meta_file" | head -n1)"
  remote_ip="$(sed -n '/^__WEBRECON__/{n;n;n;n;n;n;p;}' "$meta_file" | head -n1)"
  ssl_verify="$(sed -n '/^__WEBRECON__/{n;n;n;n;n;n;n;p;}' "$meta_file" | head -n1)"

  request_ts="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"

  if [[ ! "$http_status_code" == <-> ]] ||
     (( http_status_code < 100 || http_status_code > 599 )); then
    rm -rf -- "$temp"
    err "invalid HTTP status returned by curl for $url"
    return 1
  fi

  if ! mkdir -p -- "${dest:h}"; then
    rm -rf -- "$temp"
    err "cannot create cache parent for $url: ${dest:h}"
    return 4
  fi

  stage="$dest.stage.$$.$RANDOM"
  lock="${dest}.lock"
  backup="$dest.old.$$"

  # Serialize commits to the same cache record.
  while ! mkdir -m 700 -- "$lock" 2>/dev/null; do
    (( tries++ ))

    if (( tries > 100 )); then
      rm -rf -- "$temp"
      err "timed out waiting for cache lock: $lock"
      return 4
    fi

    sleep 0.1
  done

  if ! mkdir -m 700 -- "$stage"; then
    rmdir -- "$lock" 2>/dev/null || true
    rm -rf -- "$temp"
    err "cannot create cache staging directory: $stage"
    return 4
  fi

  if ! cp -- "$body_file" "$stage/body.bin" ||
     ! cp -- "$headers_file" "$stage/headers.txt"; then
    rm -rf -- "$stage" "$temp"
    rmdir -- "$lock" 2>/dev/null || true
    err "cache write failed for $url"
    return 4
  fi

  if (( VERBOSE )); then
    cp -- "$safe_diag" "$stage/diagnostics.log" ||
      debug "could not save diagnostics for $url"
  fi

  if ! jq -n \
    --arg url "$url" \
    --arg effective "$effective" \
    --arg content_type "$ctype" \
    --arg requested_at "$request_ts" \
    --arg remote_ip "$remote_ip" \
    --argjson status "$http_status_code" \
    --argjson size "${size:-0}" \
    --argjson duration "${time_total:-0}" \
    --argjson curl_exit "$curl_rc" \
    --argjson ssl_verify "${ssl_verify:-0}" \
    --argjson schema 1 \
    '{
      schema_version: $schema,
      request_url: $url,
      request_identity: $url,
      requested_at: $requested_at,
      http_status: $status,
      effective_url: $effective,
      content_type: $content_type,
      download_size: $size,
      duration_seconds: $duration,
      remote_ip: $remote_ip,
      ssl_verify_result: $ssl_verify,
      curl_exit: $curl_exit,
      body_transfer_decoding:
        "curl default HTTP transfer decoding; no content transformation requested"
    }' > "$stage/metadata.json"; then
    rm -rf -- "$stage" "$temp"
    rmdir -- "$lock" 2>/dev/null || true
    err "metadata write failed for $url"
    return 4
  fi

  if ! valid_record "$stage"; then
    rm -rf -- "$stage" "$temp"
    rmdir -- "$lock" 2>/dev/null || true
    err "new cache record failed integrity validation for $url"
    return 4
  fi

  # Preserve the old record until the new record has been fully staged.
  if [[ -d "$dest" ]]; then
    if ! mv -- "$dest" "$backup"; then
      rm -rf -- "$stage" "$temp"
      rmdir -- "$lock" 2>/dev/null || true
      err "cannot back up existing cache record for $url"
      return 4
    fi
  fi

  if mv -- "$stage" "$dest"; then
    rm -rf -- "$backup"
  else
    [[ -d "$backup" ]] && mv -- "$backup" "$dest"
    rm -rf -- "$stage"
    rmdir -- "$lock" 2>/dev/null || true
    rm -rf -- "$temp"
    err "atomic cache commit failed for $url"
    return 4
  fi

  rmdir -- "$lock" 2>/dev/null || true

  if (( http_status_code >= 400 )); then
    log "[http] $http_status_code $url (response cached)"
  else
    debug "cached $url"
  fi

  rm -rf -- "$temp"
  return 0
}

report_finding() {
  local section="$1" severity="$2" confidence="$3"
  local line="$4" desc="$5" excerpt="$6"

  (( FINDINGS++ ))

  printf '  [%s/%s; confidence=%s] line %s: %s' \
    "${severity:u}" "$section" "$confidence" "$line" "$desc"

  [[ -n "$excerpt" ]] && printf ' — %s' "${excerpt[1,$CONTEXT]}"
  printf '\n'
}

run_pattern_section() {
  local section="$1" body="$2" headers="$3"
  local pat_id pat_section mode pattern desc severity confidence flags
  local source line line_no matched excerpt

  if [[ ! -s "$body" ]]; then
    print '  (empty response body)'
    return 0
  fi

  if (( $(wc -c < "$body") > MAX_BODY )); then
    print "  [SKIPPED] body exceeds --max-body ($MAX_BODY bytes)"
    return 2
  fi

  if LC_ALL=C tr -d '\000' < "$body" | cmp -s - "$body"; then
    :
  else
    print '  [SKIPPED] binary response body (NUL byte detected)'
    return 2
  fi

  while IFS=$'\t' read -r pat_section pat_id mode pattern desc severity confidence flags; do
    [[ "$pat_section" == "$section" || "$pat_section" == '*' ]] || continue
    [[ -z "$pat_id" || "$pat_id" == \#* ]] && continue

    source="$body"
    [[ "$flags" == *headers* ]] && source="$headers"
    line_no=0

    while IFS= read -r line || [[ -n "$line" ]]; do
      (( line_no++ ))
      matched=0

      if [[ "$mode" == literal ]]; then
        [[ "${line:l}" == *"${pattern:l}"* ]] && matched=1
      else
        print -r -- "$line" | grep -Eiq -- "$pattern" 2>/dev/null &&
          matched=1
      fi

      (( matched )) || continue

      excerpt="$(
        print -r -- "$line" |
          tr '\r\t' '  ' |
          sed -E 's/([[:cntrl:]])/?/g' |
          cut -c1-240
      )"

      if [[ "$section" == secrets && "$SHOW_SECRETS" -eq 0 ]]; then
        excerpt="$(
          print -r -- "$excerpt" |
            sed -E 's/([A-Za-z0-9_+\/-]{12,})/[REDACTED]/g'
        )"
        desc="$desc (matched value redacted)"
      fi

      report_finding "$section" "$severity" "$confidence" \
        "$line_no" "$desc" "$excerpt"

    done < "$source"
  done < "$PATTERNS"

  return 0
}

detect_patterns()  { run_pattern_section "$1" "$2" "$3"; }
detect_urls()      { run_pattern_section "$1" "$2" "$3"; }
detect_comments()  { run_pattern_section "$1" "$2" "$3"; }
detect_scripts()   { run_pattern_section "$1" "$2" "$3"; }
detect_api()       { run_pattern_section "$1" "$2" "$3"; }
detect_secrets()   { run_pattern_section "$1" "$2" "$3"; }
detect_debug()     { run_pattern_section "$1" "$2" "$3"; }
detect_errors()    { run_pattern_section "$1" "$2" "$3"; }
detect_files()     { run_pattern_section "$1" "$2" "$3"; }
detect_security()  { run_pattern_section "$1" "$2" "$3"; }

run_section() {
  local section="$1" dir="$2"
  local body="$dir/body.bin" headers="$dir/headers.txt"
  local id name desc handler sources rc=0

  while IFS=$'\t' read -r id name desc handler sources; do
    [[ "$id" == "$section" ]] || continue

    printf '\n[%s] %s\n' "${id:u}" "$name"

    if (( $+functions[$handler] )); then
      "$handler" "$section" "$body" "$headers" || rc=$?
    else
      err "unknown handler '$handler' for section '$id'"
      (( SECTION_ERRORS++ ))
      rc=1
    fi

    if (( rc == 1 )); then
      err "section $section failed for record $dir"
      (( SECTION_ERRORS++ ))
    fi

    return $rc
  done < "$REGISTRY"

  err "section '$section' is not registered"
  (( SECTION_ERRORS++ ))
  return 1
}

analyze_record() {
  local url="$1" dir="$2" source="$3"
  local metadata http_status_code ctype rc=0 section

  if ! valid_record "$dir"; then
    err "missing or unusable cache record for $url"
    return 3
  fi

  metadata="$dir/metadata.json"

  # IMPORTANT: "status" is reserved by Zsh. Use another variable name.
  http_status_code="$(jq -r '.http_status' "$metadata")"
  ctype="$(jq -r '.content_type // "unknown"' "$metadata")"

  printf '\n============================================================\nTarget: %s\nSource: %s\nHTTP Status: %s\nContent-Type: %s\nCache: %s\n' \
    "$url" "$source" "$http_status_code" "$ctype" \
    "$([[ "$source" == cache ]] && print HIT || print MISS)"

  for section in "${SECTIONS[@]}"; do
    run_section "$section" "$dir" || {
      rc=$?
      (( rc == 2 )) && (( SECTION_ERRORS++ ))
      (( rc == 1 )) && (( SECTION_ERRORS++ ))
    }
  done

  return $rc
}

load_inventory() {
  local metadata url clean

  [[ -d "$CACHE_DIR/origins" ]] || return 0

  while IFS= read -r metadata; do
    [[ -f "$metadata" ]] || continue

    url="$(jq -er '.request_url | strings' "$metadata" 2>/dev/null)" || {
      err "invalid inventory metadata: $metadata"
      continue
    }

    validate_url "$url" || {
      err "invalid URL in cache metadata: $metadata"
      continue
    }

    clean="$(strip_fragment "$url")"

    if [[ -z "${SEEN_URLS[$clean]-}" ]]; then
      SEEN_URLS[$clean]=1
      INPUT_URLS+=("$clean")
    fi
  done < <(
    find "$CACHE_DIR/origins" -type f -name metadata.json -print 2>/dev/null
  )
}

# ---------------------------------------------------------------------------
# Argument parsing
# ---------------------------------------------------------------------------

while (( $# )); do
  case "$1" in
    -u|--url)
      need_value "$@"
      add_url "$2" '<argument>' ''
      shift 2
      ;;

    -U|--urls)
      shift
      (( $# )) || usage_error "-U requires at least one URL"

      local_count=0

      while (( $# )) && [[ "$1" != -* ]]; do
        add_url "$1" '<argument>' ''
        shift
        (( local_count++ ))
      done

      (( local_count > 0 )) ||
        usage_error "-U requires at least one URL"
      ;;

    -i|--input)
      need_value "$@"
      INPUT_FILES+=("$2")
      shift 2
      ;;

    -s|--section)
      need_value "$@"
      SECTIONS+=("${(@s:,:)2}")
      shift 2
      ;;

    -c|--cache-dir)
      need_value "$@"
      CACHE_DIR="$2"
      shift 2
      ;;

    -r|--refresh)
      [[ "$CACHE_MODE" == normal && $REFRESH_ALL -eq 0 ]] ||
        usage_error "refresh modes are mutually exclusive"
      CACHE_MODE=refresh
      shift
      ;;

    --refresh-all)
      [[ "$CACHE_MODE" == normal && $REFRESH_ALL -eq 0 ]] ||
        usage_error "refresh modes are mutually exclusive"
      REFRESH_ALL=1
      shift
      ;;

    --no-cache)
      [[ "$CACHE_MODE" == normal && $REFRESH_ALL -eq 0 ]] ||
        usage_error "cache modes are mutually exclusive"
      CACHE_MODE=no-cache
      shift
      ;;

    --cache-only)
      [[ "$CACHE_MODE" == normal && $REFRESH_ALL -eq 0 ]] ||
        usage_error "cache modes are mutually exclusive"
      CACHE_MODE=cache-only
      shift
      ;;

    --timeout)
      need_value "$@"
      TIMEOUT="$2"
      shift 2
      ;;

    --connect-timeout)
      need_value "$@"
      CONNECT_TIMEOUT="$2"
      shift 2
      ;;

    --retries)
      need_value "$@"
      RETRIES="$2"
      shift 2
      ;;

    --jobs)
      need_value "$@"
      JOBS="$2"
      shift 2
      ;;

    -H|--header)
      need_value "$@"

      [[ "$2" != *$'\r'* && "$2" != *$'\n'* ]] ||
        usage_error "HTTP headers must not contain CR or LF"

      [[ "$2" == *:* && "$2" != :* ]] ||
        usage_error "header must have the form 'Name: value'"

      HTTP_HEADERS+=("$2")
      shift 2
      ;;

    --headers-file)
      need_value "$@"

      [[ -r "$2" && -f "$2" ]] ||
        usage_error "cannot read headers file: $2"

      headers_path="$2"

      while IFS= read -r header_line || [[ -n "$header_line" ]]; do
        [[ -z "$header_line" || "$header_line" == \#* ]] && continue

        [[ "$header_line" != *$'\r'* && "$header_line" != *$'\n'* ]] ||
          usage_error "invalid header in headers file"

        [[ "$header_line" == *:* && "$header_line" != :* ]] ||
          usage_error "invalid header line in $headers_path"

        HTTP_HEADERS+=("$header_line")
      done < "$headers_path"

      shift 2
      ;;

    -o|--output-dir)
      need_value "$@"
      OUTPUT_DIR="$2"
      shift 2
      ;;

    --context)
      need_value "$@"
      CONTEXT="$2"
      shift 2
      ;;

    --max-body)
      need_value "$@"
      MAX_BODY="$2"
      shift 2
      ;;

    --show-secrets)
      SHOW_SECRETS=1
      shift
      ;;

    -v|--verbose)
      VERBOSE=1
      shift
      ;;

    -q|--quiet)
      QUIET=1
      shift
      ;;

    --list-sections)
      sections_list
      exit $?
      ;;

    -h|--help)
      help
      exit 0
      ;;

    --version)
      print -r -- "$TOOL $VERSION"
      exit 0
      ;;

    --)
      shift
      while (( $# )); do
        add_url "$1" '<argument>' ''
        shift
      done
      ;;

    -*)
      usage_error "unknown option: $1"
      ;;

    *)
      add_url "$1" '<argument>' ''
      shift
      ;;
  esac
done

# ---------------------------------------------------------------------------
# Validation
# ---------------------------------------------------------------------------

for n in "$TIMEOUT" "$CONNECT_TIMEOUT"; do
  [[ "$n" == <-> || "$n" == <->.<-> ]] ||
    usage_error "timeouts must be positive numbers"
done

for n in "$RETRIES" "$JOBS" "$CONTEXT" "$MAX_BODY"; do
  [[ "$n" == <-> ]] ||
    usage_error "retries, jobs, context and max-body must be integers"
done

(( JOBS > 0 && TIMEOUT > 0 && CONNECT_TIMEOUT > 0 &&
   RETRIES >= 0 && CONTEXT >= 1 && MAX_BODY >= 1 )) ||
  usage_error 'numeric options are out of range'

for dep in curl jq sha256sum grep sed awk find mktemp cmp tr tail cut wc \
           date head cp mv rm mkdir rmdir sleep; do
  command -v "$dep" >/dev/null 2>&1 || {
    print -u2 -- "missing dependency: $dep"
    exit 4
  }
done

[[ -r "$REGISTRY" && -r "$PATTERNS" ]] || {
  print -u2 -- "section registry or pattern configuration is missing: $REGISTRY / $PATTERNS"
  exit 4
}

for file in "${INPUT_FILES[@]}"; do
  read_input_file "$file"
done

if (( REFRESH_ALL )); then
  load_inventory
fi

if [[ "$CACHE_MODE" == cache-only && ${#INPUT_URLS[@]} -eq 0 ]]; then
  load_inventory
fi

if (( ${#INPUT_URLS[@]} == 0 )); then
  if (( REFRESH_ALL )) || [[ "$CACHE_MODE" == cache-only ]]; then
    :
  else
    usage_error 'no URLs supplied (use -u, -U or -i)'
  fi
fi

typeset -a registered resolved
registered=()
resolved=()

while IFS=$'\t' read -r id name desc handler sources; do
  [[ -n "$id" && "$id" != \#* ]] && registered+=("$id")
done < "$REGISTRY"

if (( ${#SECTIONS[@]} == 0 )); then
  SECTIONS=(all)
fi

if [[ "${SECTIONS[*]}" == *all* ]]; then
  SECTIONS=("${registered[@]}")
else
  for section in "${SECTIONS[@]}"; do
    [[ " ${registered[*]} " == *" $section "* ]] ||
      usage_error "unknown section '$section'; valid sections: ${(j:, :)registered}"

    [[ " ${resolved[*]} " == *" $section "* ]] ||
      resolved+=("$section")
  done

  SECTIONS=("${resolved[@]}")
fi

if ! mkdir -p -- "$OUTPUT_DIR"; then
  err "cannot create output directory: $OUTPUT_DIR"
  exit 4
fi

REPORT="$OUTPUT_DIR/report-$(date -u '+%Y%m%dT%H%M%SZ')-$$.txt"

: > "$REPORT" || {
  err "cannot write report: $REPORT"
  exit 4
}

exec 3>&1
exec 1>>"$REPORT"

log "Report: $REPORT"

# ---------------------------------------------------------------------------
# Main processing loop
# ---------------------------------------------------------------------------

for url in "${INPUT_URLS[@]}"; do
  (( ENDPOINTS++ ))

  dir="$(record_path "$url")"
  source='cache'

  if [[ "$CACHE_MODE" != no-cache && "$CACHE_MODE" != cache-only ]]; then
    if ! mkdir -p -- "${dir:h}"; then
      err "cannot create cache directory: ${dir:h}"
      continue
    fi

    debug "cache record path: $dir"
  fi

  # --no-cache: always fetch, never use the persistent cache.
  if [[ "$CACHE_MODE" == no-cache ]]; then
    temp_record="$(mktemp -d "${TMPDIR:-/tmp}/webrecon-nocache.XXXXXXXX")" || {
      err 'cannot create temporary response directory'
      continue
    }

    if fetch_url "$url" "$temp_record/record"; then
      dir="$temp_record/record"
      source='network'
    else
      (( ERRORS++ ))
      rm -rf -- "$temp_record"
      continue
    fi

    analyze_record "$url" "$dir" "$source" || {
      rc=$?
      (( rc == 3 )) && (( INPUT_ERRORS++ ))
    }

    rm -rf -- "$temp_record"
    continue
  fi

  should_fetch=0

  # --refresh and --refresh-all intentionally bypass valid cache entries.
  if [[ "$CACHE_MODE" == refresh ]] || (( REFRESH_ALL )); then
    should_fetch=1

  # --cache-only must never fall through to the network.
  elif [[ "$CACHE_MODE" == cache-only ]]; then
    if valid_record "$dir"; then
      (( CACHE_HITS++ ))
      debug "cache hit: $url"
    else
      err "cache-only: no usable cached response for $url"
      (( INPUT_ERRORS++ ))
      continue
    fi

  # Normal mode: a valid record is a cache hit.
  elif valid_record "$dir"; then
    (( CACHE_HITS++ ))
    debug "cache hit: $url"

  # Normal mode: missing/corrupt record requires a fetch.
  else
    should_fetch=1
    debug "cache miss: $url"
  fi

  if (( should_fetch )); then
    if fetch_url "$url" "$dir"; then
      source='network'
    else
      (( ERRORS++ ))

      # A failed refresh must not discard a previously valid record.
      if valid_record "$dir"; then
        log "using preserved prior cache entry after refresh failure: $url"
        source='cache'
        (( CACHE_HITS++ ))
      else
        continue
      fi
    fi
  fi

  analyze_record "$url" "$dir" "$source" || {
    rc=$?
    (( rc == 3 )) && (( INPUT_ERRORS++ ))
  }
done

printf '\n[SUMMARY]\nEndpoints processed: %d\nCache hits: %d\nNetwork requests: %d\nSections executed per endpoint: %d\nFindings: %d\nErrors: %d\nSection errors/skips: %d\nReport: %s\n' \
  "$ENDPOINTS" "$CACHE_HITS" "$NETWORK_REQUESTS" \
  "${#SECTIONS[@]}" "$FINDINGS" "$ERRORS" "$SECTION_ERRORS" "$REPORT"

exec 1>&3
cat -- "$REPORT"

if (( ERRORS > 0 || INPUT_ERRORS > 0 || SECTION_ERRORS > 0 )); then
  exit 1
fi

exit 0

