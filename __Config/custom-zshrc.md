```
# ~/.zshrc file for zsh interactive shells.

[...default config...]

# ==============================================================================
# CUSTOM ZSH CONFIGURATION
# ==============================================================================

# ------------------------------------------------------------------------------
# ENVIRONMENT
# ------------------------------------------------------------------------------

# export _JAVA_AWT_WM_NONREPARENTING=1

# export GOENV_ROOT="$HOME/.goenv"
# export PATH="$GOENV_ROOT/bin:$HOME/.local/bin:$HOME/.dotnet:/opt/kerbrute:/opt/pmp:$PATH"
# command -v goenv >/dev/null 2>&1 && eval "$(goenv init - zsh)"

# export NVM_DIR="$HOME/.config/nvm"
# [[ -s "$NVM_DIR/nvm.sh" ]] && source "$NVM_DIR/nvm.sh"
# [[ -s "$NVM_DIR/bash_completion" ]] && source "$NVM_DIR/bash_completion"

# Load persistent variables stored by store().
[[ -f "$HOME/.zsh_vars" ]] && source "$HOME/.zsh_vars"

# store vars in var:value format across terminal sessions (space separated for multiple vars)
store() {
    local pair name value file="$HOME/.zsh_vars" escaped

    touch "$file" || return 1

    for pair in "$@"; do
        [[ "$pair" == *:* ]] || {
            print -u2 -- "Usage: store var:value [var:value ...]"
            return 1
        }

        name="${pair%%:*}"
        value="${pair#*:}"

        [[ "$name" =~ '^[a-zA-Z_][a-zA-Z0-9_]*$' ]] || {
            print -u2 -- "Invalid variable name: $name"
            return 1
        }

        # Remove any previous assignment, then write a shell-quoted value.
        escaped=$(printf '%q' "$value") || return 1
        sed -i "/^${name}=/d" "$file" || return 1
        printf '%s=%s\n' "$name" "$escaped" >> "$file" || return 1

        typeset -gx "$name=$value"
    done
}

# clear all or specific vars in .zsh_vars
store-clear() {
    local name file="$HOME/.zsh_vars"
    touch "$file" || return 1

    if (( $# == 0 )); then
        while IFS='=' read -r name _; do
            [[ "$name" =~ '^[a-zA-Z_][a-zA-Z0-9_]*$' ]] && unset "$name"
        done < "$file"
        : > "$file"
        return
    fi

    for name in "$@"; do
        [[ "$name" =~ '^[a-zA-Z_][a-zA-Z0-9_]*$' ]] || continue
        sed -i "/^${name}=/d" "$file" || return 1
        unset "$name"
    done
}

# ------------------------------------------------------------------------------
# ALIASES
# ------------------------------------------------------------------------------

# Filesystem
if command -v lsd >/dev/null 2>&1; then
    alias ls='lsd --group-dirs=first'
    alias l='lsd --group-dirs=first'
    alias ll='lsd -lh --group-dirs=first'
    alias la='lsd -a --group-dirs=first'
    alias lla='lsd -lha --group-dirs=first'
else
    alias ll='ls -lh'
    alias la='ls -A'
    alias l='ls -CF'
fi

alias py='python3'

# Security tools
alias snmpcheck='/opt/snmpcheck/snmpcheck-1.9.rb'
alias hash-id='python3 /opt/cracking/hash-id.py'
alias ldapdump='python3 /opt/ldapdomaindump/ldapdomaindump.py'

alias ilspy='dotnet "$HOME/Downloads/ILSpy/ICSharpCode.ILSpyCmd/bin/Debug/net10.0/ilspycmd.dll"'
alias ilspy-gui='dotnet "$HOME/Downloads/AvaloniaILSpy/ILSpy/bin/Release/net6.0/ILSpy.dll"'
alias il2cppdumper='dotnet "$HOME/Downloads/Il2CppDumper/Il2CppDumper/bin/Release/net8.0/Il2CppDumper.dll"'
alias rusthound-ce="$HOME/Downloads/RustHound-CE/rusthound-ce"

# ------------------------------------------------------------------------------
# IP ADDRESS UTILITIES
# ------------------------------------------------------------------------------

# IPv4 address -> 8 hexadecimal digits.
ipv4-hex() {
    local ip="${1:-}" octet result=""
    local -a octets

    [[ "$ip" =~ '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' ]] || {
        print -u2 -- "Usage: ipv4-hex <IPv4>"
        return 1
    }

    IFS='.' read -rA octets <<< "$ip"

    for octet in "${octets[@]}"; do
        [[ "$octet" =~ '^[0-9]+$' ]] && (( 10#$octet <= 255 )) 2>/dev/null || {
            print -u2 -- "Invalid IPv4 octet: $octet"
            return 1
        }
        printf -v octet '%02x' "$((10#$octet))"
        result+="$octet"
    done

    print -r -- "$result"
}

# IPv6 address -> hexadecimal without colons. This removes colons but does not expand compressed IPv6 notation.
ipv6-hex() {
    local ip="${1:-}"

    [[ "$ip" == *:* && "$ip" =~ '^[0-9a-fA-F:]+$' ]] || {
        print -u2 -- "Usage: ipv6-hex <IPv6>"
        return 1
    }

    print -r -- "${ip//:/}"
}

# Automatically select IPv4 or IPv6 conversion.
ip-hex() {
    local ip="${1:-}"

    if [[ "$ip" =~ '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' ]]; then
        ipv4-hex "$ip"
    elif [[ "$ip" == *:* && "$ip" =~ '^[0-9a-fA-F:]+$' ]]; then
        ipv6-hex "$ip"
    else
        print -u2 -- "Invalid IP address: $ip"
        return 1
    fi
}

# IPv4 -> unsigned decimal integer.
ip-dec() {
    local ip="${1:-}" octet
    local -a octets

    [[ "$ip" =~ '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' ]] || {
        print -u2 -- "Usage: ip-dec <IPv4>"
        return 1
    }

    IFS='.' read -rA octets <<< "$ip"

    for octet in "${octets[@]}"; do
        [[ "$octet" =~ '^[0-9]+$' ]] && (( 10#$octet <= 255 )) 2>/dev/null || {
            print -u2 -- "Invalid IPv4 octet: $octet"
            return 1
        }
    done

    printf '%u\n' "$(( (10#${octets[1]} << 24) |
                      (10#${octets[2]} << 16) |
                      (10#${octets[3]} << 8)  |
                       10#${octets[4]} ))"
}

# Display IPv4 addresses on active interfaces.
get_ips() {
    if [[ -n "${1:-}" ]]; then
        ip -o -4 addr show up dev "$1" 2>/dev/null |
            awk '{split($4,a,"/"); print $2 ": " a[1]}'
    else
        ip -o -4 addr show up |
            awk '
                $2 != "lo" && $2 != "docker0" && $2 !~ /^br-/ {
                    split($4,a,"/")
                    print $2 ": " a[1]
                }
            '
    fi
}

# Display interface addresses and optionally copy them.
ipp() {
    local output

    if [[ -n "${1:-}" ]]; then
        output=$(ip -o -4 addr show up dev "$1" |
            awk '{split($4,a,"/"); print a[1]}')
    else
        output=$(ip -o -4 addr show up |
            awk '$2 != "lo" {
                split($4,a,"/")
                print $2 "\t" a[1]
            }')
    fi

    print -r -- "$output"

    if command -v xclip >/dev/null 2>&1; then
        printf '%s' "$output" | xclip -selection clipboard
    fi
}

# ------------------------------------------------------------------------------
# TARGET MANAGEMENT
# ------------------------------------------------------------------------------

TARGET_FILE="$HOME/.targets-ips"

# Refresh target variables from ~/.targets-ips: tt = first line, tt2 = second line, and so on.
tt-refresh() {
    local file="$TARGET_FILE" i=1 line name

    # Remove previously loaded target variables.
    unset tt
    local old_name
    for old_name in ${(k)parameters}; do
        [[ "$old_name" =~ '^tt[0-9]+$' ]] && unset "$old_name"
    done

    [[ -r "$file" ]] || return 0

    while IFS= read -r line || [[ -n "$line" ]]; do
        name="tt$i"
        [[ $i -eq 1 ]] && name=tt
        typeset -gx "$name=$line"
        (( i++ ))
    done < "$file"
}

# Initialize target variables when Zsh starts.
tt-refresh 2>/dev/null

# Print a target by line number (default: line 1).
tt-line() {
    local line="${1:-1}"

    [[ "$line" =~ '^[0-9]+$' ]] && (( line >= 1 )) || {
        print -u2 -- "Usage: tt-line [line]"
        return 1
    }

    sed -n "${line}p" "$TARGET_FILE"
}

# Copy a target by line number (default: line 1).
tt-copy() {
    local target
    target=$(tt-line "${1:-1}") || return
    [[ -n "$target" ]] || {
        print -u2 -- "Target line is empty or does not exist."
        return 1
    }

    if command -v xclip >/dev/null 2>&1; then
        printf '%s' "$target" | xclip -selection clipboard
        print -r -- "[+] Copied: $target"
    else
        print -r -- "$target"
    fi
}

# Replace the entire target file.
tt-paste() {
    (( $# > 0 )) || {
        print -u2 -- "Usage: tt-paste <target>"
        return 1
    }

    printf '%s\n' "$*" > "$TARGET_FILE" || return
    tt-refresh
}

# Append a target on a new line.
tt-append() {
    (( $# > 0 )) || {
        print -u2 -- "Usage: tt-append <target>"
        return 1
    }

    printf '%s\n' "$*" >> "$TARGET_FILE" || return
    tt-refresh
}

# Replace text in the target file. Usage: f-oscp <old> <new>
f-oscp() {
    [[ $# -eq 2 ]] || {
        print -u2 -- "Usage: f-oscp <old> <new>"
        return 1
    }

    command -v sponge >/dev/null 2>&1 || {
        print -u2 -- "Install moreutils for sponge."
        return 1
    }

    sed "s|$1|$2|g" "$TARGET_FILE" | sponge "$TARGET_FILE" || return
    tt-refresh
}

# ------------------------------------------------------------------------------
# NMAP UTILITIES
# ------------------------------------------------------------------------------

# Extract open ports and host IP from an Nmap grepable output file.
getPorts() {
    local file="${1:-}" ports ip_address tmp

    [[ -r "$file" ]] || {
        print -u2 -- "Usage: getPorts <nmap.gnmap>"
        return 1
    }

    ports=$(grep -Eo '[0-9]{1,5}/open' "$file" |
        cut -d/ -f1 | sort -nu | paste -sd, -)
    ip_address=$(awk '/^Host: / {print $2; exit}' "$file")
    tmp=$(mktemp) || return

    {
        print
        print -r -- "[*] Extracting information..."
        print
        printf '\t[*] IP Address: %s\n' "${ip_address:-unknown}"
        printf '\t[*] Open ports: %s\n\n' "${ports:-none}"
    } > "$tmp"

    cat "$tmp"

    if [[ -n "$ports" ]] && command -v xclip >/dev/null 2>&1; then
        printf '%s' "$ports" | xclip -selection clipboard
        print -- "[+] Ports copied to clipboard."
    fi

    rm -f "$tmp"
}

# Search installed Nmap scripts by category or text.
nmap-scripts() {
    (( $# > 0 )) || {
        print -u2 -- "Usage: nmap-scripts <pattern>"
        return 1
    }

    grep -ilE "categories.*$1|$1.*categories" \
        /usr/share/nmap/scripts/*.nse 2>/dev/null
}

# Full TCP scan, targeted TCP scan, then UDP scan.
nmap-full() {
    (( $# >= 1 )) || {
        print -u2 -- "Usage: nmap-full <target> [additional Nmap arguments]"
        return 1
    }

    local target="$1"
    shift
    local -a extra_args
    extra_args=("$@")
    local ports
    local file="./ports"
    
    print -r -- "[*] Full TCP port scan: $target"
    
    echo "sudo nmap -sS -vvv -n -Pn --open --min-rate 3000 -p- -oG ports '$target' '${extra_args[@]}'"
    echo
    
    sudo nmap -sS -vvv -n -Pn --open --min-rate 3000 \
        -p- -oG ports "$target" "${extra_args[@]}" || return

    ports=$(grep -Eo '[0-9]{1,5}/open' "$file" |
        cut -d/ -f1 | sort -nu | paste -sd, -)
    ip_address=$(awk '/^Host: / {print $2; exit}' "$file")
    tmp=$(mktemp) || return
    echo
    print -r -- "[*] Targeted TCP scan: $ports"
    echo "sudo nmap -sVC -vvv -n -Pn -oN targeted -p '$ports' '$target' '${extra_args[@]}'"
    echo 

    if [[ -n "$ports" ]]; then        
        sudo nmap -sVC -vvv -n -Pn \
            -oN targeted -p "$ports" \
            "$target" "${extra_args[@]}" || return
    else
        print -- "[!] No open TCP ports found."
    fi
    
    print -r -- "[*] Full UDP port scan: $target"
    echo "sudo nmap -sU -n -Pn --min-rate 3000 -p- -oN uports '$target' '${extra_args[@]}'"
    echo 
    sudo nmap -sU -n -Pn --min-rate 3000 -p- -oN uports "$target" "${extra_args[@]}"
    grep -vE '(no-response|closed)' uports
    sudo chmod 666 targeted
    ports=$(grep -vE '(no-response|closed)' uports | grep -i '/udp')
    
    if [ -n "$ports" ]; then
    	print -- "[*] Targeted UDP scan: $ports"
    	echo "sudo nmap -sVC -sU -vvv -n -Pn -oN targeted -p '$ports' '$target' '${extra_args[@]}'"
        echo 
    	sudo nmap -sVC -sU -vvv -n -Pn -oN targeted -p "$ports" "$target" "${extra_args[@]}"
    	
    else
        
        print -- "[*] UDP top 20 scan"
        echo "sudo nmap -sU --top-ports 20 -n -Pn -oG uports '$target' '${extra_args[@]}'"
        echo 
    	sudo nmap -sU --top-ports 20 -n -Pn -oG uports "$target" "${extra_args[@]}"
 
        ports="$(grep -Eo '[0-9]{1,5}/open' './uports' | awk -F '/' '{print $1}' | xargs | tr ' ' ',')"
    	echo
        echo "sudo nmap -sVC -sU -vvv -n -Pn -oN utargeted -p"$ports" '$target' '${extra_args[@]}'"
        echo
    	sudo nmap -sVC -sU -vvv -n -Pn -oN utargeted -p"$ports" "$target" "${extra_args[@]}" 
    fi

    print -- "[+] Ended scan of $target"
}

# ------------------------------------------------------------------------------
# WEB ENUMERATION
# ------------------------------------------------------------------------------

# Usage: webenum [-no-vhost] <domain> <port1,port2,...> [wordlist] # Append "s" to a port to use HTTPS, e.g. 443s.
webenum() {
    local domain=""
    local ports=""
    local output=""
    local threads=20
    local wordlist=""
    local vhost_wordlist="/usr/share/SecLists/Discovery/DNS/subdomains-top1million-110000.txt"
    local run_dirsearch=1
    local run_wordlist=0
    local run_vhost=1
    local insecure=0
    local p scheme url port
    local -a port_list

    while [[ $# -gt 0 ]]; do
        case "$1" in
            -we|--wordlist-ext)
                [[ -n "$2" ]] || { echo "Error: $1 requires a file." >&2; return 1; }
                wordlist="$2"
                run_wordlist=2
                shift 2
                ;;
          -w|--wordlist)
                [[ -n "$2" ]] || { echo "Error: $1 requires a file." >&2; return 1; }
                wordlist="$2"
                run_wordlist=1
                shift 2
                ;;
            --no-wordlist)
                run_wordlist=0
                wordlist=""
                shift
                ;;
            --no-dirsearch)
                run_dirsearch=0
                run_wordlist=0
                shift
                ;;
            --no-vhost)
                run_vhost=0
                shift
                ;;
            -t|--threads)
                [[ "$2" == <-> && "$2" -gt 0 ]] || {
                    echo "Error: threads must be a positive integer." >&2
                    return 1
                }
                threads="$2"
                shift 2
                ;;
            -o|--output)
                [[ -n "$2" ]] || { echo "Error: $1 requires a directory." >&2; return 1; }
                output="$2"
                shift 2
                ;;
            --vhost-wordlist)
                [[ -n "$2" ]] || { echo "Error: $1 requires a file." >&2; return 1; }
                vhost_wordlist="$2"
                shift 2
                ;;
            -k|--insecure)
                insecure=1
                shift
                ;;
            -h|--help)
                cat <<'EOF'
Usage:
  webenum [OPTIONS] DOMAIN PORTS

Arguments:
  DOMAIN                    Target domain, e.g. example.com
  PORTS                     Comma-separated ports; append 's' for HTTPS.
		            Example: 80,443s,8080,8443s

Options:
  -we, --wordlist-ext FILE  Run an additional dirsearch pass with FILE
  -w, --wordlist	    Run a specific wordlist
  --no-wordlist             Disable the additional wordlist pass (default)
  --no-dirsearch            Skip both dirsearch passes
  --no-vhost                Skip Gobuster vhost enumeration
  -t, --threads N           Gobuster threads (default: 20)
  -o, --output DIR          Output directory (default: ./webenum-DOMAIN)
  --vhost-wordlist FILE     Gobuster vhost wordlist
  -k, --insecure            Allow invalid TLS certificates in dirsearch
  -h, --help                Show this help

Examples:
  webenum example.com 80,443s
  webenum -w /tmp/custom.txt example.com 80,443s
  webenum --no-wordlist --no-vhost example.com 8080
  webenum --no-vhost example.com 80
  webenum -t 40 -o results example.com 80,443s
EOF
                return 0
                ;;
            -*)
                echo "Error: unknown option: $1" >&2
                return 1
                ;;
            *)
                if [[ -z "$domain" ]]; then
                    domain="$1"
                elif [[ -z "$ports" ]]; then
                    ports="$1"
                else
                    echo "Error: unexpected argument: $1" >&2
                    return 1
                fi
                shift
                ;;
        esac
    done

    if [[ -z "$domain" || -z "$ports" ]]; then
        echo "Usage: webenum [OPTIONS] DOMAIN PORTS" >&2
        echo "Run 'webenum --help' for details." >&2
        return 1
    fi

    if (( run_dirsearch == 0 && run_vhost == 0 )); then
        echo "Error: all enumeration tools are disabled." >&2
        return 1
    fi

    output="${output:-./webenum-${domain}}"
    mkdir -p "$output" || return 1

    local -a port_list
    port_list=("${(@s:,:)ports}")

    for p in "${port_list[@]}"; do
        if [[ "$p" == *s ]]; then
            scheme="https"
            port="${p%s}"
        else
            scheme="http"
            port="$p"
        fi

        if [[ "$port" != <-> || "$port" -lt 1 || "$port" -gt 65535 ]]; then
            echo "Error: invalid port: $p" >&2
            return 1
        fi

        url="${scheme}://${domain}:${port}"

        echo
        echo "=== Target: $url ==="
        echo "$p"

	if (( run_dirsearch )); then
	    echo "[+] Dirsearch: default wordlist"

	    local -a ds_args
	    ds_args=(
		-u "$url"
		-o "${output}/${p}-default.txt"
	    	-r 
	    )
	    (( insecure )) && ds_args+=(-k)

	    if (( run_wordlist == 1 )); then
		ds_args+=(-w "$wordlist")
		ds_args[4]="${output}/${p}-custom.txt"
	    fi

	    dirsearch "${ds_args[@]}"

	    if (( run_wordlist == 2 )); then
		echo "[+] Dirsearch: custom wordlist ($wordlist)"

		ds_args=(
		    -u "$url"
		    -w "$wordlist"
		    -o "${output}/${p}-extended.txt"
		    -r 
		)
		(( insecure )) && ds_args+=(-k)

		dirsearch "${ds_args[@]}"
	    fi
	fi

        if (( run_vhost )); then
            echo "[+] Gobuster: virtual host enumeration"
            gobuster vhost \
                -u "$url" \
                -w "$vhost_wordlist" \
                -t "$threads" \
                -o "${output}/${port}-vhost.txt" \
                -ad
        fi
    done

    echo
    echo "[+] Results saved in: $output"
}


# ------------------------------------------------------------------------------
# STATIC ANALYSIS
# ------------------------------------------------------------------------------

_exiftool_full_run() {
    local description="$1"
    shift

    local answer

    if ! command -v "$1" >/dev/null 2>&1; then
        echo "[!] Herramienta no instalada: $1"
        return
    fi

    echo
    read "answer?¿Ejecutar ${description}? [y/N]: "

    if [[ "$answer" =~ '^[Yy]$' ]]; then
        echo
        echo "[+] Ejecutando: $description"
        "$@"
    else
        echo "[-] Omitido: $description"
    fi
}

exiftool-full() {
    local img="$1"

    if [[ -z "$img" || ! -f "$img" ]]; then
        echo "Uso: exiftool-full <imagen>"
        return 1
    fi

    echo "======================================"
    echo " IMAGE FORENSICS: $img"
    echo "======================================"

    # 1. ExifTool: ejecución obligatoria
    echo "[+] EXIFTOOL"
    exiftool -a -u -U -ee3 -api RequestAll=3 -g1 "$img"

    # 2. Identificación
    _exiftool_full_run "Identificar formato" file "$img"

    _exiftool_full_run "Información de imagen" identify -verbose "$img"

    # 3. Strings
    _exiftool_full_run "Strings ASCII" strings -a -n 4 "$img"

    _exiftool_full_run "Strings UTF-16 LE" strings -a -el "$img"

    _exiftool_full_run "Strings UTF-16 BE" strings -a -eb "$img"

    # 4. Estructura
    _exiftool_full_run "Binwalk" binwalk "$img"

    _exiftool_full_run "Binwalk entropy" binwalk -E "$img"

    # 5. Recuperación de archivos
    _exiftool_full_run "Foremost carving" foremost -i "$img" -o "${img}.foremost"

    # 6. Esteganografía
    _exiftool_full_run "Zsteg LSB" zsteg -a "$img"

    _exiftool_full_run "Steghide info" steghide info "$img"

    _exiftool_full_run "Outguess extraction" outguess -r "$img" "${img}.outguess"

    # 7. Análisis visual
    _exiftool_full_run "OCR Tesseract" tesseract "$img" stdout

    _exiftool_full_run "QR / Barcode" zbarimg --quiet "$img"

    # 8. Automatización avanzada
    _exiftool_full_run "StegoVeritas" stegoveritas "$img"

    echo
    echo "======================================"
    echo " ANALYSIS FINISHED"
    echo "======================================"
}

# ------------------------------------------------------------------------------
# ACTIVE DIRECTORY
# ------------------------------------------------------------------------------

# Filter certificate templates using enrollment-rights criteria. Validate the JSON schema against your Certipy version.
get-custom-cert() {
    [[ -r "${1:-}" ]] || {
        print -u2 -- "Usage: get-custom-cert <certipy-json>"
        return 1
    }

    command -v jq >/dev/null 2>&1 || {
        print -u2 -- "jq is required."
        return 1
    }

    jq '
        ."Certificate Templates"
        | to_entries[]
        | select(
            (
                .value.Permissions."Enrollement Permissions"."Enrollement Rights"
                // []
            )
            | any(test("domain|enterprise|RAS"; "i"))
            | not
        )
    ' "$1"
}

# Merge realm and domain_realm sections from two krb5.conf files.
krb5fuse() {
    [[ $# -ge 2 ]] || {
        print -u2 -- "Usage: krb5fuse <krb5.conf> <krb5.conf> [output]"
        return 1
    }

    local file1="$1" file2="$2"
    local output="${3:-/tmp/krb5-merged.conf}"

    [[ -r "$file1" && -r "$file2" ]] || {
        print -u2 -- "Cannot read both input files."
        return 1
    }

    {
        print -- '[libdefaults]'
        print -- '    dns_lookup_kdc = false'
        print -- '    dns_lookup_realm = false'
        print
        print -- '[realms]'

        for file in "$file1" "$file2"; do
            awk '
                /^\[realms\]/ { section=1; next }
                /^\[/ { section=0 }
                section && NF { print }
            ' "$file"
        done

        print
        print -- '[domain_realm]'

        for file in "$file1" "$file2"; do
            awk '
                /^\[domain_realm\]/ { section=1; next }
                /^\[/ { section=0 }
                section && NF { print }
            ' "$file"
        done
    } > "$output" || return

    print -r -- "[+] Created: $output"
}



# Test username:credential pairs against targets using NetExec. # Examples:  adm-check [-r 1,10] -c creds.txt (--all/-p <protocol>) [--mode password/hash]
adm-check() {
    emulate -L zsh
    setopt localoptions

    local range=""
    local credentials=""
    local mode="auto"

    local -a protocols=()
    local all_protocols=false

    local value proto
    local start=1
    local end=0
    local i target entry username credential detected_mode
    local rc=0
    local line_number credential_count=0
    local help_output protocol_line
    local -a discovered_protocols=()

    # --------------------------------------------------
    # Argument parsing
    # --------------------------------------------------

    while (( $# )); do
        case "$1" in
            -r|--range)
                (( $# >= 2 )) && [[ -n "$2" ]] || {
                    print -u2 -- "[ERROR] $1 requires a range in START,END format."
                    print -u2 -- "        Example: --range 1,10"
                    return 2
                }

                range="$2"
                shift 2
                ;;

            -c|--credentials)
                (( $# >= 2 )) && [[ -n "$2" ]] || {
                    print -u2 -- "[ERROR] $1 requires a credentials file."
                    return 2
                }

                credentials="$2"
                shift 2
                ;;

            -p|--protocol)
                (( $# >= 2 )) && [[ -n "$2" ]] || {
                    print -u2 -- "[ERROR] $1 requires a protocol."
                    return 2
                }

                value="$2"

                # Split comma-separated protocols.
                while [[ "$value" == *,* ]]; do
                    proto="${value%%,*}"

                    [[ -n "$proto" ]] || {
                        print -u2 -- "[ERROR] Empty protocol in argument: $2"
                        return 2
                    }

                    protocols+=("$proto")
                    value="${value#*,}"
                done

                [[ -n "$value" ]] || {
                    print -u2 -- "[ERROR] Empty protocol in argument: $2"
                    return 2
                }

                protocols+=("$value")
                shift 2
                ;;

            -a|--all)
                all_protocols=true
                shift
                ;;

            -m|--mode)
                (( $# >= 2 )) && [[ -n "$2" ]] || {
                    print -u2 -- "[ERROR] $1 requires a mode."
                    return 2
                }

                mode="$2"
                shift 2
                ;;

            -h|--help)
                print -- "Usage:"
                print -- "  adm-check [--range START,END]"
                print -- "             --credentials FILE"
                print -- "             (--protocol PROTO... | --all)"
                print -- "             [--mode auto|password|hash]"
                print -- ""
                print -- "Options:"
                print -- "  -r, --range START,END  Target line range (inclusive)"
                print -- "                         Default: process all available lines"
                print -- "  -c, --credentials FILE Credentials file"
                print -- "  -p, --protocol PROTO   Repeatable or comma-separated"
                print -- "  -a, --all              Discover protocols from nxc help"
                print -- "  -m, --mode MODE        auto, password, or hash"
                print -- "  -h, --help             Show this help"
                print -- ""
                print -- "Examples:"
                print -- "  adm-check -c creds.txt -p smb"
                print -- "  adm-check -r 1,10 -c creds.txt -p smb,ssh"
                print -- "  adm-check -r 5,20 -c creds.txt --all"
                return 0
                ;;

            *)
                print -u2 -- "[ERROR] Unknown option: $1"
                print -u2 -- "        Use --help to see valid options."
                return 2
                ;;
        esac
    done

    # --------------------------------------------------
    # Validate optional range
    # --------------------------------------------------

    if [[ -n "$range" ]]; then
        if [[ "$range" != *,* ]]; then
            print -u2 -- "[ERROR] Invalid range: ${(q)range}"
            print -u2 -- "        Expected START,END, for example 1,10."
            return 2
        fi

        start="${range%%,*}"
        end="${range#*,}"

        if [[ "$end" == *,* ]]; then
            print -u2 -- "[ERROR] Invalid range: ${(q)range}"
            print -u2 -- "        Specify exactly two numbers: START,END."
            return 2
        fi

        [[ "$start" =~ '^[0-9]+$' && "$end" =~ '^[0-9]+$' ]] || {
            print -u2 -- "[ERROR] Invalid range: ${(q)range}"
            print -u2 -- "        Both values must be positive integers."
            return 2
        }

        (( ${#start} <= 9 && ${#end} <= 9 )) || {
            print -u2 -- "[ERROR] Range values cannot exceed 999999999."
            return 2
        }

        # Force decimal interpretation of leading-zero values.
        start=$(( 10#$start ))
        end=$(( 10#$end ))

        (( start >= 1 )) || {
            print -u2 -- "[ERROR] Range start must be at least 1."
            return 2
        }

        (( end >= start )) || {
            print -u2 -- "[ERROR] Range end must be greater than or equal to its start."
            return 2
        }
    else
        # Without a range, continue until tt-line returns nothing.
        start=1
        end=0
    fi

    # --------------------------------------------------
    # Validate credentials
    # --------------------------------------------------

    [[ -n "$credentials" ]] || {
        print -u2 -- "[ERROR] Missing required option: --credentials FILE"
        return 2
    }

    [[ -f "$credentials" && -r "$credentials" ]] || {
        print -u2 -- "[ERROR] Credentials file does not exist or is unreadable:"
        print -u2 -- "        ${(q)credentials}"
        return 2
    }

    [[ "$mode" == auto || "$mode" == password || "$mode" == hash ]] || {
        print -u2 -- "[ERROR] Invalid mode: ${(q)mode}"
        print -u2 -- "        Allowed values: auto, password, hash."
        return 2
    }

    # --------------------------------------------------
    # Validate dependencies
    # --------------------------------------------------

    (( $+commands[nxc] )) || {
        print -u2 -- "[ERROR] NetExec (nxc) was not found in PATH."
        return 1
    }

    (( $+functions[tt-line] || $+commands[tt-line] )) || {
        print -u2 -- "[ERROR] Required helper 'tt-line' was not found."
        return 1
    }

    # --------------------------------------------------
    # Protocol selection
    # --------------------------------------------------

    if [[ "$all_protocols" == true ]]; then
        (( ${#protocols[@]} == 0 )) || {
            print -u2 -- "[ERROR] --all cannot be combined with --protocol."
            return 2
        }

        help_output=$(nxc --help 2>&1) || {
            print -u2 -- "[ERROR] Failed to execute 'nxc --help'."
            print -u2 -- "$help_output"
            return 1
        }

        protocol_line=$(
            print -r -- "$help_output" |
                grep -iE '^[[:space:]]*protocols?:[[:space:]]*' |
                head -n 1
        )

        [[ -n "$protocol_line" ]] || {
            print -u2 -- "[ERROR] Could not discover protocols from 'nxc --help'."
            print -u2 -- "        Specify protocols explicitly with --protocol."
            return 1
        }

        value="${protocol_line#*:}"
        value="${value//,/ }"
        discovered_protocols=(${(z)value})

        for proto in "${discovered_protocols[@]}"; do
            [[ "$proto" == [[:alnum:]_-]## ]] || continue
            protocols+=("$proto")
        done

        (( ${#protocols[@]} > 0 )) || {
            print -u2 -- "[ERROR] No usable protocols were discovered."
            return 1
        }
    fi

    (( ${#protocols[@]} > 0 )) || {
        print -u2 -- "[ERROR] No protocols specified."
        print -u2 -- "        Use --protocol PROTO or --all."
        return 2
    }

    # Remove duplicate protocols.
    protocols=(${(u)protocols})

    for proto in "${protocols[@]}"; do
        [[ "$proto" =~ '^[[:alnum:]_-]+$' ]] || {
            print -u2 -- "[ERROR] Invalid protocol name: ${(q)proto}"
            return 2
        }
    done

    # --------------------------------------------------
    # Validate credentials file
    # --------------------------------------------------

    line_number=0

    while IFS= read -r entry || [[ -n "$entry" ]]; do
        (( line_number++ ))

        [[ -z "$entry" || "$entry" == \#* ]] && continue

        if [[ "$entry" != *:* ]]; then
            print -u2 -- "[WARNING] Skipping malformed credentials entry at line $line_number: missing ':' separator."
            continue
        fi

        username="${entry%%:*}"
        credential="${entry#*:}"

        if [[ -z "$username" || -z "$credential" ]]; then
            print -u2 -- "[WARNING] Skipping incomplete credentials entry at line $line_number."
            continue
        fi

        (( credential_count++ ))
    done < "$credentials"

    (( credential_count > 0 )) || {
        print -u2 -- "[ERROR] No valid credentials found in ${(q)credentials}."
        return 2
    }

    print -- "[INFO] Loaded $credential_count credential entries."
    print -- "[INFO] Protocols: ${(j:, :)protocols}"
    print -- "[INFO] Mode: $mode"

    if [[ -n "$range" ]]; then
        print -- "[INFO] Target range: $start-$end"
    else
        print -- "[INFO] Target range: all available lines"
    fi

    # --------------------------------------------------
    # Process targets
    # --------------------------------------------------

    i=$start

    while true; do
        # Stop after the requested range, if one was provided.
        if [[ -n "$range" ]] && (( i > end )); then
            break
        fi

        target=$(tt-line "$i")
        if (( $? != 0 )); then
            print -u2 -- "[ERROR] tt-line failed while retrieving line $i."
            rc=1
            break
        fi

        # No result means the available target lines are exhausted.
        if [[ -z "$target" ]]; then
            if [[ -n "$range" ]]; then
                print -- "[INFO] No target at line $i; stopping early."
            else
                print -- "[INFO] No more targets available at line $i; finished."
            fi
            break
        fi

        print -- ""
        print -- "[INFO] Processing target line $i: $target"

        while IFS= read -r entry || [[ -n "$entry" ]]; do
            [[ -z "$entry" || "$entry" == \#* ]] && continue
            [[ "$entry" == *:* ]] || continue

            username="${entry%%:*}"
            credential="${entry#*:}"

            [[ -n "$username" && -n "$credential" ]] || continue

            detected_mode="$mode"

            if [[ "$mode" == auto ]]; then
                if [[ "$credential" =~ '^[[:xdigit:]]{32}$' ||
                      "$credential" =~ '^[[:xdigit:]]{32}:[[:xdigit:]]{32}$' ]]; then
                    detected_mode="hash"
                else
                    detected_mode="password"
                fi
            fi

            for proto in "${protocols[@]}"; do
                print -- "[INFO] Target: $target | Protocol: $proto | User: $username | Mode: $detected_mode"

                if [[ "$detected_mode" == hash ]]; then
                    nxc "$proto" "$target" -u "$username" -H "$credential"
                else
                    nxc "$proto" "$target" -u "$username" -p "$credential"
                fi

                if (( $? != 0 )); then
                    print -u2 -- "[ERROR] NetExec failed for target '$target', protocol '$proto', user '$username'."
                    rc=1
                fi
            done
        done < "$credentials"

        (( i++ ))
    done

    (( rc == 0 )) || {
        print -u2 -- "[WARNING] One or more operations failed."
    }

    return $rc
}

# basic active directory setup krb5, time and hosts 
ad-setup() {
    [[ $# -le 1 ]] || {
        print -u2 -- "Usage: adm-setup [target]"
        return 1
    }

    local target="${1:-$tt}"

    [[ -n "$target" ]] || {
        print -u2 -- "[!] No target specified."
        return 1
    }

    print "\n[*] Stopping systemd-timesyncd..."
    sudo systemctl stop systemd-timesyncd || return 1

    print "\n[*] Synchronizing time with $target..."
    sudo ntpdate -u "$target" || {
        print -u2 -- "[!] Time synchronization failed."
        return 1
    }

    print "\n[*] Generating Kerberos configuration..."
    sudo nxc smb "$target" --generate-krb5-file /etc/krb5.conf || {
        print -u2 -- "[!] Kerberos configuration generation failed."
        return 1
    }

    export KRB5_CONFIG=/etc/krb5.conf
    print "[+] KRB5_CONFIG=$KRB5_CONFIG"

    print "\n[*] Generating hosts file..."
    nxc smb "$target" --generate-hosts-file /tmp/hosts || {
        print -u2 -- "[!] Hosts-file generation failed."
        return 1
    }

    print "\n[*] Appending generated entries to /etc/hosts..."
    sudo tee -a /etc/hosts < /tmp/hosts > /dev/null || {
        print -u2 -- "[!] Failed to update /etc/hosts."
        return 1
    }

    print "\n[+] Setup completed."
}

# ------------------------------------------------------------------------------
# PYENV
# ------------------------------------------------------------------------------

# Usage: pyenv-local <version>
pyenv-local() {
    [[ $# -eq 1 ]] || {
        print -u2 -- "Usage: pyenv-local <version>"
        return 1
    }

    export PYENV_ROOT="$HOME/.pyenv"
    [[ -d "$PYENV_ROOT/bin" ]] && export PATH="$PYENV_ROOT/bin:$PATH"

    command -v pyenv >/dev/null 2>&1 || {
        print -u2 -- "pyenv is not installed or not in PATH."
        return 1
    }

    eval "$(pyenv init - zsh)" || return
    pyenv local "$1"
}

# ------------------------------------------------------------------------------
# SESSION LOGGING
# ------------------------------------------------------------------------------

TLOGGER_ACTIVE=$(cat "$HOME/logging" 2>/dev/null)
INTERFACE=$(cat "$HOME/interface" 2>/dev/null)
TLOGGER_LOG="$HOME/Desktop/logs/session_$(date -u +%Y%m%d_%H%M%S)_UTC.log"
SESSION_LOG="$HOME/Desktop/logs/session.log"
TLOGGER_TMP="/tmp/tlogger.$$"

logger-start() {
    [[ -n "$TLOGGER_ACTIVE" ]] && return 0

    mkdir -p "$HOME/Desktop/logs" || return 1
    print -rn -- "1" > "$HOME/logging"
    export TLOGGER_ACTIVE=1

    print -rn -- "${1:-}" > "$HOME/interface"
    export INTERFACE="${1:-}"

    print -- "[+] Logging started"
    print -r -- "[+] Log file: $TLOGGER_LOG"
}

logger-stop() {
    unset TLOGGER_ACTIVE
    rm -f "$HOME/logging" "$HOME/interface"
    print -- "[+] Logging stopped"
}

tlogger_preexec() {
    [[ -n "$TLOGGER_ACTIVE" ]] || return 0

    TLOGGER_CMD="$1"
    TLOGGER_FD=3
    exec 3>&1
    exec > >(tee "$TLOGGER_TMP") 2>&1
}

tlogger_precmd() {
    [[ -n "${TLOGGER_CMD:-}" ]] || return 0

    # Always restore stdout/stderr, including when the command was logger-stop.
    exec 1>&3 2>&1
    exec 3>&-

    if [[ -z "$TLOGGER_ACTIVE" ]]; then
        : > "$TLOGGER_TMP"
        unset TLOGGER_CMD
        return 0
    fi

    local header
    header=$(printf '┌──(%s㉿%s)-[%s] [%s] [%s]\n' \
        "$USER" "$HOST" "${PWD/#$HOME/~}" \
        "$(TZ=UTC date '+%Y-%m-%d %H:%M:%S UTC')" \
        "$(get_ips "${INTERFACE:-}")")

    {
        printf '\n%s\n' "$header"
        printf '└─$ %s\n' "$TLOGGER_CMD"
        sed -r \
            -e 's/\x1B\[[0-9;]*[a-zA-Z]//g' \
            -e 's/\x1B\][^\a]*\a//g' \
            "$TLOGGER_TMP"
    } >> "$TLOGGER_LOG"

    {
        printf '\n%s\n' "$header"
        printf '└─$ %s\n' "$TLOGGER_CMD"
        sed -r \
            -e 's/\x1B\[[0-9;]*[a-zA-Z]//g' \
            -e 's/\x1B\][^\a]*\a//g' \
            "$TLOGGER_TMP"
    } >> "$SESSION_LOG"

    : > "$TLOGGER_TMP"
    unset TLOGGER_CMD
}

autoload -Uz add-zsh-hook
add-zsh-hook preexec tlogger_preexec
add-zsh-hook precmd tlogger_precmd

# ------------------------------------------------------------------------------
# HELP
# ------------------------------------------------------------------------------

help() {
    local file="$HOME/.zshrc"
    local query="${1:-all}"

    [[ -r "$file" ]] || {
        print -u2 -- "Cannot read $file"
        return 1
    }

    awk -v query="$query" '
        function slug(s) {
            s = tolower(s)
            gsub(/[^a-z0-9]+/, "-", s)
            sub(/^-/, "", s)
            sub(/-$/, "", s)
            return s
        }

        function show_entry(name, previous) {
            if (previous ~ /^[[:space:]]*#/) {
                sub(/^[[:space:]]*/, "", previous)
                print "    " previous
            }
            print "    " name
            print ""
        }

        /^# CUSTOM ZSH CONFIGURATION[[:space:]]*$/ {
            custom = 1
            next
        }

        !custom { next }

        /^# [A-Z][A-Z0-9 /&_-]*$/ {
            title = $0
            sub(/^# /, "", title)

            if (title == "CUSTOM ZSH CONFIGURATION") next

            section = slug(title)

            if (query == "all")
                printf "help %-23s # %s section\n", section, tolower(title)

            if (query == "functions" || query == section) {
                if (printed_section) print ""
                printf "=== %s ===\n", title
                printed_section = 1
            }

            previous = $0
            next
        }

        query == "all" {
            previous = $0
            next
        }

        query == "functions" || query == section {
            line = $0
            if (line ~ /^[[:space:]]*[a-zA-Z_][a-zA-Z0-9_-]*[[:space:]]*\(\)[[:space:]]*\{/) {
                name = line
                sub(/^[[:space:]]*/, "", name)
                sub(/[[:space:]]*\(\).*/, "", name)
                show_entry(name, previous)
            }
        }

        query == "aliases" || query == "alias" {
            line = $0
            if (line ~ /^[[:space:]]*alias[[:space:]]+[a-zA-Z0-9_-]+=/) {
                name = line
                sub(/^[[:space:]]*alias[[:space:]]+/, "", name)
                sub(/=.*/, "", name)
                show_entry(name, previous)
            }
        }

        { previous = $0 }

        END {
            if (!custom) {
                print "Custom section not found in ~/.zshrc" > "/dev/stderr"
                exit 1
            }

            if (query == "all") {
                print "help functions            # all functions from all sections"
                print "help alias                # all aliases"
            }
        }
    ' "$file" | {
        if [[ "$query" == "all" ]]; then
            print -- '# Help fn usage'
            print -- 'help                      # this help message'
            cat
        else
            cat
        fi
    }
}
```