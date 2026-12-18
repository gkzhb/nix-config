#!/usr/bin/env bash
# Check the service via loopback and Tailnet, or set DNS_PORT for a smoke run.
set -euo pipefail

zone=h.gkzhb.top
port=${DNS_PORT:-53}
for addr in 127.0.0.1 100.64.0.10; do
  for transport in +notcp +tcp; do
    query() { dig "@$addr" -p "$port" "$transport" +time=2 +tries=1 "$@"; }
    for entry in home:100.64.0.13 mido:100.64.0.15 zhb:100.64.0.16; do
      name=${entry%:*}
      expected=${entry#*:}
      for fqdn in "$name.$zone" "test.$name.$zone"; do
        answer=$(query "$fqdn" A +short)
        if [[ "$answer" != "$expected" ]]; then
          printf 'DNS %s %s: expected %s for %s, got %s\n' "$addr" "$transport" "$expected" "$fqdn" "$answer" >&2
          exit 1
        fi
      done
    done
    query "missing.$zone" A +noall +comments | grep 'status: NXDOMAIN' >/dev/null
    query example.com A +noall +comments | grep 'status: REFUSED' >/dev/null
  done
done
printf 'CoreDNS: home/mido/zhb records and wildcards passed on loopback and Tailnet (UDP/TCP); no recursion.\n'
