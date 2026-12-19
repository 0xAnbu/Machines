Bash based scanner for dump files like #hprof_java, #heap_dump, etc.

Its purpose is to identify potential database credentials, connection URLs, configuration settings, passwords, tokens, API keys, and private keys stored in application memory.

Its output is a text-based report grouping **matches by category** and character encoding, displaying **surrounding context** to help investigate potential secrets. The tool provides a **summary of matches** but  secrets detection is **not guaranteed**.

```
#!/bin/bash
# High-recall string triage for Java HPROF / heap-dump files.
# Requires: Bash, GNU strings, GNU grep, mktemp, awk (normally present on Linux).
# This is triage, not a guarantee that every secret in a heap dump will be found.

set -uo pipefail

VERSION='1.0'
DUMP=''
SECTION_ARG=''
ENCODING_ARG='all'
CONTEXT=4
MIN_LEN=2

# Section definitions. Keep patterns broad enough for different Java frameworks,
# database vendors, and dynamic usernames, while printing context around matches.
declare -A SECTION_TITLE
# Patterns are GNU grep extended regular expressions.
declare -A SECTION_REGEX
SECTION_TITLE[jdbc]='JDBC URLs, drivers, and connection endpoints'
SECTION_REGEX[jdbc]='jdbc:[[:alnum:]_.+%-]+:|r2dbc:[[:alnum:]_.+%-]+:|org\.(postgresql|h2|mysql|mariadb|oracle|microsoft\.sqlserver|sqlite|hsqldb|sybase|firebird)\.'

SECTION_TITLE[config]='Java framework and ORM database configuration'
SECTION_REGEX[config]='datasource|hibernate\.connection|jakarta\.persistence\.jdbc|javax\.persistence\.jdbc|spring\.r2dbc|quarkus\.datasource|micronaut\.datasources|hikari(config|cp)?|connection(Properties|Url|URL)|jdbc\.(url|user(name)?|password|driver)|database\.(url|user(name)?|password|driver)'

SECTION_TITLE[env]='Database-related environment variable and configuration names'
SECTION_REGEX[env]='(^|[^[:alnum:]_])(DB|DATABASE|JDBC|DATASOURCE|JAKARTA|SPRING|QUARKUS|MICRONAUT|HIBERNATE|POSTGRES|POSTGRESQL|MYSQL|MARIADB|ORACLE|MONGO|MONGODB|SQLSERVER|SQL_SERVER|PG)[_./-][[:alnum:]_.-]*(URL|URI|HOST|PORT|NAME|USER(NAME|_ID)?|UID|PASS(WORD|WD)?|PWD|SECRET|CREDENTIALS?)|(^|[^[:alnum:]_])(PGPASSWORD|MYSQL_PWD|MONGO_INITDB_ROOT_PASSWORD|ORACLE_PASSWORD)([^[:alnum:]_]|$)'

SECTION_TITLE[setters]='Credential fields, getters, setters, and likely username/password neighborhoods'
SECTION_REGEX[setters]='set(Jdbc)?get(Jdbc)?(User(name)?|Password|Passwd|Pwd|Url|URL|Login|Credential)|jdbc(User(name)?|Password|Url|URL)|(^|[^[:alnum:]_])(username|user_name|uid|login|account)[[:space:]]*[:=]|(^|[^[:alnum:]_])(pass(word|wd)?|pwd|secret)[[:space:]]*[:=]' 

SECTION_TITLE[sql]='SQL user/role creation and stored password hash patterns'
SECTION_REGEX[sql]='CREATE[[:space:]]+(USER|ROLE|LOGIN)|ALTER[[:space:]]+(USER|ROLE|LOGIN)|IDENTIFIED[[:space:]]+BY|PASSWORD[[:space:]]*=|SALT.{0,120}HASH|HASH.{0,120}SALT|CREATE[[:space:]]+LOGIN'

SECTION_TITLE[secrets]='Generic secrets, tokens, keys, and credential assignments'
SECTION_REGEX[secrets]='(password|passwd|passphrase|pwd|secret|token|api[_-]?key|client[_-]?secret|access[_-]?key|access[_-]?token|refresh[_-]?token|private[_ -]?key|authorization|bearer)[[:space:]"'"'"'`]{0,12}[:=][[:space:]"'"'"'`]{0,12}[^[:space:]"'"'"'`,;]{4,}|-----BEGIN ([A-Z0-9 ]+ )?PRIVATE KEY-----|ssh-rsa[[:space:]]+[A-Za-z0-9+/=]{40,}'

ALL_SECTIONS=(jdbc config env setters sql secrets)
ALL_ENCODINGS=(ascii le be)

