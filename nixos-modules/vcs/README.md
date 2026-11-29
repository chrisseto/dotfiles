# VCS / Software Factory

## Glauth Config (LDAP)

See the [example](./glauth.example.toml).

## Gerrit

### LDAP Setup
```
[auth]
	type = LDAP
	gitBasicAuthPolicy = LDAP

[ldap]
	server = ldap://glauth:3893
	username = cn=gerrit-bind,ou=svcaccts,dc=glauth,dc=com
	password = $PASSWORD

	mandatoryGroup = ldap/gerrit-users
	localUsernameToLowerCase = true

	accountBase = dc=glauth,dc=com
	accountPattern = (&(objectClass=posixAccount)(cn=${username}))
	accountFullName = ${givenName} ${sn}
	accountEmailAddress = mail

	groupBase = dc=glauth,dc=com
	groupPattern = (&(objectClass=posixGroup)(cn=${groupname}))
	groupMemberPattern = (&(objectClass=posixGroup)(memberUid=${username}))

[capability]
	administrateServer = group ldap/gerrit-admins

```

### Replication To Forgejo

NOTE: Full mirroring doesn't "just work". A delta must first be generated (e.g.
new branch created, patch merged) due to oddities in both Forgeje and gerrit.

/etc/replication.config
```
[gerrit]
  autoReload = true
  replicateOnStartup = true

[remote "forgejo"]
  url = http://forgejo:3000/gerrit-mirror/${name}.git
  push = +refs/heads/*:refs/heads/*
  push = +refs/tags/*:refs/tags/*
  threads = 3
  # optional: skip Gerrit's internal projects
  excludeProjects = All-Projects
  excludeProjects = All-Users
```

/etc/secure.config
```
[remote "forgejo"]
  username = gerrit-replicate
  password = <TOKEN>
```

### WebUI via Forgejo

## Forgejo

```
[gitweb]
  type = custom
  linkname = forgejo
  url = http://git.home.seto.xyz/
  urlEncode = false
  project    = ${project}
  branch     = ${project}/src/branch/${branch}
  tag        = ${project}/src/tag/${tag}
  revision   = ${project}/commit/${commit}
  roottree   = ${project}/src/commit/${commit}
  file       = ${project}/src/commit/${hash}/${file}
  filehistory = ${project}/commits/branch/${branch}/${file}
```

### Configure Auth via Glauth

```
forgejo admin auth add-ldap \
  --name glauth \
  --active \
  --security-protocol Unencrypted \
  --host glauth \
  --port 3893 \
  --bind-dn "cn=forgejo-bind,ou=svcaccts,ou=users,dc=glauth,dc=com" \
  --bind-password '<forgejo-bind password>' \
  --user-search-base "dc=glauth,dc=com" \
  --user-filter '(&(objectClass=posixAccount)(memberOf=ou=forgejo-users,ou=groups,dc=glauth,dc=com)(|(uid=%[1]s)(mail=%[1]s)))' \
  --admin-filter '(memberOf=ou=forgejo-admins,ou=groups,dc=glauth,dc=com)' \
  --username-attribute uid \
  --firstname-attribute givenName \
  --surname-attribute sn \
  --email-attribute mail
```

### Generate Access Token for Gerrit Replication
```
forgejo admin user generate-access-token -u gerrit-replicate -t gerrit-replicate
```

## TODO List
- [ ] Disable gittiles in gerrit.
- [ ] Figure out how to authenticate to Forgejo's API via LDAP.
