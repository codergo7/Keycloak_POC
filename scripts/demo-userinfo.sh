#!/usr/bin/env bash
# Guided demo of the OpenID Connect UserInfo endpoint (doc/userinfo.md).
#
#   make demo-userinfo            press Enter to run each step and to show the next one
#   make demo-userinfo AUTO=1     run straight through
#
# Step 5 adds a protocol mapper to cli-client, step 6 changes alice's last name, step 7
# ends alice's sessions and step 9 turns on signed UserInfo responses. All of it is undone
# at the end (also on Ctrl-C), so the demo can be repeated.
set -uo pipefail

API="${API:-http://api.localhost:8080}"
KC="${KC:-http://keycloak.localhost:8080}"
AUTO="${AUTO:-0}"
OIDC="$KC/realms/demo/protocol/openid-connect"
USERINFO="$OIDC/userinfo"
MAPPER=support-tier-userinfo-only

if [[ -t 1 ]]; then
  B=$'\e[1m'; DIM=$'\e[2m'; R=$'\e[0m'
  RED=$'\e[31m'; GREEN=$'\e[32m'; YELLOW=$'\e[33m'; BLUE=$'\e[34m'; MAGENTA=$'\e[35m'; CYAN=$'\e[36m'
else
  B=; DIM=; R=; RED=; GREEN=; YELLOW=; BLUE=; MAGENTA=; CYAN=
fi

PASSED=0
FAILED=0
STEPS=0
step() {
  if (( STEPS > 0 )); then pause "press Enter for the next step"; fi
  STEPS=$((STEPS + 1))
  echo
  echo "${B}${CYAN}━━━ $1 ━━━${R}"
  shift
  for line in "$@"; do echo "  $line"; done
}
pause() {
  if [[ "$AUTO" != "1" && -t 0 ]]; then
    read -r -p "  ${DIM}${1:-press Enter to run}${R} " _
  fi
}
why() { echo "${MAGENTA}${B}Why:${R}${MAGENTA} $1${R}"; }
show_cmd() { echo "  ${YELLOW}\$ $1${R}"; }

# check OK DESCRIPTION: OK is 1 or 0
check() {
  if [[ "$1" == 1 ]]; then
    echo "  ${GREEN}✔${R} $2"; PASSED=$((PASSED + 1))
  else
    echo "  ${RED}✘ $2${R}"; FAILED=$((FAILED + 1))
  fi
}
color_code() {
  case "$1" in
    2*) echo "${GREEN}${B}$1${R}" ;;
    401) echo "${YELLOW}${B}$1${R}" ;;
    *) echo "${RED}${B}$1${R}" ;;
  esac
}

