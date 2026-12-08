#!/bin/sh
# Refuse production changes outside the allowed window.
# usage: check-window.sh <tier>
#   Tier 1: only 02:00-04:00 (Africa/Addis_Ababa). Any tier: not on a blackout date.
# env: BLACKOUT_DATES   comma list of MM-DD or YYYY-MM-DD (salary days, month-end, holiday eves)
#      EMERGENCY_APPROVER  set (with the approver's name) to bypass; it is printed to the job log
set -eu
TIER=${1:?tier}
export TZ=${WINDOW_TZ:-Africa/Addis_Ababa}
HOUR=$(date +%H | sed 's/^0//'); [ -n "$HOUR" ] || HOUR=0
FULL=$(date +%Y-%m-%d); MD=$(date +%m-%d)

PROBLEM=""
for d in $(printf '%s' "${BLACKOUT_DATES:-}" | tr ',' ' '); do
  if [ "$d" = "$FULL" ] || [ "$d" = "$MD" ]; then PROBLEM="today ($FULL) is a blackout date"; fi
done
if [ -z "$PROBLEM" ] && [ "$TIER" = "1" ] && { [ "$HOUR" -lt 2 ] || [ "$HOUR" -ge 4 ]; }; then
  PROBLEM="Tier 1 services deploy only 02:00-04:00 $TZ (now $(date +%H:%M))"
fi

if [ -n "$PROBLEM" ]; then
  if [ -n "${EMERGENCY_APPROVER:-}" ]; then
    echo "EMERGENCY CHANGE approved by $EMERGENCY_APPROVER. Reason it would be blocked: $PROBLEM"
    exit 0
  fi
  echo "BLOCKED: $PROBLEM. For an emergency change set EMERGENCY_APPROVER when running the job." >&2
  exit 1
fi
echo "Window check passed (tier $TIER, $FULL $(date +%H:%M) $TZ)"
