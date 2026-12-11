













# LDAP user federation: a directory inside and outside the cluster

Many companies already keep their users in a directory: Active Directory, OpenLDAP, FreeIPA.
Keycloak can use that directory as a **user federation provider**: users log in with their
directory password, and Keycloak still issues the tokens. Everything after the token (the
gateway, the sidecars, the AuthorizationPolicies) stays exactly the same.

This lab adds two directories to realm `demo`:

| | corp | team |
| --- | --- | --- |
| Plays | a company LDAP next to the cluster | an LDAP server you run yourself |
| Runs | Docker container `corp-ldap` on the kind network, **outside** the cluster | Deployment `team-ldap` in namespace `directory`, **inside** the mesh |
| Keycloak connects to | `ldap://corp-ldap.identity.svc.cluster.local:389` | `ldap://team-ldap.directory.svc.cluster.local:389` |
| Base DN | `dc=corp,dc=example` | `dc=team,dc=example` |
| Users (password = name) | carol (group engineering), dave (group finance) | erin (group engineering), frank (no group) |
| Encrypted by | nothing (plain LDAP; use LDAPS in production) | the mesh: mTLS between the sidecars |
| Who may connect | anyone who can reach the IP; only the LDAP ACL protects the data | only Keycloak (AuthorizationPolicy) |

```bash
make ldap         # build the image, start both directories, add them to Keycloak
make demo-ldap    # guided demo, nine steps, 15 checks (AUTO=1: no pauses)
make ldap-down    # remove the lab again
```

## LDAP in five minutes

An LDAP directory is a tree of **entries**. Each entry has a **DN** (distinguished name),
read from the entry up to the root, and a set of **attributes**. Its **objectClass** values say
which attributes it must or may have.

```
dc=corp,dc=example                       the root (domain components)
├── ou=people                            organizational unit
│   ├── uid=carol   inetOrgPerson        uid, cn, sn, mail, userPassword
│   └── uid=dave
├── ou=groups
│   ├── cn=engineering   groupOfNames    member: uid=carol,ou=people,dc=corp,dc=example
│   └── cn=finance                       member: uid=dave,ou=people,dc=corp,dc=example
└── ou=services
    └── cn=keycloak                      Keycloak's bind account
```

carol's DN is `uid=carol,ou=people,dc=corp,dc=example`: her RDN (`uid=carol`) plus her parent's DN.

The operations Keycloak uses:

- **bind**: log in to the directory with a DN and a password. A successful bind *is* the
  password check: Keycloak never reads a password.
- **search**: a base DN, a scope (one level, subtree) and a filter, e.g.
  `(&(uid=carol)(objectClass=inetOrgPerson))`.
- **modify**: change attributes (only in WRITABLE mode; this lab is READ_ONLY).

Data is loaded as **LDIF** (`ldap/ldif/corp.ldif`, `ldap/ldif/team.ldif`). The **ACL** in
`ldap/entrypoint.sh` decides who may read what: passwords can only be used to bind, never read,
and only Keycloak's bind account may read users and groups. Anonymous searches see nothing.

## What happens at login

Measured on the corp directory's log (`docker logs corp-ldap`) for one login of carol:

```
1. BIND  cn=keycloak,ou=services,dc=corp,dc=example          Keycloak's bind account
2. SRCH  ou=people  (uid=carol)                               find her entry
         (later logins: by entryUUID, the link Keycloak stored)
3. BIND  uid=carol,ou=people,dc=corp,dc=example  + password   THE password check
4. BIND  cn=keycloak,ou=services,...
5. SRCH  ou=groups  (member=uid=carol,ou=people,...)          her groups
```

Then Keycloak runs the **mappers** and issues the token:

- the default attribute mappers: `uid` → username, `mail` → email, `cn`/`sn` → names
- **group mapper** (`group-ldap-mapper`): LDAP group `engineering` → Keycloak group `/engineering`,
  which already has realm role `developer`. The groups path is `/`, so LDAP groups link to the
  existing top-level Keycloak groups of the same name.
- **hardcoded role mapper**: every user from this directory gets realm role `user`. Local users
  have it as a direct role; LDAP users have no Keycloak-side assignment otherwise.