# login USER PASSWORD [SCOPE]: password grant with cli-client; sets CODE, BODY, TOKEN, ID_TOKEN
login() {
  local out
  out="$(curl -sS -w $'\n%{http_code}' -d client_id=cli-client -d client_secret=cli-secret \
    -d username="$1" -d password="$2" -d grant_type=password -d "scope=${3-openid}" \
    "$OIDC/token")"
  CODE="${out##*$'\n'}"; BODY="${out%$'\n'*}"
  TOKEN="$(jq -r '.access_token // empty' <<<"$BODY" 2>/dev/null)"
  ID_TOKEN="$(jq -r '.id_token // empty' <<<"$BODY" 2>/dev/null)"
}
# userinfo [TOKEN]: GET the UserInfo endpoint; sets CODE, BODY, CTYPE, WWW
userinfo() {
  local hdr; hdr="$(mktemp)"
  local args=(-sS -D "$hdr" -w $'\n%{http_code}')
  [[ -n "${1:-}" ]] && args+=(-H "Authorization: Bearer $1")
  local out; out="$(curl "${args[@]}" "$USERINFO")"
  CODE="${out##*$'\n'}"; BODY="${out%$'\n'*}"
  CTYPE="$(grep -i '^content-type:' "$hdr" | head -1 | cut -d' ' -f2- | tr -d '\r')"
  WWW="$(grep -i '^www-authenticate:' "$hdr" | head -1 | cut -d' ' -f2- | tr -d '\r')"
  rm -f "$hdr"
}
# call PATH: GET the API with TOKEN; prints the status code
call() { curl -s -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $TOKEN" "$API$1"; }
# payload JWT: print the decoded JWT payload as JSON
payload() { python3 -c 'import sys,base64;p=sys.argv[1].split(".")[1];print(base64.urlsafe_b64decode(p+"="*(-len(p)%4)).decode())' "$1"; }
header() { python3 -c 'import sys,base64;p=sys.argv[1].split(".")[0];print(base64.urlsafe_b64decode(p+"="*(-len(p)%4)).decode())' "$1"; }
box() { sed 's/^/  │ /'; }

admin_token() {
  curl -sS -d client_id=admin-cli -d username=admin -d password=admin -d grant_type=password \
    "$KC/realms/master/protocol/openid-connect/token" | jq -r '.access_token // empty'
}
# adm METHOD PATH [JSON]: admin REST call on realm demo with a fresh admin token
adm() {
  local at; at="$(admin_token)"
  curl -sS -X "$1" -H "Authorization: Bearer $at" -H 'Content-Type: application/json' \
    ${3:+-d "$3"} "$KC/admin/realms/demo$2"
}
cli_id() { adm GET "/clients?clientId=cli-client" | jq -r '.[0].id'; }
alice_id() { adm GET "/users?username=alice&exact=true" | jq -r '.[0].id'; }

set_alice_last_name() { adm PUT "/users/$(alice_id)" "{\"lastName\":\"$1\"}" >/dev/null; }
set_signed_userinfo() { # set_signed_userinfo RS256|""
  local id; id="$(cli_id)"
  adm GET "/clients/$id" | jq --arg a "$1" '.attributes["user.info.response.signature.alg"] = $a' \
    | { read -r -d '' json; adm PUT "/clients/$id" "$json" >/dev/null; }
}
remove_mapper() {
  local id mid; id="$(cli_id)"
  mid="$(adm GET "/clients/$id/protocol-mappers/models" | jq -r --arg n "$MAPPER" '.[] | select(.name == $n) | .id')"
  [[ -n "$mid" ]] && adm DELETE "/clients/$id/protocol-mappers/models/$mid" >/dev/null
  true
}
cleanup() {
  remove_mapper
  set_alice_last_name Engineer
  set_signed_userinfo ""
}

# ---------------------------------------------------------------------------
if [[ "$(curl -s -o /dev/null -w '%{http_code}' "$KC/realms/demo")" != 200 ]]; then
  echo "${RED}${B}Keycloak is not reachable at $KC. Run: make up${R}"
  exit 1
fi
trap cleanup EXIT
cleanup   # start clean, in case an earlier run was killed

echo "${B}OpenID Connect UserInfo${R}  ${DIM}realm demo · client cli-client · $USERINFO${R}"

# ---------------------------------------------------------------------------
step "1. Find the endpoint" \
  "$(why "A client learns the UserInfo URL from discovery, like the token and JWKS URLs.")"
show_cmd "curl $KC/realms/demo/.well-known/openid-configuration | jq '{userinfo_endpoint, …}'"
pause
DISC="$(curl -sS "$KC/realms/demo/.well-known/openid-configuration")"
jq -C '{userinfo_endpoint, userinfo_signing_alg_values_supported: (.userinfo_signing_alg_values_supported[:4] + ["…"])}' <<<"$DISC" | sed 's/^/  /'
check "$([[ "$(jq -r .userinfo_endpoint <<<"$DISC")" == "$USERINFO" ]] && echo 1 || echo 0)" \
  "discovery points to ${B}…/protocol/openid-connect/userinfo${R}"

# ---------------------------------------------------------------------------
step "2. alice asks who she is" \
  "$(why "UserInfo is an OAuth-protected resource: the access token is the key, and the answer is about its user.")"
show_cmd "curl -H \"Authorization: Bearer \$TOKEN\" $USERINFO"
pause
login alice alice "openid"
userinfo "$TOKEN"
echo "  → HTTP $(color_code "$CODE")  ${DIM}Content-Type: $CTYPE${R}"
jq -C . <<<"$BODY" | box
check "$([[ "$CODE" == 200 && "$(jq -r .preferred_username <<<"$BODY")" == alice ]] && echo 1 || echo 0)" \
  "200 with alice's profile, email, groups and roles"
check "$([[ "$(jq -r .sub <<<"$BODY")" == "$(payload "$ID_TOKEN" | jq -r .sub)" ]] && echo 1 || echo 0)" \
  "${B}sub${R} is the same as in the ID token (the client must check this)"

# ---------------------------------------------------------------------------
step "3. Token claims vs UserInfo claims" \
  "$(why "The token carries what an API needs to check it. UserInfo only answers: who is this user?")"
show_cmd "compare the keys of the access token with the keys of the UserInfo answer"
pause
TK="$(payload "$TOKEN" | jq -c 'keys')"; UK="$(jq -c 'keys' <<<"$BODY")"
ONLY_T="$(jq -rn --argjson t "$TK" --argjson u "$UK" '$t - $u | join(" ")')"
BOTH="$(jq -rn --argjson t "$TK" --argjson u "$UK" '[$t[] | select(. as $k | $u | index($k))] | join(" ")')"
ONLY_U="$(jq -rn --argjson t "$TK" --argjson u "$UK" '$u - $t | join(" ")')"
echo "  only in the token:  ${BLUE}${ONLY_T}${R}"
echo "  in both:            ${GREEN}${BOTH}${R}"
echo "  only in UserInfo:   ${MAGENTA}${ONLY_U:-(none)}${R}"
check "$([[ " $ONLY_T " == *" iss "* && " $ONLY_T " == *" aud "* && " $ONLY_T " == *" exp "* ]] && echo 1 || echo 0)" \
  "no ${B}iss aud exp${R} in UserInfo: it is not a token and nobody should validate it as one"

# ---------------------------------------------------------------------------
step "4. Three wrong requests: who answers?" \
  "$(why "UserInfo belongs to OpenID Connect: a plain OAuth token (no openid scope) is not enough.")"
show_cmd "token with scope=profile (no openid) → curl -H \"Authorization: Bearer \$TOKEN\" $USERINFO"
pause
login alice alice "profile"
userinfo "$TOKEN"
echo "  no openid scope → HTTP $(color_code "$CODE")  ${DIM}WWW-Authenticate: ${WWW:0:90}${R}"
check "$([[ "$CODE" == 403 ]] && echo 1 || echo 0)" "Keycloak refuses: ${B}insufficient_scope${R}"
userinfo ""
echo "  no token        → HTTP $(color_code "$CODE")  ${DIM}WWW-Authenticate: ${WWW:0:70}${R}"
check "$([[ "$CODE" == 401 && "$WWW" == *'realm="demo"'* ]] && echo 1 || echo 0)" \
  "401 from Keycloak: the gateway lets a request without a token through"
userinfo "not.a.jwt"
echo "  broken token    → HTTP $(color_code "$CODE")  ${DIM}${BODY:0:40}  (server: istio-envoy)${R}"
check "$([[ "$CODE" == 401 && "$BODY" == Jwt* ]] && echo 1 || echo 0)" \
  "401 from the ${B}gateway${R}: jwt_authn checks every Bearer token before Keycloak sees it"

# ---------------------------------------------------------------------------
step "5. A claim that only UserInfo returns" \
  "$(why "Each mapper chooses where its claim goes: ID token, access token, UserInfo. Extra profile data can stay out of every token.")"
show_cmd "add mapper '$MAPPER' to cli-client: support_tier=gold, userinfo.token.claim=true, access/id token=false"
pause
adm POST "/clients/$(cli_id)/protocol-mappers/models" "$(jq -nc --arg n "$MAPPER" '{
  name: $n, protocol: "openid-connect", protocolMapper: "oidc-hardcoded-claim-mapper",
  config: {"claim.name": "support_tier", "claim.value": "gold", "jsonType.label": "String",
           "userinfo.token.claim": "true", "access.token.claim": "false", "id.token.claim": "false"}}')" >/dev/null
