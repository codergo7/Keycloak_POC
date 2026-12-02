#!/usr/bin/env bash
# Guided demo of dynamic client registration (RFC 7591 / 7592) in the demo realm:
# an app registers itself, gets a token, and manages its own client.
#
#   make demo-dcr            press Enter to run each request and to show the next check
#   make demo-dcr AUTO=1     run straight through
#
# The script creates initial access tokens and one client, and deletes them again
# at the end (also on Ctrl-C), so the demo can be repeated.
# Background: doc/dynamic-client-registration.md
set -uo pipefail

API="${API:-http://api.localhost:8080}"
KC="${KC:-http://keycloak.localhost:8080}"
AUTO="${AUTO:-0}"
REG="$KC/realms/demo/clients-registrations/openid-connect"

if [[ -t 1 ]]; then
  B=$'\e[1m'; DIM=$'\e[2m'; R=$'\e[0m'
  RED=$'\e[31m'; GREEN=$'\e[32m'; YELLOW=$'\e[33m'; MAGENTA=$'\e[35m'; CYAN=$'\e[36m'
else
  B=; DIM=; R=; RED=; GREEN=; YELLOW=; MAGENTA=; CYAN=
fi

PASSED=0
FAILED=0

STEPS=0
step() {
  if (( STEPS > 0 )); then pause "press Enter for the next check"; fi
  STEPS=$((STEPS + 1))
  echo
  echo "${B}${CYAN}━━━ $1 ━━━${R}"
  shift
  for line in "$@"; do echo "  $line"; done
}

# pause [PROMPT]: wait for Enter (skipped with AUTO=1 or without a terminal)
pause() {
  if [[ "$AUTO" != "1" && -t 0 ]]; then
    read -r -p "  ${DIM}${1:-press Enter to run}${R} " _
  fi
}

why() { echo "${MAGENTA}${B}Why:${R}${MAGENTA} $1${R}"; }

show_cmd() { echo "  ${YELLOW}\$ $1${R}"; }

# run CURL_ARGS... ; sets CODE and BODY
run() {
  local out
  out="$(curl -sS -w $'\n%{http_code}' "$@")"
  CODE="${out##*$'\n'}"
  BODY="${out%$'\n'*}"
}

color_code() {
  case "$1" in
    2*) echo "${GREEN}${B}$1${R}" ;;
    401) echo "${YELLOW}${B}$1${R}" ;;
    *) echo "${RED}${B}$1${R}" ;;
  esac
}

# expect CODE WHY [TEXT]: TEXT, if given, must also appear in the response body
expect() {
  local expected="$1" why="$2" text="${3:-}"
  echo "  → HTTP $(color_code "$CODE")  ${DIM}${BODY:0:110}${R}"
  if [[ "$CODE" == "$expected" && ( -z "$text" || "$BODY" == *"$text"* ) ]]; then
    echo "  ${GREEN}✔ expected $expected${R}  $why"
    PASSED=$((PASSED + 1))
  else
    echo "  ${RED}✘ expected $expected${text:+ with \"$text\"}, got $CODE${R}  $why"
    FAILED=$((FAILED + 1))
  fi
}

# print selected claims of a JWT
claims() {
  python3 - "$1" <<'PY'
import base64, json, sys
p = sys.argv[1].split(".")[1]
c = json.loads(base64.urlsafe_b64decode(p + "=" * (-len(p) % 4)))
M, R = ("\033[35m", "\033[0m") if sys.stdout.isatty() else ("", "")
print(f"  token claims: {M}aud{R}={c.get('aud')}  {M}azp{R}={c.get('azp')}")
print(f"                {M}preferred_username{R}={c.get('preferred_username')}")
print(f"                {M}realm roles{R}={c.get('realm_access', {}).get('roles')}")
PY
}

