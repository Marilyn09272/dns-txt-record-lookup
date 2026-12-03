# dns-txt-record-lookup

Query and parse DNS TXT records for a domain using `dig`.

```bash
source ./dns_txt_record_lookup.sh

# Print one TXT record per line.
dns_txt_record_lookup example.invalid

# Count how many TXT records a domain publishes.
dns_txt_record_lookup_count example.invalid
```

The exported functions are:

- `dns_txt_record_lookup <domain> [record_type]` — print one normalised TXT
  record per line. The optional second argument defaults to `TXT` and lets the
  same parsing path read other record types that `dig +short` can emit.
- `dns_txt_record_lookup_count <domain> [record_type]` — print the number of
  records, or `0` for an empty answer.
- `dns_txt_record_lookup_parse <dig_output>` — parse the raw output of
  `dig +short`. Exposed so callers can feed in output they already captured.
- `dns_txt_record_lookup_unquote <line>` — strip the quoting from a single
  `dig` line and join adjacent chunks.
- `dns_txt_record_lookup_has_dig` — return success if `dig` is on `PATH`.

## Why this exists

TXT records are the one DNS type that carries application data: SPF, DKIM,
DMARC, domain-verification tokens. `dig` prints them quoted and sometimes
split across several quoted chunks on one line, so a naive `dig +short TXT`
followed by `cut` or `sed` mangles values that contain spaces or semicolons.
This library normalises the output into one record per line with the quoting
removed and adjacent chunks concatenated, which is what a DNS client would
hand to the application.

The trade-off: we shell out to `dig` rather than implementing a DNS client.
Bash cannot speak the DNS wire protocol without a helper binary, and `dig` is
essentially universal. If `dig` is missing, `dns_txt_record_lookup` fails
loudly rather than silently reporting no records — those two cases are very
different and a caller needs to tell them apart.

## The awkward edge

An empty answer is a legitimate answer. A domain with no TXT records exits
`0` and prints nothing, while a failed query exits `1`. Callers that only
want to know whether a record exists should use `dns_txt_record_lookup_count`,
which returns `0` for the empty case.

Records that span multiple quoted chunks are joined with no separator, per
RFC 1035, where adjacent character-strings in a TXT record are concatenated.
Backslash escapes are not re-interpreted: `dig` already emits the record
bytes, and re-escaping would corrupt values that legitimately contain
backslashes.