login alice alice "openid"
userinfo "$TOKEN"
IN_T="$(payload "$TOKEN" | jq -r '.support_tier // "absent"')"; IN_U="$(jq -r '.support_tier // "absent"' <<<"$BODY")"
echo "  access token: support_tier=${B}$IN_T${R}    UserInfo: support_tier=${B}$IN_U${R}"
check "$([[ "$IN_T" == absent && "$IN_U" == gold ]] && echo 1 || echo 0)" "the claim is only in the UserInfo answer"
remove_mapper
echo "  ${DIM}mapper removed again${R}"

# ---------------------------------------------------------------------------
step "6. UserInfo reads the user now, the token is a snapshot" \
  "$(why "Claims in a token were copied at login. UserInfo looks the user up again on every call.")"
login alice alice "openid"; OLD_TOKEN="$TOKEN"
show_cmd "admin API: PUT /users/<alice> {\"lastName\":\"Architect\"}"
pause
set_alice_last_name Architect
userinfo "$OLD_TOKEN"
T_NAME="$(payload "$OLD_TOKEN" | jq -r .family_name)"; U_NAME="$(jq -r .family_name <<<"$BODY")"
echo "  same token, before the change: family_name=${B}$T_NAME${R}    UserInfo now: family_name=${B}$U_NAME${R}"
check "$([[ "$T_NAME" == Engineer && "$U_NAME" == Architect ]] && echo 1 || echo 0)" "UserInfo shows the new name, the token still has the old one"
set_alice_last_name Engineer
echo "  ${DIM}last name set back to Engineer${R}"