# header JWT: print the JOSE header (alg, typ) and the typ claim
jwt_kind() {
  python3 - "$1" <<'PY'
import base64, json, sys
d = lambda s: json.loads(base64.urlsafe_b64decode(s + "=" * (-len(s) % 4)))
h, c = (d(x) for x in sys.argv[1].split(".")[:2])
M, R = ("\033[35m", "\033[0m") if sys.stdout.isatty() else ("", "")
print(f"  {M}alg{R}={h.get('alg')}  {M}typ{R}={c.get('typ')}  {M}iss{R}={c.get('iss')}")
PY
}

# ---------------------------------------------------------------------------
# Admin token (master realm) and cleanup of what this run creates.
# A master-realm admin token lives only 60 seconds, and the pauses make the demo
# longer than that, so admin_token fetches a fresh one each time it is needed.
admin_token() {
  curl -sS -d client_id=admin-cli -d username=admin -d password=admin -d grant_type=password \
    "$KC/realms/master/protocol/openid-connect/token" | jq -r '.access_token // empty' 2>/dev/null
}
if [[ -z "$(admin_token)" ]]; then
  echo "${RED}${B}Could not get an admin token from $KC. Is the POC running (make status)?${R}"
  exit 1
fi

IAT_IDS=()
CLIENT_UUID=
cleanup() {
  local id admin
  admin="$(admin_token)"
  for id in "${IAT_IDS[@]}"; do
    curl -sS -o /dev/null -X DELETE -H "Authorization: Bearer $admin" \
      "$KC/admin/realms/demo/clients-initial-access/$id"
  done
  if [[ -n "$CLIENT_UUID" ]]; then
    curl -sS -o /dev/null -X DELETE -H "Authorization: Bearer $admin" \
      "$KC/admin/realms/demo/clients/$CLIENT_UUID"
  fi
}
trap cleanup EXIT

# new_iat: create an initial access token (one use, 5 minutes); sets IAT.
# Stops the demo if it fails: every later step needs a valid IAT.
new_iat() {
  local out
  out="$(curl -sS -H "Authorization: Bearer $(admin_token)" -H 'Content-Type: application/json' \
    -d '{"expiration":300,"count":1}' "$KC/admin/realms/demo/clients-initial-access")"
  IAT="$(jq -r '.token // empty' <<<"$out" 2>/dev/null)"
  if [[ -z "$IAT" ]]; then
    echo "  ${RED}${B}Could not create an initial access token:${R} ${out:0:120}"
    exit 1
  fi
  IAT_IDS+=("$(jq -r .id <<<"$out")")
}

echo "${B}Dynamic client registration${R}  ${DIM}realm demo · $REG${R}"

# ---------------------------------------------------------------------------
step "1. Find the registration endpoint" \
  "$(why "A client finds the endpoint the same way it finds the token endpoint: discovery.")"
show_cmd "curl $KC/realms/demo/.well-known/openid-configuration | jq .registration_endpoint"
pause
run "$KC/realms/demo/.well-known/openid-configuration"
BODY="$(jq -r .registration_endpoint <<<"$BODY")"
expect 200 "discovery lists the registration endpoint" "$REG"

# ---------------------------------------------------------------------------
step "2. Register without any token (anonymous)" \
  "$(why "An open endpoint would let anyone create clients in the realm.")" \
  "Keycloak's default anonymous policy \"Trusted Hosts\" has no trusted hosts, so it refuses everyone."
show_cmd "curl -X POST -H 'Content-Type: application/json' -d '{\"client_name\":\"anon\",...}' $REG"
pause
run -H 'Content-Type: application/json' \
  -d '{"client_name":"anon","grant_types":["client_credentials"]}' "$REG"
expect 403 "anonymous registration is refused by the ${B}Trusted Hosts${R} policy" "Trusted Hosts"

# ---------------------------------------------------------------------------
step "3. An admin creates an initial access token" \
  "$(why "This is the trust step without a software statement: an admin hands out a token beforehand.")" \
  "Admin console: ${B}Clients → Initial access token → Create${R}. Here: one use, valid 5 minutes."
