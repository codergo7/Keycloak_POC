# A small OpenLDAP server for the LDAP federation lab (doc/ldap-federation.md).
# The same image runs twice: as the "corp" directory outside the cluster (a Docker
# container next to the kind nodes) and as the "team" directory inside the cluster.
FROM alpine:3.22
RUN apk add --no-cache openldap openldap-back-mdb openldap-clients \
 && mkdir -p /run/openldap /var/lib/openldap/openldap-data /ldif
COPY entrypoint.sh /entrypoint.sh
EXPOSE 389
ENTRYPOINT ["/entrypoint.sh"]
