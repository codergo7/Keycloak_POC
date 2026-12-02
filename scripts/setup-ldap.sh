#!/usr/bin/env bash
# Sets up the LDAP federation lab (doc/ldap-federation.md). Safe to run again.
#
#   1. corp: an LDAP server OUTSIDE the cluster, the Docker container corp-ldap on the
#      kind network, reached through a Service without a selector + an EndpointSlice.
#   2. team: an LDAP server INSIDE the cluster (namespace directory, Istio sidecar),
#      locked down to Keycloak by an AuthorizationPolicy.
#   3. Keycloak: one LDAP user federation provider per directory in realm demo, each
#      with a group mapper (LDAP group → Keycloak group of the same name) and a
#      hardcoded role mapper (every federated user gets realm role "user").
#
# Needs the image iam-poc-ldap:dev, built and loaded into kind by `make ldap`.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KC="${KC:-http://keycloak.localhost:8080}"
IMAGE="${LDAP_IMAGE:-iam-poc-ldap:dev}"
CORP_CONTAINER=corp-ldap

say() { echo "==> $*"; }

admin_token() {
  curl -fsS -d client_id=admin-cli -d username=admin -d password=admin -d grant_type=password \
    "$KC/realms/master/protocol/openid-connect/token" | jq -r .access_token
}
api() { # api METHOD PATH [JSON]: call the admin API, print the body
  local m="$1" p="$2" body="${3:-}"
  curl -fsS -X "$m" -H "Authorization: Bearer $(admin_token)" -H 'Content-Type: application/json' \
    ${body:+-d "$body"} "$KC/admin/realms/demo$p"
}
REALM_ID="$(api GET "" | jq -r .id)"

# ./scripts/setup-ldap.sh --down: remove the lab again. Deleting a provider also
# deletes the users Keycloak imported from it; the Keycloak groups stay.
if [[ "${1:-}" == --down ]]; then
  say "Keycloak: removing the LDAP providers"
  for name in corp-ldap team-ldap; do
    id="$(api GET "/components?parent=$REALM_ID&name=$name" | jq -r '.[0].id // empty')"
    [[ -n "$id" ]] && api DELETE "/components/$id" >/dev/null && echo "    deleted  $name"
  done
  say "Removing the team directory and the corp Service"
  kubectl delete -f "$ROOT/k8s/ldap/team-ldap.yaml" --ignore-not-found
  kubectl delete -f "$ROOT/k8s/ldap/corp-ldap-external.yaml" --ignore-not-found
  say "Removing the corp container"
  docker rm -f "$CORP_CONTAINER" >/dev/null 2>&1 || true
  exit 0
fi

# ---------------------------------------------------------------------------
say "corp directory: Docker container $CORP_CONTAINER on the kind network (outside the cluster)"
if [[ "$(docker inspect -f '{{.State.Running}}' "$CORP_CONTAINER" 2>/dev/null)" != true ]]; then
  docker rm -f "$CORP_CONTAINER" >/dev/null 2>&1 || true
  docker run -d --name "$CORP_CONTAINER" --network kind --restart unless-stopped \
    -e LDAP_SUFFIX=dc=corp,dc=example -e LDAP_ADMIN_PASSWORD=admin \
    -v "$ROOT/ldap/ldif/corp.ldif:/ldif/corp.ldif:ro" "$IMAGE" >/dev/null
fi
CORP_IP="$(docker inspect -f '{{(index .NetworkSettings.Networks "kind").IPAddress}}' "$CORP_CONTAINER")"
echo "    $CORP_CONTAINER is at $CORP_IP"
sed "s/CORP_LDAP_IP/$CORP_IP/" "$ROOT/k8s/ldap/corp-ldap-external.yaml" | kubectl apply -f -

# ---------------------------------------------------------------------------
say "team directory: namespace directory (inside the cluster, in the mesh)"
kubectl apply -f "$ROOT/k8s/ldap/team-ldap.yaml"
kubectl -n directory create configmap team-ldap-ldif --from-file="$ROOT/ldap/ldif/team.ldif" \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl -n directory rollout status deploy/team-ldap --timeout=180s

# ---------------------------------------------------------------------------
say "Keycloak: LDAP user federation in realm demo"

