#!/bin/sh
# Wait for a health endpoint to be UP, then optionally keep watching it.
# usage: smoke-test.sh <health-url>
# env: WAIT_TIMEOUT=300  seconds to wait for NEED_OK consecutive good checks
#      NEED_OK=3  INTERVAL=10
#      WATCH_SECONDS=0  keep watching after healthy; fail on 3 failures in a row
#      CURL_OPTS=""  e.g. "--cacert /path/ca.crt"
set -eu
URL=${1:?health url}
WAIT_TIMEOUT=${WAIT_TIMEOUT:-300}; NEED_OK=${NEED_OK:-3}; INTERVAL=${INTERVAL:-10}
WATCH_SECONDS=${WATCH_SECONDS:-0}; CURL_OPTS=${CURL_OPTS:-}

check() {
  body=$(curl -fsS --max-time 5 $CURL_OPTS "$URL" 2>/dev/null) || return 1
  case "$body" in
    *'"status"'*) printf '%s' "$body" | grep -Eq '"status"[[:space:]]*:[[:space:]]*"UP"' ;;
    *) return 0 ;;
  esac
}

start=$(date +%s); ok=0
echo "Waiting for $URL (need $NEED_OK good checks within ${WAIT_TIMEOUT}s)"
while [ $(( $(date +%s) - start)) -lt "$WAIT_TIMEOUT" ]; do
  if check; then ok=$((ok + 1)); else ok=0; fi
  [ "$ok" -ge "$NEED_OK" ] && break
  sleep "$INTERVAL"
done
[ "$ok" -ge "$NEED_OK" ] || { echo "FAILED: $URL not healthy within ${WAIT_TIMEOUT}s" >&2; exit 1; }
echo "Healthy."

if [ "$WATCH_SECONDS" -gt 0 ]; then
  echo "Watching for ${WATCH_SECONDS}s"
  start=$(date +%s); bad=0
  while [ $(($(date +%s) - start)) -lt "$WATCH_SECONDS" ]; do
    if check; then bad=0; else bad=$((bad + 1)); echo "check failed ($bad in a row)"; fi
    [ "$bad" -ge 3 ] && { echo "FAILED: 3 failed checks in a row. Roll back." >&2; exit 1; }
    sleep "$INTERVAL"
  done
  echo "Stayed healthy for ${WATCH_SECONDS}s"
fi
