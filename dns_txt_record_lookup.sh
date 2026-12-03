#!/usr/bin/env bash
# dns-txt-record-lookup: query and parse DNS TXT records for a domain.
#
# The library shells out to `dig` and normalises the answer into one record
# per line. `dig` is chosen over a pure-bash DNS client because bash cannot
# speak the DNS wire protocol without a helper binary, and `dig` is the only
# resolver tool that is essentially universal on the systems this runs on.
#
# The trade-off: we depend on `dig` being on PATH. If it is missing we fail
# loudly at call time rather than silently returning no records.

set -euo pipefail

# dns_txt_record_lookup_has_dig
# Returns 0 if `dig` is available, 1 otherwise. Kept separate from the lookup
# so callers can distinguish "no records" from "no resolver".
dns_txt_record_lookup_has_dig() {
  command -v dig >/dev/null 2>&1
}

# dns_txt_record_lookup <domain> [record_type]
#
# Prints one TXT record per line. Each line is the raw, unquoted text of the
# record with the surrounding double quotes removed and internal escape
# sequences collapsed. Records that span multiple quoted chunks (dig prints
# them as "a" "b" on one line) are joined with no separator, matching the
# RFC 1035 convention that adjacent character-strings are concatenated.
#
# Exits 0 when dig succeeded, even if the record set is empty (an empty
# answer is a legitimate answer, e.g. the domain has no TXT records).
# Exits 1 when dig is unavailable or the query itself failed.
dns_txt_record_lookup() {
  if [[ $# -lt 1 || $# -gt 2 ]]; then
    printf 'usage: dns_txt_record_lookup <domain> [record_type]\n' >&2
    return 2
  fi

  local domain=$1
  local record_type=${2:-TXT}

  if [[ -z $domain ]]; then
    printf 'dns_txt_record_lookup: domain must not be empty\n' >&2
    return 2
  fi

  if ! dns_txt_record_lookup_has_dig; then
    printf 'dns_txt_record_lookup: dig not found on PATH\n' >&2
    return 1
  fi

  # +short gives us the answer section only. We ask for the record type
  # explicitly so callers can probe CNAMEs or MX records through the same
  # parsing path when they want to.
  local raw
  if ! raw=$(dig +short "$record_type" "$domain" 2>/dev/null); then
    printf 'dns_txt_record_lookup: dig failed for %s\n' "$domain" >&2
    return 1
  fi

  dns_txt_record_lookup_parse "$raw"
}

# dns_txt_record_lookup_parse <dig_output>
#
# Takes the raw multi-line output of `dig +short` and prints one normalised
# record per line. This is a separate function so it can be unit-tested
# without a network or a live resolver.
#
# dig wraps TXT records in double quotes and may split a single logical
# record across several quoted chunks. We strip every quote and concatenate
# the chunks, which is what a DNS client would hand to the application.
dns_txt_record_lookup_parse() {
  local input=${1-}
  local line
  local cleaned

  # Read line by line. `while read` with a here-string is the standard-library
  # way to avoid subshell scoping problems; the here-string keeps the loop in
  # the current shell so `cleaned` survives.
  while IFS= read -r line; do
    # Drop blank lines and comments dig sometimes emits.
    [[ -z $line ]] && continue
    case $line in
      \;*) continue ;;
    esac

    cleaned=$(dns_txt_record_lookup_unquote "$line")
    [[ -z $cleaned ]] && continue
    printf '%s\n' "$cleaned"
  done <<<"$input"
}

# dns_txt_record_lookup_unquote <line>
#
# Removes the double quotes dig uses around TXT chunks and joins the chunks.
# We do not attempt to interpret backslash escapes beyond stripping the
# quoting, because dig already emits the record bytes; re-escaping would
# corrupt values that legitimately contain backslashes.
dns_txt_record_lookup_unquote() {
  local line=$1
  local out=''
  local in_quote=0
  local i ch

  for ((i = 0; i < ${#line}; i++)); do
    ch=${line:i:1}
    if [[ $ch == '"' ]]; then
      # Toggle quoting state instead of deleting the character, so we can
      # concatenate adjacent chunks rather than inserting separators.
      if ((in_quote)); then
        in_quote=0
      else
        in_quote=1
      fi
      continue
    fi
    if ((in_quote)); then
      out+=$ch
    else
      # Text outside quotes is whitespace between chunks; ignore it.
      case $ch in
        ' '|$'\t') ;;
        *) out+=$ch ;;
      esac
    fi
  done

  printf '%s' "$out"
}

# dns_txt_record_lookup_count <domain> [record_type]
#
# Convenience wrapper that prints the number of records. Useful for callers
# that only care whether a record exists.
dns_txt_record_lookup_count() {
  local out
  out=$(dns_txt_record_lookup "$@") || return 1
  if [[ -z $out ]]; then
    printf '0\n'
  else
    printf '%s\n' "$out" | wc -l | tr -d ' '
  fi
}

# Allow direct execution for a quick manual check.
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  if [[ $# -lt 1 ]]; then
    printf 'usage: %s <domain> [record_type]\n' "$0" >&2
    exit 2
  fi
  dns_txt_record_lookup "$@"
fi