show_cmd "curl -X POST -H \"Authorization: Bearer \$ADMIN\" -d '{\"expiration\":300,\"count\":1}' $KC/admin/realms/demo/clients-initial-access"
pause
new_iat
jwt_kind "$IAT"
echo "  HS512: signed with the realm's HMAC key, not the RSA key in the JWKS. Istio cannot verify it,"
echo "  so the gateway skips jwt_authn on this one route (k8s/istio/ingress-client-registration.yaml)"
echo "  and Keycloak checks the token itself."

# ---------------------------------------------------------------------------
step "4. The app registers itself with that token" \
  "$(why "The app sends its own metadata; Keycloak creates the client and returns its credentials.")"
show_cmd "curl -X POST -H \"Authorization: Bearer \$IAT\" -d '{\"client_name\":\"partner-batch\",\"grant_types\":[\"client_credentials\"]}' $REG"
pause
run -H "Authorization: Bearer $IAT" -H 'Content-Type: application/json' \
  -d '{"client_name":"partner-batch","grant_types":["client_credentials"],"token_endpoint_auth_method":"client_secret_basic"}' "$REG"
REGISTERED="$BODY"
expect 201 "client created" "client_secret"
CLIENT_ID="$(jq -r .client_id <<<"$REGISTERED")"
CLIENT_SECRET="$(jq -r .client_secret <<<"$REGISTERED")"
RAT="$(jq -r .registration_access_token <<<"$REGISTERED")"
CLIENT_URI="$(jq -r .registration_client_uri <<<"$REGISTERED")"
CLIENT_UUID="$(curl -sS -H "Authorization: Bearer $(admin_token)" "$KC/admin/realms/demo/clients?clientId=$CLIENT_ID" | jq -r '.[0].id // empty')"
echo "  ${MAGENTA}client_id${R}                 $CLIENT_ID"
echo "  ${MAGENTA}client_secret${R}             ${CLIENT_SECRET:0:6}…"
echo "  ${MAGENTA}registration_access_token${R} ${RAT:0:16}…  (to manage this client later)"
echo "  ${MAGENTA}registration_client_uri${R}   $CLIENT_URI"

# ---------------------------------------------------------------------------
step "5. Use the same initial access token again" \
  "$(why "The token is a one-time ticket: count 1 means one client, then it is spent.")"
show_cmd "curl -X POST -H \"Authorization: Bearer \$IAT\" -d '{\"client_name\":\"second\",...}' $REG"
pause
run -H "Authorization: Bearer $IAT" -H 'Content-Type: application/json' \
  -d '{"client_name":"second","grant_types":["client_credentials"]}' "$REG"
expect 401 "the token has no uses left" "No remaining count"

# ---------------------------------------------------------------------------
step "6. Ask for the reports scope at registration" \
  "$(why "Registration policies limit what a new client may ask for, here which client scopes.")" \
  "The default policy \"Allowed Client Scopes\" only allows the realm's default scopes; reports is optional."
new_iat
show_cmd "curl -X POST -H \"Authorization: Bearer \$IAT2\" -d '{\"client_name\":\"greedy\",\"scope\":\"reports\",...}' $REG"
pause
run -H "Authorization: Bearer $IAT" -H 'Content-Type: application/json' \
  -d '{"client_name":"greedy","grant_types":["client_credentials"],"scope":"reports"}' "$REG"
expect 403 "refused by the ${B}Allowed Client Scopes${R} policy" "Allowed Client Scopes"

# ---------------------------------------------------------------------------
step "7. The new client gets a token and calls the API" \
  "$(why "Registered is not the same as authorized: the mesh still checks the roles.")"
show_cmd "curl -u \"\$CLIENT_ID:\$CLIENT_SECRET\" -d grant_type=client_credentials $KC/realms/demo/protocol/openid-connect/token"
pause
AT="$(curl -sS -u "$CLIENT_ID:$CLIENT_SECRET" -d grant_type=client_credentials \
  "$KC/realms/demo/protocol/openid-connect/token" | jq -r .access_token)"
