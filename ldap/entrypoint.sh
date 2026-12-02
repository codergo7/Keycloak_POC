#!/bin/sh
# Writes slapd.conf from the environment, loads /ldif/*.ldif into an empty database,
# then runs slapd in the foreground.
#   LDAP_SUFFIX            e.g. dc=corp,dc=example            (required)
#   LDAP_ADMIN_PASSWORD    password of cn=admin,<suffix>       (required)
#   LDAP_LOG_LEVEL         slapd -d level, default "stats" (one line per bind/search)
set -eu
: "${LDAP_SUFFIX:?set LDAP_SUFFIX}" "${LDAP_ADMIN_PASSWORD:?set LDAP_ADMIN_PASSWORD}"

CONF=/etc/openldap/slapd.conf
DATA=/var/lib/openldap/openldap-data
mkdir -p "$DATA" /run/openldap

cat > "$CONF" <<CONF
include  /etc/openldap/schema/core.schema
include  /etc/openldap/schema/cosine.schema
include  /etc/openldap/schema/inetorgperson.schema
include  /etc/openldap/schema/nis.schema

modulepath /usr/lib/openldap
moduleload back_mdb.so
pidfile    /run/openldap/slapd.pid

database  mdb
maxsize   104857600
suffix    "$LDAP_SUFFIX"
rootdn    "cn=admin,$LDAP_SUFFIX"
rootpw    $(slappasswd -s "$LDAP_ADMIN_PASSWORD")
directory $DATA

index objectClass eq
index uid,cn,mail eq,sub
index member      eq

# Passwords: anyone may bind with them (that is how Keycloak checks a user's
# password), nobody may read them.
access to attrs=userPassword
  by anonymous auth
  by * none
# Everything else: only Keycloak's bind account may read (least privilege).
access to *
  by dn.exact="cn=keycloak,ou=services,$LDAP_SUFFIX" read
  by * none
CONF

if [ -z "$(ls -A "$DATA")" ]; then
  for f in /ldif/*.ldif; do
    [ -e "$f" ] || continue
    echo "loading $f"
    slapadd -f "$CONF" -l "$f"
  done
fi

# slapd sizes its connection table by the open-file limit; kind's containerd sets
# it to ~1M, which makes slapd slow and memory hungry. 1024 is plenty here.
ulimit -n 1024
exec slapd -f "$CONF" -h "ldap:///" -d "${LDAP_LOG_LEVEL:-stats}"
