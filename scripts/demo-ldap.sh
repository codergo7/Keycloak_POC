#!/usr/bin/env bash
# Guided demo of LDAP user federation (doc/ldap-federation.md). Run `make ldap` first.
#
#   make demo-ldap            press Enter to run each step and to show the next one
#   make demo-ldap AUTO=1     run straight through
#
# Two directories: corp, OUTSIDE the cluster (Docker container corp-ldap), and team,
# INSIDE it (namespace directory, with an Istio sidecar). Step 8 adds dave to an LDAP
# group and step 9 pauses the corp container; both are undone at the end (also on
# Ctrl-C), so the demo can be repeated.
set -uo pipefail

API="${API:-http://api.localhost:8080}"
KC="${KC:-http://keycloak.localhost:8080}"
AUTO="${AUTO:-0}"
CORP=corp-ldap
CORP_BASE=dc=corp,dc=example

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

# login USER PASSWORD [SCOPE]: password grant with cli-client; sets CODE, TOKEN, BODY
login() {
  local out
  out="$(curl -sS -w $'\n%{http_code}' -d client_id=cli-client -d client_secret=cli-secret \
    -d username="$1" -d password="$2" -d grant_type=password \
    -d "scope=openid profile email groups app-audience${3:+ $3}" \
    "$KC/realms/demo/protocol/openid-connect/token")"
  CODE="${out##*$'\n'}"; BODY="${out%$'\n'*}"
  TOKEN="$(jq -r '.access_token // empty' <<<"$BODY" 2>/dev/null)"
}
# call PATH: GET the API with TOKEN; prints the status code
call() { curl -s -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $TOKEN" "$API$1"; }

# claims: print the claims of TOKEN that come from LDAP
claims() {
  python3 - "$TOKEN" <<'PY'
import base64, json, sys
p = sys.argv[1].split(".")[1]
c = json.loads(base64.urlsafe_b64decode(p + "=" * (-len(p) % 4)))
M, R = ("\033[35m", "\033[0m") if sys.stdout.isatty() else ("", "")
roles = [r for r in c.get("realm_access", {}).get("roles", []) if r in ("user", "developer", "admin")]
print(f"  token: {M}preferred_username{R}={c.get('preferred_username')}  {M}email{R}={c.get('email')}")
print(f"         {M}groups{R}={c.get('groups', [])}  {M}realm roles{R}={roles}")
PY
}
has_role() { python3 -c 'import sys,base64,json;p=sys.argv[1].split(".")[1];c=json.loads(base64.urlsafe_b64decode(p+"="*(-len(p)%4)));print(1 if sys.argv[2] in c.get("realm_access",{}).get("roles",[]) else 0)' "$TOKEN" "$1"; }

admin_token() {
  curl -sS -d client_id=admin-cli -d username=admin -d password=admin -d grant_type=password \
    "$KC/realms/master/protocol/openid-connect/token" | jq -r '.access_token // empty'
}
# ldap_corp ARGS...: ldapsearch in the corp container
ldap_corp() { docker exec "$CORP" ldapsearch -x -LLL -H ldap://localhost "$@" 2>&1; }

modify_dave() { # modify_dave add|delete
  docker exec -i "$CORP" ldapmodify -x -H ldap://localhost -D "cn=admin,$CORP_BASE" -w admin >/dev/null 2>&1 <<EOF
dn: cn=engineering,ou=groups,$CORP_BASE
changetype: modify
$1: member
member: uid=dave,ou=people,$CORP_BASE
EOF
}
cleanup() {
  docker unpause "$CORP" >/dev/null 2>&1 || true
  modify_dave delete
}

# ---------------------------------------------------------------------------
if [[ "$(docker inspect -f '{{.State.Status}}' "$CORP" 2>/dev/null)" != running ]] \
   || ! kubectl -n directory get deploy/team-ldap >/dev/null 2>&1; then
  echo "${RED}${B}The LDAP lab is not running. Run: make ldap${R}"
  exit 1
fi
trap cleanup EXIT
CORP_IP="$(docker inspect -f '{{(index .NetworkSettings.Networks "kind").IPAddress}}' "$CORP")"

echo "${B}LDAP user federation${R}  ${DIM}realm demo · corp-ldap (outside, $CORP_IP) · team-ldap (inside, namespace directory)${R}"

# ---------------------------------------------------------------------------
step "1. What Keycloak may read in LDAP" \
  "$(why "Keycloak reads the directory with its own bind account, which can see users and groups but no passwords.")"
show_cmd "ldapsearch -x -D cn=keycloak,ou=services,$CORP_BASE -w keycloak -b ou=people,$CORP_BASE '(uid=carol)' '*'"
pause
OUT="$(ldap_corp -D "cn=keycloak,ou=services,$CORP_BASE" -w keycloak -b "ou=people,$CORP_BASE" '(uid=carol)' '*')"
echo "${BLUE}${OUT}${R}" | sed 's/^/  │ /'
check "$([[ "$OUT" == *"uid: carol"* && "$OUT" != *userPassword* ]] && echo 1 || echo 0)" \
  "carol's entry is readable, her ${B}userPassword${R} is not"

# ---------------------------------------------------------------------------
step "2. The same search without logging in" \
  "$(why "An LDAP server that answers anonymous searches leaks the whole company's names and emails.")"
show_cmd "ldapsearch -x -b $CORP_BASE '(uid=*)'"
pause
OUT="$(ldap_corp -b "$CORP_BASE" '(uid=*)' uid)"
echo "  → ${OUT}"
check "$([[ "$OUT" == *"No such object"* ]] && echo 1 || echo 0)" "anonymous users see nothing (the ACL in ldap/entrypoint.sh)"

# ---------------------------------------------------------------------------
step "3. carol logs in: a user who exists only in LDAP" \
  "$(why "The token looks like any other token, so the mesh needs no change for LDAP users.")"
N_LOG="$(docker logs "$CORP" 2>&1 | wc -l)"
show_cmd "curl -d grant_type=password -d username=carol -d password=carol … $KC/realms/demo/protocol/openid-connect/token"
pause
login carol carol
N_LOG2="$(docker logs "$CORP" 2>&1 | wc -l)"
echo "  → HTTP $(color_code "$CODE")"
claims
echo "  ${DIM}LDAP group engineering → Keycloak group /engineering → realm role developer; role user from the hardcoded role mapper${R}"
check "$([[ "$CODE" == 200 && "$(has_role developer)" == 1 ]] && echo 1 || echo 0)" "token with ${B}developer${R}, from her LDAP group"
C1="$(call /api/user)"; C2="$(call /api/admin)"
echo "  /api/user → $(color_code "$C1")   /api/admin → $(color_code "$C2")"
check "$([[ "$C1" == 200 && "$C2" == 403 ]] && echo 1 || echo 0)" "Istio enforces her LDAP-based roles like any others"
login carol wrong
echo "  wrong password → HTTP $(color_code "$CODE")  ${DIM}${BODY:0:80}${R}"
check "$([[ "$CODE" == 400 && "$BODY" == *invalid_grant* ]] && echo 1 || echo 0)" "LDAP refused the bind as carol, so Keycloak answers ${B}invalid_grant${R}"

# ---------------------------------------------------------------------------
step "4. What LDAP saw during that login" \
  "$(why "Keycloak never reads a password: it asks LDAP to bind as the user, and LDAP says yes or no.")"
show_cmd "docker logs corp-ldap | grep -E 'BIND|SRCH'"
pause
docker logs "$CORP" 2>&1 | head -n "$N_LOG2" | tail -n +"$((N_LOG + 1))" | grep -E ' BIND dn=.*method| SRCH base' \
  | sed -E 's/^[^ ]+ [^ ]+ //; s/ method=128//; s/ scope=1 deref=3//' | cut -c 1-130 \
  | sed -E "s/(BIND dn=\"uid=carol[^\"]*\")/${B}\1${R}/" | sed 's/^/  │ /'
SAW="$(docker logs "$CORP" 2>&1 | head -n "$N_LOG2" | tail -n +"$((N_LOG + 1))")"
echo "  ${DIM}bind as keycloak → find carol → bind as carol (the password check) → bind as keycloak → find her groups${R}"
check "$([[ "$SAW" == *'BIND dn="uid=carol,ou=people,dc=corp,dc=example"'* ]] && echo 1 || echo 0)" \
  "the password was checked by a bind as ${B}uid=carol${R}"

# ---------------------------------------------------------------------------
step "5. Keycloak's copy of carol" \
  "$(why "With import on, Keycloak keeps a linked copy (for sessions, roles, audit) but no password.")"
show_cmd "curl -H \"Authorization: Bearer \$ADMIN\" $KC/admin/realms/demo/users?username=carol"
pause
AT="$(admin_token)"
U="$(curl -sS -H "Authorization: Bearer $AT" "$KC/admin/realms/demo/users?username=carol&exact=true" | jq '.[0]')"
CORP_ID="$(curl -sS -H "Authorization: Bearer $AT" "$KC/admin/realms/demo/components?name=corp-ldap" | jq -r '.[0].id')"
UID_="$(jq -r .id <<<"$U")"
CRED="$(curl -sS -H "Authorization: Bearer $AT" "$KC/admin/realms/demo/users/$UID_/credentials" | jq -c '.[0] | {type, federationLink}')"
jq -C '{username, federationLink, LDAP_ENTRY_DN: .attributes.LDAP_ENTRY_DN[0]}' <<<"$U" | sed 's/^/  /'
echo "  her password credential: $CRED"
check "$([[ "$(jq -r .federationLink <<<"$U")" == "$CORP_ID" && "$(jq -r .federationLink <<<"$CRED")" == "$CORP_ID" ]] && echo 1 || echo 0)" \
  "user and password are linked to provider ${B}corp-ldap${R}: the password stays in LDAP"

# ---------------------------------------------------------------------------
step "6. The directory inside the cluster" \
  "$(why "A second provider adds a second source of users; Keycloak asks them in priority order.")"
show_cmd "make decode TOKEN=\$(./scripts/get-token.sh erin erin)   # and frank"
pause
login erin erin; claims
check "$([[ "$CODE" == 200 && "$(has_role developer)" == 1 ]] && echo 1 || echo 0)" "erin (team-ldap, group engineering) gets ${B}developer${R}"
login frank frank; claims
F1="$(call /api/user)"
echo "  frank: /api/user → $(color_code "$F1")"
check "$([[ "$(has_role developer)" == 0 && "$F1" == 200 ]] && echo 1 || echo 0)" "frank (no group) gets only ${B}user${R}, which every federated user gets"

# ---------------------------------------------------------------------------
step "7. Who may connect to which directory" \
  "$(why "Inside the mesh, Istio decides who may connect. Outside it, only the LDAP server and the network can.")"
show_cmd "kubectl -n spring-api exec deploy/spring-app -c app -- curl ldap://team-ldap.directory.svc.cluster.local:389/…"
pause
T_OUT="$(kubectl -n spring-api exec deploy/spring-app -c app -- curl -sS -m 5 \
  "ldap://team-ldap.directory.svc.cluster.local:389/dc=team,dc=example?dc?base" 2>&1)"; T_RC=$?
echo "  → ${T_OUT%%$'\n'*}"
check "$([[ "$T_OUT" == *"Can't contact LDAP server"* ]] && echo 1 || echo 0)" \
  "team-ldap: the connection is refused (AuthorizationPolicy: only Keycloak's identity)"
show_cmd "kubectl -n spring-api exec deploy/spring-app -c app -- curl ldap://corp-ldap.identity.svc.cluster.local:389/…"
C_OUT="$(kubectl -n spring-api exec deploy/spring-app -c app -- curl -sS -m 5 \
  "ldap://corp-ldap.identity.svc.cluster.local:389/dc=corp,dc=example?dc?base" 2>&1)"
echo "  → ${C_OUT%%$'\n'*}"
check "$([[ "$C_OUT" == *"No such object"* ]] && echo 1 || echo 0)" \
  "corp-ldap: the connection works, only its ACL hides the data, and the traffic is plain text"

# ---------------------------------------------------------------------------
step "8. A change in LDAP" \
  "$(why "The directory stays the source of truth: a group change there shows up at the next login.")"
show_cmd "ldapmodify -D cn=admin,$CORP_BASE … add: member uid=dave → cn=engineering"
pause
modify_dave add
login dave dave; claims
check "$([[ "$(has_role developer)" == 1 ]] && echo 1 || echo 0)" "dave's next token has ${B}developer${R}: no change in Keycloak"
modify_dave delete
echo "  ${DIM}dave removed from engineering again${R}"

# ---------------------------------------------------------------------------
step "9. The outside directory goes down" \
  "$(why "Federation makes LDAP part of every login, so you need to know what still works without it.")"
login carol carol; CAROL_TOKEN="$TOKEN"
show_cmd "docker pause corp-ldap"
pause
docker pause "$CORP" >/dev/null
S=$(date +%s); login carol carol; E=$(( $(date +%s) - S ))
echo "  carol (corp) login → HTTP $(color_code "$CODE") after ${E}s  ${DIM}${BODY:0:70}${R}"
check "$([[ "$CODE" == 500 ]] && echo 1 || echo 0)" "corp users can't log in: Keycloak waited for the LDAP timeouts"
login alice alice; A1="$CODE"; login erin erin; E1="$CODE"
echo "  alice (local) → HTTP $(color_code "$A1")   erin (team) → HTTP $(color_code "$E1")"
check "$([[ "$A1" == 200 && "$E1" == 200 ]] && echo 1 || echo 0)" "local users and the other directory are not affected"
TOKEN="$CAROL_TOKEN"; O1="$(call /api/user)"
echo "  carol's token from before → /api/user $(color_code "$O1")"
check "$([[ "$O1" == 200 ]] && echo 1 || echo 0)" "tokens already issued keep working until they expire: Istio only checks the signature"
docker unpause "$CORP" >/dev/null
echo "  ${DIM}corp-ldap is back${R}"

# ---------------------------------------------------------------------------
pause "press Enter for the summary"
echo
if [[ "$FAILED" -eq 0 ]]; then
  echo "${GREEN}${B}All $PASSED checks behaved as expected.${R}"
else
  echo "${RED}${B}$FAILED of $((PASSED + FAILED)) checks did not behave as expected.${R}"
  exit 1
fi