# ---------------------------------------------------------------------------
step "7. The session ends, the token doesn't" \
  "$(why "UserInfo needs a live Keycloak session. The sidecar only checks the signature and exp.")"
login alice alice "openid"
show_cmd "admin API: POST /users/<alice>/logout   (ends all her sessions)"
pause
adm POST "/users/$(alice_id)/logout" >/dev/null
userinfo "$TOKEN"
echo "  UserInfo  → HTTP $(color_code "$CODE")  ${DIM}WWW-Authenticate: ${WWW:0:100}${R}"
check "$([[ "$CODE" == 401 ]] && echo 1 || echo 0)" "Keycloak rejects the token: its session is gone"
A1="$(call /api/user)"
echo "  /api/user → HTTP $(color_code "$A1")  ${DIM}same token, checked by the Spring sidecar${R}"
check "$([[ "$A1" == 200 ]] && echo 1 || echo 0)" "the API still accepts it until exp: only an online check (UserInfo, introspection) sees the logout"

# ---------------------------------------------------------------------------
step "8. A token without a user" \
  "$(why "client_credentials tokens belong to the client. Keycloak answers for its service-account user.")"
show_cmd "curl -d grant_type=client_credentials -d scope=openid … ; curl -H \"Authorization: Bearer \$TOKEN\" $USERINFO"
pause
OUT="$(curl -sS -d client_id=cli-client -d client_secret=cli-secret -d grant_type=client_credentials -d scope=openid "$OIDC/token")"
userinfo "$(jq -r .access_token <<<"$OUT")"
echo "  → HTTP $(color_code "$CODE")  ${DIM}$(jq -c '{sub, preferred_username}' <<<"$BODY" 2>/dev/null || echo "${BODY:0:80}")${R}"
check "$([[ "$CODE" == 200 && "$(jq -r .preferred_username <<<"$BODY")" == service-account-cli-client ]] && echo 1 || echo 0)" \
  "the answer is about ${B}service-account-cli-client${R}, not a person"

# ---------------------------------------------------------------------------
step "9. A signed UserInfo answer" \
  "$(why "Plain JSON is trusted because it came over TLS from Keycloak. A signed answer can be passed on and checked later.")"
show_cmd "set cli-client attribute user.info.response.signature.alg=RS256, then call UserInfo again"
pause
set_signed_userinfo RS256
login alice alice "openid"
userinfo "$TOKEN"
KID="$(header "$BODY" 2>/dev/null | jq -r .kid 2>/dev/null)"
JWKS_KIDS="$(curl -sS "$OIDC/certs" | jq -r '.keys[].kid')"
echo "  → HTTP $(color_code "$CODE")  ${DIM}Content-Type: $CTYPE${R}"
echo "  ${DIM}${BODY:0:70}…${R}"
echo "  header: $(header "$BODY" 2>/dev/null | jq -c '{alg, kid}')"
echo "  payload: $(payload "$BODY" 2>/dev/null | jq -c '{iss, aud, sub, preferred_username}')"
check "$([[ "$CTYPE" == application/jwt* && -n "$KID" && "$JWKS_KIDS" == *"$KID"* ]] && echo 1 || echo 0)" \
  "a JWT signed with a key from the realm's JWKS, with ${B}iss${R} and ${B}aud${R}"
set_signed_userinfo ""
echo "  ${DIM}plain JSON answers again${R}"

# ---------------------------------------------------------------------------
pause "press Enter for the summary"
echo
if [[ "$FAILED" -eq 0 ]]; then
  echo "${GREEN}${B}All $PASSED checks behaved as expected.${R}"
else
  echo "${RED}${B}$FAILED of $((PASSED + FAILED)) checks did not behave as expected.${R}"
  exit 1
fi
