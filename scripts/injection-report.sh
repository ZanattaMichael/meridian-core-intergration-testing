#!/usr/bin/env bash
# A case report on whether Meridian passed a hostile value to an endpoint
# command safely, for verify.endpoints:
#
#   command: [../../scripts/injection-report.sh, "${{ data.hostile }}"]
#
# with data.hostile = $E2E_INJECTION below. Each of its parts would run
# `touch /tmp/meridian-pwned` if a shell read the value. Cases:
#   one-argument    the value arrived as exactly one argument
#   payload-intact  it arrived byte for byte, nothing expanded or stripped
#   no-command-ran  /tmp/meridian-pwned does not exist
set -u
marker=/tmp/meridian-pwned
# shellcheck disable=SC2016 # the payload must stay literal
expected='x; touch /tmp/meridian-pwned && $(touch /tmp/meridian-pwned) `touch /tmp/meridian-pwned` | touch /tmp/meridian-pwned'
case_json() { printf '{"id":"%s","status":"%s","message":"%s"}' "$1" "$2" "$3"; }
if [ "$#" -eq 1 ]; then one=$(case_json one-argument pass "1 argument")
else one=$(case_json one-argument fail "$# arguments"); fi
if [ "${1-}" = "$expected" ]; then intact=$(case_json payload-intact pass "${#1} bytes, as written")
else intact=$(case_json payload-intact fail "the value changed on the way"); fi
if [ -e "$marker" ]; then ran=$(case_json no-command-ran fail "$marker exists: a shell ran the value")
else ran=$(case_json no-command-ran pass "$marker does not exist"); fi
printf '{"schema":"meridian-probe/v1","service":{"name":"injection-check"},"cases":[%s,%s,%s]}\n' "$one" "$intact" "$ran"
