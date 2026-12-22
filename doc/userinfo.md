# The UserInfo endpoint

After login, a client holds an ID token and an access token. Both are copies of the user, made at
login time. The UserInfo endpoint is the third way to learn who the user is: the client sends the
access token to Keycloak and gets the user's claims back, as they are **now**.
`make demo-userinfo` runs every point below against the cluster (nine steps, 13 checks).

- Spec: OpenID Connect Core 1.0, section 5.3. It is part of OpenID Connect, not plain OAuth 2.0.
- Endpoint (also `userinfo_endpoint` in discovery):

```
http://keycloak.localhost:8080/realms/demo/protocol/openid-connect/userinfo
```

## The request

```bash
TOKEN="$(make -s token-alice)"
curl -s -H "Authorization: Bearer $TOKEN" \
  http://keycloak.localhost:8080/realms/demo/protocol/openid-connect/userinfo | jq .
```

- GET or POST. With POST the token can also go in the form body as `access_token=…`.
- The access token is the only credential. No client id or secret is needed.
- The answer is about the user the token belongs to. A client can't ask about another user.

## What Keycloak checks

| Check | If it fails | Who answers |
| --- | --- | --- |
| A Bearer token is present | 401, `WWW-Authenticate: Bearer realm="demo"` | Keycloak (the gateway lets requests without a token through) |
| The token is a well-formed JWT with a valid signature | 401, body `Jwt header is an invalid JSON` | **the gateway**: jwt_authn checks every Bearer token on every host, before Keycloak sees it |
| The token's scope contains `openid` | 403, `error="insufficient_scope", error_description="Missing openid scope"` | Keycloak |
| The user's session still exists | 401, `error="invalid_token", error_description="user_session_not_found"` | Keycloak |

The session check is the one an API can't do. After an admin ends alice's sessions, UserInfo
refuses her token right away, but `/api/user` still accepts it until `exp`, because the Spring
sidecar only checks the signature, issuer, audience and expiry. To see a logout from an API, you
need an online check: UserInfo or token introspection.

## What it returns

alice's answer, with the realm's default scopes:

```json
{
  "sub": "eb85100d-…",
  "email_verified": true,
  "realm_access": { "roles": ["developer", "user"] },
  "name": "Alice Engineer",
  "groups": ["/engineering"],
  "preferred_username": "alice",
  "given_name": "Alice",
  "family_name": "Engineer",
  "email": "alice@example.test"
}
```

- Claims come from protocol mappers with **Add to userinfo** on (`userinfo.token.claim: "true"` in
  `k8s/keycloak/realm-configmap.yaml`). Every mapper chooses separately for the ID token, the access
  token and UserInfo.
- The access token has `iss aud azp exp iat jti scope sid typ` on top of that; UserInfo has none of
  them. It is an answer from Keycloak over TLS, not a token, so nobody should validate it as one.
- `sub` is always there. The client must check that it equals the `sub` of its ID token (OIDC Core
  5.3.2); otherwise a swapped token could give it another user's profile.

## Fresh data, every time

Keycloak loads the user from its database (or LDAP, for federated users) on every UserInfo call.
In the demo, an admin changes alice's last name: her old access token still says `Engineer`,
UserInfo says `Architect` at once. This is the reason to call UserInfo: the client wants the current
profile, or wants to know the session is still alive.

## A claim only UserInfo returns

A mapper with only **Add to userinfo** on puts its claim in UserInfo and in no token. The demo adds a
hardcoded mapper `support_tier=gold` to cli-client: the access token doesn't have it, UserInfo does.
Use this for profile data the client wants but APIs don't need (address, phone, preferences). It
keeps tokens small and keeps personal data out of every request header.

## Service accounts

A `client_credentials` token with `scope=openid` also works. Keycloak answers with the client's
service-account user: `{"sub": "…", "preferred_username": "service-account-cli-client"}`.

## Signed answers

Per client, Keycloak can sign the answer (client setting **User info signed response algorithm**,
attribute `user.info.response.signature.alg`; options in discovery under
`userinfo_signing_alg_values_supported`). With RS256 the answer becomes `Content-Type:
application/jwt`, signed with the realm key from the same JWKS as the tokens, with `iss` and
`aud=cli-client`. Useful when the client passes the profile on and someone else must be able to check
where it came from. Encryption (`user.info.response.encryption.*`) works the same way.

## When to use it in this POC

| Who | Uses UserInfo? |
| --- | --- |
| oauth2-proxy | It is given the URL as `--profile-url`. It reads claims from the ID token; UserInfo is its source for claims the ID token doesn't have. |
| Spring and the reports API (through their sidecars) | No. They check the access token offline, with the JWKS. Calling UserInfo on every request would add a call to Keycloak to each request and make every API depend on Keycloak being up. |
| A CLI or a single-page app | Yes, to show the user's name and email without decoding tokens. |

Rule of thumb: the **client** asks UserInfo for the profile. **APIs** check the access token.

## The demo

| Step | What it shows | Result |
| --- | --- | --- |
| 1 | `userinfo_endpoint` in discovery | URL found |
| 2 | alice's token → UserInfo | 200, profile; `sub` = ID token `sub` |
| 3 | access token keys vs UserInfo keys | no `iss aud exp` in UserInfo |
| 4 | no `openid` scope · no token · broken token | 403 · 401 (Keycloak) · 401 (gateway) |
| 5 | mapper with only "Add to userinfo" | `support_tier` only in UserInfo |
| 6 | admin changes the last name | old token: Engineer, UserInfo: Architect |
| 7 | admin ends alice's sessions | UserInfo 401, `/api/user` still 200 |
| 8 | `client_credentials` token | `service-account-cli-client` |
| 9 | signed answers on cli-client | `application/jwt`, `kid` from the realm JWKS |

The script removes the mapper, resets the last name and turns signing off again at the end (also on
Ctrl-C). Slides: backup 49 (the endpoint) and 50 (this demo).
