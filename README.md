# midpoint-helm

An unofficial Helm chart for [midPoint](https://evolveum.com/midpoint/), the open source identity
governance and administration platform by Evolveum.

Evolveum publishes container images and [plain Kubernetes manifests](https://github.com/Evolveum/midpoint-kubernetes),
but no Helm chart. This chart packages the same deployment (midPoint in a StatefulSet, PostgreSQL
as the native repository, schema created by `ninja` in an init container) and adds what a
cluster operator usually has to write around it.

```
helm install midpoint ./charts/midpoint --namespace midpoint --create-namespace
```

That is a complete, working installation: one midPoint node, a bundled PostgreSQL, generated
passwords, persistent volumes. `helm status midpoint` tells you how to open it and where the
administrator password is.

This is a community project. It is not made, endorsed or supported by Evolveum.

## What the chart adds to the upstream manifests

| | Upstream manifests | This chart |
|---|---|---|
| Passwords | written in the manifests, or a Secret you create by hand | generated once in the cluster by a Job, never rendered into a manifest |
| Health checks | none | startup, liveness and readiness probes on `/midpoint/actuator/health` |
| Start order | the init container does not wait for PostgreSQL and succeeds even when the schema could not be created | the init container waits for the database and fails when the schema cannot be created |
| JVM heap | midPoint default, 2 to 4 GiB | `jvm.maxHeap`, with matching memory requests and limits |
| Security context | image default | non-root, no privilege escalation, all capabilities dropped, `RuntimeDefault` seccomp: passes the `restricted` Pod Security Standard |
| Cluster of nodes | set the variables yourself | `replicaCount`, with a headless Service for node-to-node traffic, a PodDisruptionBudget and a check that the keystore is shared |
| PostgreSQL | bundled | bundled, or `externalDatabase` |

## Credentials

Two passwords are needed: the initial password of the `administrator` user and the password of
the repository database.

By default a pre-install Job creates the Secret `<release>-credentials` with two random
passwords, and never changes it afterwards. The chart does not use Helm's `lookup` or random
functions for this, so `helm template` output is stable and the chart works with Argo CD and
Flux without passwords in Git and without endless diffs.

```
kubectl -n midpoint get secret midpoint-credentials -o jsonpath='{.data.admin-password}' | base64 -d
```

The Secret is not part of the release. `helm uninstall` keeps it, together with the volumes whose
data it protects.

To manage the Secret yourself (External Secrets, Sealed Secrets, ...), create it with the keys
`admin-password` and `repository-password` and set `credentials.existingSecret`. No Job and no
RBAC objects are created then.

## Main values

See [values.yaml](charts/midpoint/values.yaml) for all of them, with comments.

| Value | Default | |
|---|---|---|
| `image.tag` | `<appVersion>-alpine` | midPoint image tag |
| `replicaCount` | `1` | number of midPoint nodes |
| `jvm.initHeap` / `jvm.maxHeap` | `1024m` / `2048m` | JVM heap |
| `resources` | 2 GiB requested, 3 GiB limit | keep the limit about 1 GiB above `jvm.maxHeap` |
| `credentials.existingSecret` | empty | your own Secret instead of the generated one |
| `postgresql.enabled` | `true` | bundled single-instance PostgreSQL |
| `externalDatabase.host` / `.port` / `.jdbcUrl` | empty | used when `postgresql.enabled` is `false` |
| `database.initSchema` | `true` | create the repository schema when it is missing |
| `persistence.size` | `2Gi` | midPoint home directory, one volume for each node |
| `persistence.existingClaim` | empty | one claim shared by all nodes |
| `keystore.existingSecret` | empty | encryption keystore from a Secret |
| `postInitialObjects` | `{}` | objects imported after the first start |
| `extraEnv` | `[]` | any `MP_SET_*` setting |
| `ingress.*` | disabled | the usual `hosts` and `tls` lists |
| `networkPolicy.enabled` | `false` | only midPoint may reach PostgreSQL |

## Ingress

```yaml
ingress:
  enabled: true
  className: nginx
  annotations:
    cert-manager.io/cluster-issuer: letsencrypt-prod
  hosts:
    - host: midpoint.example.com
      paths:
        - path: /
  tls:
    - secretName: midpoint-tls
      hosts:
        - midpoint.example.com
```

midPoint lives under `/midpoint/`; `/` redirects there.

## More than one node

```yaml
replicaCount: 2
keystore:
  existingSecret: midpoint-keystore   # keys: keystore.jceks, keystore-password
ingress:
  annotations:
    nginx.ingress.kubernetes.io/affinity: cookie
```

Three things to know before scaling out:

- midPoint encrypts sensitive values in the repository with a key from its keystore. Every node
  needs the same keystore, so either keep it in a Secret (`keystore.existingSecret`) or share the
  whole home directory (`persistence.existingClaim`, `ReadWriteMany`). The chart refuses to
  render more than one node without one of the two.
- The load balancer has to keep a session on one node (sticky sessions).
- midPoint needs an active subscription to run a cluster in production mode.

A keystore for the Secret can be made with `keytool`; the key password has to be `midpoint`:

```
keytool -genseckey -alias default -keystore keystore.jceks -storetype jceks \
  -storepass "$STOREPASS" -keyalg AES -keysize 256 -keypass midpoint
kubectl -n midpoint create secret generic midpoint-keystore \
  --from-file=keystore.jceks --from-literal=keystore-password="$STOREPASS"
```

## External database

```yaml
postgresql:
  enabled: false
externalDatabase:
  host: pg-rw.database.svc
credentials:
  existingSecret: midpoint-credentials
```

The database and the user (`database.name`, `database.username`) have to exist. The init
container creates the midPoint schema in it.

## Argo CD

[examples/argocd-application.yaml](examples/argocd-application.yaml) is a complete Application.
The credentials Job runs as a `PreSync` hook. The Secret it creates carries the annotations that
keep Argo CD from reporting or pruning it.

## Upgrading midPoint

The chart does not upgrade the repository schema. Moving to a new feature release of midPoint
(4.10 to 4.11, for instance) means following the
[upgrade guide](https://docs.evolveum.com/midpoint/reference/upgrade/) of that release first;
a maintenance release (4.11.1 to 4.11.2) is a change of `image.tag`.

midPoint 4.11 and newer runs as UID 1000. For older images, which run as root, set
`podSecurityContext` and `securityContext` to `{}`.

## Uninstalling

```
helm uninstall midpoint -n midpoint
```

The volume claims and the credentials Secret stay, so the data survives a reinstall under the
same release name. For a clean start, delete them:

```
kubectl -n midpoint delete pvc -l app.kubernetes.io/instance=midpoint
kubectl -n midpoint delete secret midpoint-credentials
```

## Limits

- The bundled PostgreSQL is a single instance without replication or backups. Use it for
  evaluation and small deployments, and an operated database for the rest.
- A keystore mounted from a Secret is read-only: certificates of the systems midPoint connects
  to have to be added to the keystore before it is put into the Secret.

## What was tested

On Kubernetes 1.33 (K3s) with Argo CD 3.0 and midPoint 4.11.2: a single node with the bundled
PostgreSQL, the credentials Job on the first and on a repeated sync, creation of the repository
schema, the probes, the network policies and the import of post-initial objects.

More than one node, an external database, a keystore from a Secret and the ingress are rendered
and linted, and follow the settings of the upstream manifests, but they have not run on a live
cluster yet.

## License

[Apache License 2.0](LICENSE). midPoint and Evolveum are trademarks of Evolveum s.r.o.
