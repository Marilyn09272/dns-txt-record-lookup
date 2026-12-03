#!/usr/bin/env bash
# Tests for dns-txt-record-lookup. Runs with `bash test_dns_txt_record_lookup.sh`.
#
# These tests are network-free: they exercise the parsing and argument-handling
# paths directly, and stub out `dig` when the lookup wrapper is under test.

set -euo pipefail

# shellcheck source=dns_txt_record_lookup.sh
source "$(dirname "$0")/dns_txt_record_lookup.sh"

PASS=0
FAIL=0

assert_eq() {
  local expected=$1
  local actual=$2
  local label=${3:-}

  if [[ $expected == "$actual" ]]; then
    PASS=$((PASS + 1))
    printf 'ok %d - %s\n' "$((PASS + FAIL))" "$label"
  else
    FAIL=$((FAIL + 1))
    printf 'not ok %d - %s\n' "$((PASS + FAIL))" "$label"
    printf '  expected: %q\n' "$expected"
    printf '  actual:   %q\n' "$actual"
  fi
}

# --- unquote ---

assert_eq 'hello' "$(dns_txt_record_lookup_unquote '"hello"')" 'unquote simple record'
assert_eq 'v=spf1 -all' "$(dns_txt_record_lookup_unquote '"v=spf1 -all"')" 'unquote preserves spaces inside quotes'
assert_eq 'ab' "$(dns_txt_record_lookup_unquote '"a" "b"')" 'unquote joins adjacent chunks'
assert_eq '' "$(dns_txt_record_lookup_unquote '')" 'unquote empty input'
assert_eq 'plain' "$(dns_txt_record_lookup_unquote 'plain')" 'unquote text with no quotes passes through'
assert_eq 'a b' "$(dns_txt_record_lookup_unquote '"a b"')" 'unquote keeps internal space'

# --- parse ---

parse_out=$(dns_txt_record_lookup_parse '"one"
"two"
')
assert_eq $'one\ntwo' "$parse_out" 'parse two records'

parse_out=$(dns_txt_record_lookup_parse '')
assert_eq '' "$parse_out" 'parse empty output yields nothing'

parse_out=$(dns_txt_record_lookup_parse '

"only"
')
assert_eq 'only' "$parse_out" 'parse skips blank lines'

parse_out=$(dns_txt_record_lookup_parse '; comment
"real"
')
assert_eq 'real' "$parse_out" 'parse skips comment lines'

parse_out=$(dns_txt_record_lookup_parse '"v=DKIM1; k=rsa; p=abc"')
assert_eq 'v=DKIM1; k=rsa; p=abc' "$parse_out" 'parse keeps semicolons inside quotes'

# --- argument handling ---

if dns_txt_record_lookup >/dev/null 2>&1; then
  assert_eq 'should-fail' 'succeeded' 'no arguments is an error'
else
  assert_eq 'failed' 'failed' 'no arguments is an error'
fi

if dns_txt_record_lookup a b c >/dev/null 2>&1; then
  assert_eq 'should-fail' 'succeeded' 'too many arguments is an error'
else
  assert_eq 'failed' 'failed' 'too many arguments is an error'
fi

if dns_txt_record_lookup '' >/dev/null 2>&1; then
  assert_eq 'should-fail' 'succeeded' 'empty domain is an error'
else
  assert_eq 'failed' 'failed' 'empty domain is an error'
fi

# --- lookup path with a stubbed dig ---

# Create a temporary directory holding a fake `dig` so the lookup wrapper can
# be tested without touching the network. The stub echoes what we tell it to.
tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT

cat >"$tmpdir/dig" <<'STUB'
#!/usr/bin/env bash
# Emits a canned answer, or fails if DNS_TXT_STUB_FAIL is set.
if [[ ${DNS_TXT_STUB_FAIL:-0} == 1 ]]; then
  exit 9
fi
printf '%s\n' "$DNS_TXT_STUB_ANSWER"
STUB
chmod +x "$tmpdir/dig"

PATH="$tmpdir:$PATH"
export PATH

DNS_TXT_STUB_ANSWER='"alpha"' dns_txt_record_lookup example.invalid >/dev/null 2>&1 || true

lookup_out=$(DNS_TXT_STUB_ANSWER='"alpha"' dns_txt_record_lookup example.invalid)
assert_eq 'alpha' "$lookup_out" 'lookup returns parsed record'

lookup_out=$(DNS_TXT_STUB_ANSWER='"a" "b"' dns_txt_record_lookup example.invalid)
assert_eq 'ab' "$lookup_out" 'lookup joins split chunks'

lookup_out=$(DNS_TXT_STUB_ANSWER='' dns_txt_record_lookup example.invalid)
assert_eq '' "$lookup_out" 'lookup with empty answer yields nothing'

if DNS_TXT_STUB_FAIL=1 dns_txt_record_lookup example.invalid >/dev/null 2>&1; then
  assert_eq 'should-fail' 'succeeded' 'lookup propagates dig failure'
else
  assert_eq 'failed' 'failed' 'lookup propagates dig failure'
fi

count_out=$(DNS_TXT_STUB_ANSWER=$'"a"\n"b"' dns_txt_record_lookup_count example.invalid)
assert_eq '2' "$count_out" 'count counts records'

count_out=$(DNS_TXT_STUB_ANSWER='' dns_txt_record_lookup_count example.invalid)
assert_eq '0' "$count_out" 'count is zero for empty answer'

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
if ((FAIL > 0)); then
  exit 1
fi
exit 0