usage() {
  cat <<'USAGE'
Usage:
  dump-scan.sh -f heapdump [options]
  dump-scan.sh heapdump [options]

Options:
  -f, --file FILE           HPROF/heap-dump file
  -s, --sections LIST       One or more comma-separated section names or numbers
                            Example: --sections jdbc,sql
                                     --sections 1,3,5
                                     --sections all
  -e, --encodings LIST      ascii,le,be or all (default: all)
                            ascii = single-byte strings, le/be = UTF-16 LE/BE
  -c, --context N           Context lines around each match (default: 4)
  -n, --min-length N        Minimum string length (default: 2)
  -l, --list-sections       List section numbers and names
  -h, --help                Show this help

When --sections is omitted on a terminal, an interactive section picker appears.
Enter section numbers/names separated by commas, or 'all'.

Sections:
  1 jdbc     JDBC URLs, drivers, and connection endpoints
  2 config   Java framework and ORM database configuration
  3 env      Database-related environment/configuration names
  4 setters  Credential setter/field markers and nearby strings
  5 sql      SQL user creation and password hash statements
  6 secrets  Generic credential/token/private-key indicators

Examples:
  ./dump-scan.sh heapdump
  ./dump-scan.sh -f heapdump --sections jdbc,env
  ./dump-scan.sh heapdump -s 4,5 -c 6
  ./dump-scan.sh heapdump --sections all --encodings ascii
  Reduce output when investigating large files
  ./dump-scan.sh heapdump --sections setters,sql --context 2
  scan only ordinary strings
  ./dump-scan.sh heapdump --sections all --encodings ascii
  display section list
  ./dump-scan.sh --list-sections

USAGE
}

list_sections() {
  local i=1 s
  for s in "${ALL_SECTIONS[@]}"; do
    printf '  %d %-8s %s\n' "$i" "$s" "${SECTION_TITLE[$s]}"
    ((i++))
  done
}

err() { printf 'Error: %s\n' "$*" >&2; }