if [[ -z "$AT" || "$AT" == null ]]; then
  echo "  ${RED}✘ no token for the new client${R}"; FAILED=$((FAILED + 1))
else
  claims "$AT"
  echo "  aud spring-api comes from the realm's default scope app-audience; no user, admin or developer role."
  show_cmd "curl -H \"Authorization: Bearer \$TOKEN\" $API/api/public"
  run -H "Authorization: Bearer $AT" "$API/api/public"
  expect 200 "valid token, right audience: gateway and sidecar let it through"
  show_cmd "curl -H \"Authorization: Bearer \$TOKEN\" $API/api/user"
  pause
  run -H "Authorization: Bearer $AT" "$API/api/user"
  expect 403 "the sidecar's rbac wants realm role ${B}user${R}; an admin has to grant it"
fi

# ---------------------------------------------------------------------------
step "8. The app manages its own client (RFC 7592)" \
  "$(why "No admin needed after registration: the registration access token covers read, update, delete.")"
show_cmd "curl -H \"Authorization: Bearer \$RAT\" $CLIENT_URI"
pause
run -H "Authorization: Bearer $RAT" "$CLIENT_URI"
expect 200 "read its own registration"
RAT="$(jq -r '.registration_access_token // empty' <<<"$BODY")"; RAT="${RAT:-$(jq -r .registration_access_token <<<"$REGISTERED")}"
show_cmd "curl -X PUT -H \"Authorization: Bearer \$RAT\" -d '{\"client_id\":\"…\",\"client_name\":\"partner-batch v2\",...}' $CLIENT_URI"
run -X PUT -H "Authorization: Bearer $RAT" -H 'Content-Type: application/json' \
  -d "{\"client_id\":\"$CLIENT_ID\",\"client_name\":\"partner-batch v2\",\"grant_types\":[\"client_credentials\"]}" "$CLIENT_URI"
expect 200 "renamed" "partner-batch v2"
NEW_RAT="$(jq -r '.registration_access_token // empty' <<<"$BODY" 2>/dev/null)"; RAT="${NEW_RAT:-$RAT}"
echo "  ${DIM}Each update returns a new registration access token and the old one stops working; the app keeps the latest.${R}"
show_cmd "curl -X DELETE -H \"Authorization: Bearer \$RAT\" $CLIENT_URI"
pause
run -X DELETE -H "Authorization: Bearer $RAT" "$CLIENT_URI"
expect 204 "the app removed its own client"
[[ "$CODE" == 204 ]] && CLIENT_UUID=

# ---------------------------------------------------------------------------
step "9. Register with a software statement" \
  "$(why "A software statement is a JWT signed by a party the server trusts, instead of an admin's token.")" \
  "We send a placeholder value: the question is whether Keycloak knows the field at all."
new_iat
show_cmd "curl -X POST -H \"Authorization: Bearer \$IAT3\" -d '{\"client_name\":\"ssa\",\"software_statement\":\"eyJ…\",...}' $REG"
pause
run -H "Authorization: Bearer $IAT" -H 'Content-Type: application/json' \
  -d '{"client_name":"ssa","grant_types":["client_credentials"],"software_statement":"eyJhbGciOiJSUzI1NiJ9.e30.c2ln"}' "$REG"
expect 400 "Keycloak does not support software statements: it rejects the field" "software_statement"
echo "  Verifying a software statement needs something in front of Keycloak; see doc/dynamic-client-registration.md."

# ---------------------------------------------------------------------------
pause "press Enter for the summary"
echo
echo "${DIM}Initial access tokens and the test client are deleted on exit, so the demo can be repeated.${R}"
echo
if [[ "$FAILED" -eq 0 ]]; then
  echo "${GREEN}${B}All $PASSED checks behaved as expected.${R}"
else
  echo "${RED}${B}$FAILED of $((PASSED + FAILED)) checks did not behave as expected.${R}"
  exit 1
fi
