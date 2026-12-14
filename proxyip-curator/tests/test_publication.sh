#!/usr/bin/env bash
# Gist publication only: no real client, servers, credentials, or probes.
set -euo pipefail
cd "$(dirname "$0")/.."
source ./lib.sh
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
GIST_ID=fixture GIST_FILENAME=records.json GIST_TOKEN=synthetic MAX_KEEP=2
log() { printf '%s\n' "$*" >>"$WORK/test.log"; }
sleep() { :; }
curl() {
  local method='' out='' payload='' status=200
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -X) method=$2; shift 2 ;;
      -o) out=$2; shift 2 ;;
      --data-binary) payload=${2#@}; shift 2 ;;
      *) shift ;;
    esac
  done
  printf '%s\n' "$method" >> "$WORK/calls"
  case "$method" in
    PATCH)
      jq -er --arg name "$GIST_FILENAME" '.files[$name].content | fromjson' "$payload" > "$WORK/sent.json" || return 1
      case "$mode" in
        transport) return 28 ;;
        http) status=403 ;;
        redirect) status=302 ;;
        message) echo '{"message":"not accepted"}' > "$out"; printf 200; return ;;
        malformed) echo '{"id":"fixture"' > "$out"; printf 200; return ;;
        wrongfile) echo '{"id":"fixture","updated_at":"date","files":{"other":{}}}' > "$out"; printf 200; return ;;
      esac
      echo '{"id":"fixture","updated_at":"2026-01-01","files":{"records.json":{}}}' > "$out"
      ;;
    GET)
      case "$mode" in
        readfailure) return 22 ;;
        different) echo '[{"n":8},{"n":2}]' > "$WORK/sent.json" ;;
        shorter) echo '[{"n":1}]' > "$WORK/sent.json" ;;
        truncated) printf '%s' '{"id":"fixture","files":{"records.json":{"truncated":true,"content":"[{\"n\":1},{\"n\":2}]"}}}' > "$out"; printf 200; return ;;
        missing) echo '{"id":"fixture","files":{}}' > "$out"; printf 200; return ;;
        malformedread) echo 'not json' > "$WORK/sent.json" ;;
      esac
      jq -n --rawfile c "$WORK/sent.json" '{id:"fixture",files:{"records.json":{content:$c}}}' > "$out"
      ;;
    *) return 2 ;;
  esac
  printf '%s' "$status"
}
declare -F publish_verified_gist >/dev/null || { echo 'missing verified publication' >&2; exit 1; }
printf '[{"n":1},{"n":2},{"n":3}]\n' > "$WORK/input.json"
for mode in transport http redirect message malformed wrongfile readfailure different shorter truncated missing malformedread; do
  : > "$WORK/calls"
  if publish_verified_gist "$WORK/input.json"; then echo "unexpected success: $mode" >&2; exit 1; fi
  [ "$(grep -c '^PATCH$' "$WORK/calls")" = 1 ]
done
mode=ok
for MAX_KEEP in 1 2 3 10; do
  : > "$WORK/calls"
  publish_verified_gist "$WORK/input.json"
  jq -e --argjson max "$MAX_KEEP" '.==[{"n":1},{"n":2},{"n":3}][:$max]' "$WORK/sent.json" >/dev/null
  [ "$(cat "$WORK/calls")" = $'PATCH\nGET' ]
done
for MAX_KEEP in 0 -2 'bad'; do
  : > "$WORK/calls"
  if publish_verified_gist "$WORK/input.json"; then echo "accepted invalid limit" >&2; exit 1; fi
  [ ! -s "$WORK/calls" ]
done
echo 'OK: 12 failed publications, 4 truncation boundaries and 3 invalid limits'