carol's token: `groups: ["/engineering"]`, realm roles `developer` and `user`. The Spring sidecar
lets her into `/api/user` (200) and not `/api/admin` (403), like alice.

## Keycloak settings that matter

| Setting | This lab | Meaning |
| --- | --- | --- |
| Edit mode | READ_ONLY | Keycloak never writes to LDAP; password changes happen in the directory. WRITABLE writes changes back; UNSYNCED keeps them in Keycloak only. |
| Import users | on | Keycloak keeps a linked copy of each user (`federationLink`, `LDAP_ENTRY_DN`), but no password: carol's only credential is a `password` entry that points to the provider. Off: nothing is stored, every lookup goes to LDAP. |
| Cache policy | NO_CACHE | Every login reads LDAP again, so group changes show at the next login (step 8 of the demo). Production: the default cache, plus periodic sync. |
| Sync | off | Users are imported at their first login. Periodic full/changed sync imports everyone in advance. |
| Priority | corp 10, team 20 | Order in which Keycloak asks the providers for an unknown username. |
| Bind credential | stored in Keycloak's DB | Production: a vault reference (`${vault.ldap_bind}`). |
| Connection / read timeout | 3 s / 5 s | How long a login waits when the directory doesn't answer. |

## Inside the cluster vs outside

**Inside (team):** the directory is a pod with a sidecar, so Keycloak → LDAP is mTLS without any
LDAP configuration, and an AuthorizationPolicy (`k8s/ldap/team-ldap.yaml`) admits only Keycloak's
identity, like Postgres. Demo step 7: the Spring pod's connection is refused.

**Outside (corp):** the directory has no sidecar. A Service without a selector plus an
EndpointSlice (`k8s/ldap/corp-ldap-external.yaml`) gives it a stable name in the cluster; `make ldap`
fills in the container's IP. In a company you would use the server's IP the same way, or an
ExternalName Service if the cluster's DNS can resolve the server's name. Istio routes to it, but:

- the hop is **plain text**: the mesh can't encrypt what has no sidecar. Use `ldaps://` (port 636)
  or StartTLS, and give Keycloak the CA (`KC_TRUSTSTORE_PATHS`).
- **any pod** can connect: demo step 7 shows the Spring pod reaching it; only the LDAP ACL hides
  the data. Limit egress with `outboundTrafficPolicy: REGISTRY_ONLY` plus a ServiceEntry, an egress
  gateway, or a NetworkPolicy, and a firewall on the LDAP side.

## When the directory is down

Demo step 9 pauses the corp container:

| | Result |
| --- | --- |
| carol (corp) logs in | 500 after ~6 s (the connection and read timeouts) |
| alice (local) and erin (team) log in | 200, not affected |
| carol's token from before | still 200 at the API until it expires: Istio only checks the signature |
| an unknown username | also 500: Keycloak has to ask every provider whether the user exists |

So the directory is now part of every login of its users. Plan for it: two LDAP servers behind
the connection URL (`ldap://a ldap://b`), short timeouts, and monitoring.

## Files

| File | What it is |
| --- | --- |
| `ldap/Dockerfile`, `ldap/entrypoint.sh` | OpenLDAP 2.6 on Alpine; writes `slapd.conf` (schemas, mdb, ACL), loads the LDIF |
| `ldap/ldif/corp.ldif`, `ldap/ldif/team.ldif` | The two directories |
| `k8s/ldap/team-ldap.yaml` | Namespace `directory`, Deployment, Service, AuthorizationPolicy |
| `k8s/ldap/corp-ldap-external.yaml` | Service without selector + EndpointSlice for the outside directory |
| `scripts/setup-ldap.sh` | Starts both, adds the providers and mappers via the admin API, waits until Keycloak can bind; `--down` removes everything |
| `scripts/demo-ldap.sh` | The guided demo |

In the talk: backup slides 45–48, the section "LDAP federation" in the backup index (`LdapBasics.vue`, `LdapLogin.vue`, `LdapPlacement.vue`, `LdapDemo.vue`).