# Parse long and short options. A bare first non-option argument is treated as FILE.
while (($#)); do
  case "$1" in
    -f|--file)
      (($# >= 2)) || { err "missing value for $1"; exit 2; }
      DUMP=$2; shift 2 ;;
    -s|--sections)
      (($# >= 2)) || { err "missing value for $1"; exit 2; }
      SECTION_ARG=$2; shift 2 ;;
    -e|--encodings)
      (($# >= 2)) || { err "missing value for $1"; exit 2; }
      ENCODING_ARG=$2; shift 2 ;;
    -c|--context)
      (($# >= 2)) || { err "missing value for $1"; exit 2; }
      CONTEXT=$2; shift 2 ;;
    -n|--min-length)
      (($# >= 2)) || { err "missing value for $1"; exit 2; }
      MIN_LEN=$2; shift 2 ;;
    -l|--list-sections)
      list_sections; exit 0 ;;
    -h|--help)
      usage; exit 0 ;;
    --)
      shift
      if (($#)); then
        [[ -z "$DUMP" ]] || { err 'file specified more than once'; exit 2; }
        DUMP=$1; shift
      fi
      (($# == 0)) || { err "unexpected arguments: $*"; exit 2; }
      break ;;
    -* )
      err "unknown option: $1"; usage >&2; exit 2 ;;
    * )
      if [[ -z "$DUMP" ]]; then DUMP=$1; else err "unexpected argument: $1"; exit 2; fi
      shift ;;
  esac
done

if [[ -z "$DUMP" ]]; then
  usage >&2
  exit 2
fi
if [[ ! -f "$DUMP" || ! -r "$DUMP" ]]; then
  err "file not found or not readable: $DUMP"; exit 2
fi
if ! [[ "$CONTEXT" =~ ^[0-9]+$ ]] || ((CONTEXT > 100)); then
  err '--context must be an integer between 0 and 100'; exit 2
fi
if ! [[ "$MIN_LEN" =~ ^[0-9]+$ ]] || ((MIN_LEN < 1 || MIN_LEN > 1000)); then
  err '--min-length must be an integer between 1 and 1000'; exit 2
fi

# Resolve section names/numbers, allowing names, 1-based indexes, duplicates, or 'all'.
if [[ -z "$SECTION_ARG" ]]; then
  if [[ -t 0 ]]; then
    printf 'Heap dump: %s\n\nChoose sections (numbers or names, comma-separated; "all" for everything).\n' "$DUMP"
    list_sections
    printf '\nSelection [all]: '
    IFS= read -r SECTION_ARG || SECTION_ARG='all'
    [[ -n "$SECTION_ARG" ]] || SECTION_ARG='all'
  else
    err '--sections is required when input is not an interactive terminal'; exit 2
  fi
fi

SELECTED=()
if [[ "${SECTION_ARG,,}" == 'all' || "${SECTION_ARG,,}" == '*' ]]; then
  SELECTED=("${ALL_SECTIONS[@]}")
else
  normalized=${SECTION_ARG//[[:space:]]/}
  IFS=',' read -r -a requested <<< "$normalized"
  for item in "${requested[@]}"; do
    [[ -n "$item" ]] || continue
    item=${item,,}
    if [[ "$item" =~ ^[0-9]+$ ]]; then
      idx=$((10#$item))
      if ((idx < 1 || idx > ${#ALL_SECTIONS[@]})); then
        err "invalid section number: $item"; exit 2
      fi
      item=${ALL_SECTIONS[$((idx-1))]}
    fi
    found=0
    for s in "${ALL_SECTIONS[@]}"; do [[ "$s" == "$item" ]] && found=1; done
    if (( ! found )); then
      err "unknown section: $item"; err "valid names: ${ALL_SECTIONS[*]}"; exit 2
    fi
    duplicate=0
    for s in "${SELECTED[@]}"; do [[ "$s" == "$item" ]] && duplicate=1; done
    (( duplicate )) || SELECTED+=("$item")
  done
fi
((${#SELECTED[@]} > 0)) || { err 'no sections selected'; exit 2; }

# Resolve character encodings.
SELECTED_ENCODINGS=()
if [[ "${ENCODING_ARG,,}" == 'all' ]]; then
  SELECTED_ENCODINGS=("${ALL_ENCODINGS[@]}")
else
  normalized=${ENCODING_ARG//[[:space:]]/}
  IFS=',' read -r -a requested_enc <<< "$normalized"
  for enc in "${requested_enc[@]}"; do
    enc=${enc,,}
    case "$enc" in
      ascii|s) enc=ascii ;;
      le|little|utf16le) enc=le ;;
      be|big|utf16be) enc=be ;;
      *) err "unknown encoding: $enc (use ascii, le, be, or all)"; exit 2 ;;
    esac
    duplicate=0
    for e in "${SELECTED_ENCODINGS[@]}"; do [[ "$e" == "$enc" ]] && duplicate=1; done
    (( duplicate )) || SELECTED_ENCODINGS+=("$enc")
  done
fi
((${#SELECTED_ENCODINGS[@]} > 0)) || { err 'no encodings selected'; exit 2; }

if ! command -v strings >/dev/null 2>&1 || ! command -v grep >/dev/null 2>&1; then
  err 'required command not found; install binutils (strings) and grep'; exit 2
fi

TMPDIR_SCAN=$(mktemp -d "${TMPDIR:-/tmp}/hprof-secret-scan.XXXXXX") || { err 'could not create temp directory'; exit 2; }
cleanup() { rm -rf -- "$TMPDIR_SCAN"; }
trap cleanup EXIT HUP INT TERM

printf '[*] Extracting strings from: %s\n' "$DUMP"
printf '[*] Selected sections: %s\n' "${SELECTED[*]}"
printf '[*] Encodings: %s | context: %s | minimum string length: %s\n\n' "${SELECTED_ENCODINGS[*]}" "$CONTEXT" "$MIN_LEN"

# Materialize each encoding once. Offsets are relative to the original dump.
for enc in "${SELECTED_ENCODINGS[@]}"; do
  out="$TMPDIR_SCAN/$enc.txt"
  case "$enc" in
    ascii) strings -a -t x -n "$MIN_LEN" -e s -- "$DUMP" > "$out" ;;
    le)    strings -a -t x -n "$MIN_LEN" -e l -- "$DUMP" > "$out" ;;
    be)    strings -a -t x -n "$MIN_LEN" -e b -- "$DUMP" > "$out" ;;
  esac
  if [[ ! -s "$out" ]]; then
    printf '[!] No strings extracted for encoding: %s\n' "$enc" >&2
  fi
done

TOTAL_MATCHING_STREAMS=0
for sec in "${SELECTED[@]}"; do
  printf '\n================================================================\n'
  printf 'SECTION: %s — %s\n' "$sec" "${SECTION_TITLE[$sec]}"
  printf '================================================================\n'
  section_found=0
  for enc in "${SELECTED_ENCODINGS[@]}"; do
    printf '\n--- Encoding: %s ---\n' "$enc"
    if grep -iEn -C "$CONTEXT" --color=never -- "${SECTION_REGEX[$sec]}" "$TMPDIR_SCAN/$enc.txt"; then
      section_found=1
      ((TOTAL_MATCHING_STREAMS++))
    fi
  done
  if (( ! section_found )); then
    printf '(No matches for this section in the selected encodings.)\n'
  fi
done

printf '\n================================================================\n'
if (( TOTAL_MATCHING_STREAMS == 0 )); then
  printf 'No pattern matches found. This does NOT prove the dump contains no secrets.\n'
else
  printf 'Completed. Matched section/encoding streams: %d\n' "$TOTAL_MATCHING_STREAMS"
fi
printf 'Review adjacent matches and correlate values with their fields/objects; string proximity alone is not proof of a credential relationship.\n'
printf 'Treat reports and heap dumps as sensitive: matches may expose live passwords, tokens, hashes, or private keys.\n'
```