# component JSON: create the component, or update its config if one with the same name
# and parent exists; prints its id
component() {
  local json="$1" name parent id
  name="$(jq -r .name <<<"$json")"
  parent="$(jq -r .parentId <<<"$json")"
  id="$(api GET "/components?parent=$parent&name=$(jq -rn --arg n "$name" '$n|@uri')" | jq -r '.[0].id // empty')"
  if [[ -z "$id" ]]; then
    curl -fsS -o /dev/null -X POST -H "Authorization: Bearer $(admin_token)" -H 'Content-Type: application/json' \
      -d "$json" "$KC/admin/realms/demo/components"
    id="$(api GET "/components?parent=$parent&name=$(jq -rn --arg n "$name" '$n|@uri')" | jq -r '.[0].id')"
    echo "    created  $name ($(jq -r .providerId <<<"$json"))" >&2
  else
    api PUT "/components/$id" "$(jq --arg id "$id" '. + {id: $id}' <<<"$json")" >/dev/null
    echo "    updated  $name ($(jq -r .providerId <<<"$json"))" >&2
  fi
  echo "$id"
}

# provider NAME PRIORITY URL BASE_DN: one LDAP provider with its two mappers
provider() {
  local name="$1" prio="$2" url="$3" base="$4" pid
  pid="$(component "$(jq -n --arg n "$name" --arg p "$REALM_ID" --arg prio "$prio" --arg url "$url" --arg base "$base" '{
    name: $n, providerId: "ldap", providerType: "org.keycloak.storage.UserStorageProvider", parentId: $p,
    config: {
      enabled: ["true"], priority: [$prio], vendor: ["other"],
      connectionUrl: [$url], connectionTimeout: ["3000"], readTimeout: ["5000"],
      authType: ["simple"], bindDn: ["cn=keycloak,ou=services," + $base], bindCredential: ["keycloak"],
      usersDn: ["ou=people," + $base], userObjectClasses: ["inetOrgPerson"], searchScope: ["1"],
      usernameLDAPAttribute: ["uid"], rdnLDAPAttribute: ["uid"], uuidLDAPAttribute: ["entryUUID"],
      editMode: ["READ_ONLY"], importEnabled: ["true"], syncRegistrations: ["false"], trustEmail: ["true"],
      pagination: ["false"], cachePolicy: ["NO_CACHE"], fullSyncPeriod: ["-1"], changedSyncPeriod: ["-1"]
    } }')")"
  component "$(jq -n --arg p "$pid" --arg base "$base" '{
    name: "groups", providerId: "group-ldap-mapper", providerType: "org.keycloak.storage.ldap.mappers.LDAPStorageMapper", parentId: $p,
    config: {
      "groups.dn": ["ou=groups," + $base], "group.name.ldap.attribute": ["cn"], "group.object.classes": ["groupOfNames"],
      "membership.ldap.attribute": ["member"], "membership.attribute.type": ["DN"], "membership.user.ldap.attribute": ["uid"],
      "user.roles.retrieve.strategy": ["LOAD_GROUPS_BY_MEMBER_ATTRIBUTE"], "memberof.ldap.attribute": ["memberOf"],
      mode: ["READ_ONLY"], "groups.path": ["/"], "preserve.group.inheritance": ["false"], "ignore.missing.groups": ["false"],
      "drop.non.existing.groups.during.sync": ["false"], "mapped.group.attributes": [""]
    } }')" >/dev/null
  component "$(jq -n --arg p "$pid" '{
    name: "role user", providerId: "hardcoded-ldap-role-mapper", providerType: "org.keycloak.storage.ldap.mappers.LDAPStorageMapper", parentId: $p,
    config: { role: ["user"] } }')" >/dev/null
}

provider corp-ldap 10 "ldap://corp-ldap.identity.svc.cluster.local:389" "dc=corp,dc=example"
provider team-ldap 20 "ldap://team-ldap.directory.svc.cluster.local:389" "dc=team,dc=example"

# Istio needs a few seconds to push a new endpoint to Keycloak's sidecar, so wait until
# Keycloak itself can bind to both directories (the admin console's "Test authentication").
say "Waiting until Keycloak can bind to both directories"
for name in corp-ldap team-ldap; do
  c="$(api GET "/components?parent=$REALM_ID&name=$name" | jq '.[0]')"
  body="$(jq '{action: "testAuthentication", componentId: .id, connectionUrl: .config.connectionUrl[0],
    authType: "simple", bindDn: .config.bindDn[0], bindCredential: .config.bindCredential[0]}' <<<"$c")"
  for i in $(seq 1 30); do
    if api POST /testLDAPConnection "$body" >/dev/null 2>&1; then echo "    $name ok"; break; fi
    (( i == 30 )) && { echo "    $name: Keycloak cannot bind after 60 s"; exit 1; }
    sleep 2
  done
done

say "Done. Users: carol/carol, dave/dave (corp, outside) · erin/erin, frank/frank (team, inside)"
echo "    Try: make demo-ldap   or   make decode TOKEN=\$(./scripts/get-token.sh carol carol)"
