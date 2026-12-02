# Dynamic client registration

Every other client in this POC (oauth2-proxy, cli-client, spring-api, reports-api) is written by
hand in `k8s/keycloak/realm-configmap.yaml`. Dynamic client registration lets an app create its own
client through an API instead. `make demo-dcr` runs the whole flow against the cluster.

- **RFC 7591** (registration): the app POSTs its metadata, Keycloak creates the client and returns
  `client_id`, `client_secret`, a `registration_access_token` and a `registration_client_uri`.
- **RFC 7592** (management): with that token the app can GET, PUT and DELETE its own client at
  `registration_client_uri`, without an admin.

Endpoint (also `registration_endpoint` in discovery):

```
http://keycloak.localhost:8080/realms/demo/clients-registrations/openid-connect
```

Keycloak also has `/clients-registrations/default`, which takes Keycloak's own client JSON instead
of the RFC 7591 fields. The demo uses the standard one.

## Who may register

The real question is who is allowed to create clients. Keycloak has three answers:

| Mode | Proof the caller sends | Policies that apply |
| --- | --- | --- |
| Anonymous | nothing | anonymous |
| Initial access token | `Authorization: Bearer <IAT>`, created by an admin, with a use count and an expiry | authenticated |
| Bearer token | a user or service account access token with the realm-management role `create-client` | authenticated |

The realm defines no policies of its own, so Keycloak's defaults apply (Realm settings → Client
registration in the admin console):

| Policy | Anonymous | Authenticated | Effect |
| --- | --- | --- | --- |
| Trusted Hosts | ✓ | | no trusted hosts are configured, so every anonymous request gets 403 |
| Consent Required | ✓ | | new clients must ask the user for consent |
| Full Scope Disabled | ✓ | | new clients don't get every role in their tokens |
| Max Clients Limit | ✓ (200) | | |
| Allowed Client Scopes | ✓ | ✓ | only the realm's default scopes; `reports` is optional, so asking for it gets 403 |
| Allowed Protocol Mapper Types | ✓ | ✓ | no hardcoded-role or script mappers, so a client can't give itself roles |
| Allowed Registration Web Origins | ✓ | ✓ | |

## What a registered client can do in the mesh

A client registered for `client_credentials` gets a service account token with `aud: spring-api`,
from the realm's default scope `app-audience`, and only the default roles. So:

- `api.localhost/api/public` → 200: the gateway and the Spring sidecar accept the token.
- `api.localhost/api/user` → 403: the sidecar's rbac wants the realm role `user`.

Registered is not the same as authorized. An admin still decides the roles, in Keycloak, and Istio
enforces them as for any other token.

## What had to change in the POC

Two things got in the way when the requests went through the ingress gateway.

**1. The gateway rejected Keycloak's own tokens (401).** The initial access token and the
registration access token are JWTs with the demo realm as issuer, but signed with the realm's HMAC
key (`alg: HS512`), which the JWKS does not publish. The gateway's RequestAuthentication sees a known
issuer, can't find the key, and answers 401 `Jwks doesn't have key to match kid or alg from Jwt`
before Keycloak sees the request.

Fix: the Keycloak VirtualService (`k8s/keycloak/keycloak.yaml`) has a named route for
`/realms/demo/clients-registrations/`, and the EnvoyFilter `k8s/istio/ingress-client-registration.yaml`
turns off jwt_authn on that one route (Envoy's per-route `disabled: true`). Keycloak checks those
tokens itself; every other route, including `api.localhost` and Keycloak's admin API, still validates
bearer tokens at the gateway.

```
keycloak.localhost /realms/demo/clients-registrations/*
  gateway:  jwt_authn (off on this route) › rbac (host allowed) › router
  Keycloak: checks the IAT or registration access token, then runs the registration policies
```

**2. Discovery URLs were missing the port.** The gateway sends `X-Forwarded-Proto: http` but no
port, so with `--proxy-headers=xforwarded` and `--hostname-backchannel-dynamic=true` Keycloak assumed
port 80 for the backchannel URLs: `token_endpoint`, `jwks_uri`, `registration_endpoint`, and the
`registration_client_uri` it returns after a registration. The VirtualService now sets
`x-forwarded-port: 8080`. Tokens are unchanged: the issuer always came from `--hostname`.

## The demo, step by step (`make demo-dcr`)

| # | Request | Result | Shows |
| --- | --- | --- | --- |
| 1 | discovery | `registration_endpoint` | how a client finds the endpoint |
| 2 | register, no token | 403 Trusted Hosts | anonymous registration is closed |
| 3 | admin creates an IAT (1 use, 5 min) | HS512 token | the trust step without a software statement |
| 4 | register with the IAT | 201 + credentials | the app creates its own client |
| 5 | same IAT again | 401 no remaining count | the IAT is a one-time ticket |
| 6 | register asking for `reports` | 403 Allowed Client Scopes | policies limit what a client may ask for |
| 7 | client_credentials token, call the API | 200 on /api/public, 403 on /api/user | registered ≠ authorized |
| 8 | GET, PUT, DELETE with the registration access token | 200, 200, 204 | the app manages its own client; each PUT returns a new token and the old one stops working |
| 9 | register with a `software_statement` | 400 unrecognized field | Keycloak doesn't support software statements |

The script deletes the initial access tokens and the client at the end, also on Ctrl-C.

In the talk: backup slides 43 (`DcrExplain.vue`, the five levels) and 44 (`DcrDemo.vue`, this demo, one step per click).

## Software statements

A software statement (RFC 7591 §2.3) is a **JWT signed by a party the authorization server trusts**:
a software publisher, a federation, or in Open Banking the directory. It carries the app's approved
metadata, such as `software_id`, `client_name`, `redirect_uris`, `jwks_uri`, and sometimes roles. The
app sends it as `software_statement` in the registration request. The server verifies the signature
against the issuer's public key, and values in the statement win over the same fields in plain JSON.

| | Without a software statement | With one |
| --- | --- | --- |
| Trust comes from | a token an admin handed out (IAT) | a signature from a trusted issuer |
| Who vouches for the metadata | nobody: the app may ask for any `redirect_uri` the policies allow | the issuer: the app can't change the signed values |
| Scales to | a few known partners | many apps, without an admin step per app |

**Keycloak 26.7 does not support it.** A request with `software_statement` gets
400 `Unrecognized field "software_statement"`: the JSON parse fails before any registration policy
runs, so a custom registration *policy* can't fix it either.

Options to add it, open as item 2 in `doc/TODO.md`:

- **A registration service in front of Keycloak** (fits the POC): a small service in the mesh takes
  the request, verifies the software statement against the trusted issuer's key, checks that the
  requested metadata matches the signed values, and registers the client in Keycloak with an
  initial access token or service account only it holds. An Istio AuthorizationPolicy then blocks
  `/clients-registrations` at the gateway, so the service is the only way in.
- **A Keycloak extension** (`ClientRegistrationProvider` SPI): a new endpoint, for example
  `/clients-registrations/ssa`, that verifies the statement and then creates the client. More
  Keycloak-native, but it is Java code inside Keycloak, rebuilt with every upgrade.

Both need a "publisher" key pair: the private key signs statements (an openssl script is enough for
the POC), and the public key is configured as trusted.

## Production notes

- Keep anonymous registration closed (Trusted Hosts with no hosts, as now).
- Give initial access tokens a count of 1 and a short expiry, and hand them over out of band.
- Store the registration access token like a secret: whoever has it can change or delete the client.
- Registration policies limit scopes and mappers; roles stay an admin decision.
