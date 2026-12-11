# continuwuity (Matrix homeserver) — Helm chart

Deploys [Continuwuity](https://continuwuity.org) — the community-driven Rust
continuwuation of Conduwuit — as a single-replica StatefulSet with a PVC,
**structured TOML configuration** for all ~274 upstream options, and routing
via the **Kubernetes Gateway API** (HTTPRoute, incl. `.well-known` delegation)
and/or a classic **Ingress**.

- Continuwuity **cannot scale horizontally** (`replicas` stays at 1; the
  database is a single-writer RocksDB).
- `config.server_name` is the Matrix server name (`user@server_name`). It
  **cannot be changed without wiping the database** — the chart refuses to
  render without it.

## Quickstart

```sh
helm install matrix ./charts/continuwuity \
  --namespace matrix --create-namespace \
  --set config.server_name=example.com \
  --set gateway.enabled=true \
  --set gateway.hostnames[0]=matrix.example.com \
  --set gateway.parentRef.name=my-gateway \
  --set config.well_known.server=matrix.example.com:443 \
  --set config.well_known.client=https://matrix.example.com
kubectl -n matrix rollout status statefulset/matrix-continuwuity
```

Grab the one-time registration token from the logs to create your first
(admin) user, then talk to the server from the admin room.

## Configuration

Everything under `config:` is rendered into `/etc/continuwuity/continuwuity.toml`
(stored in a Kubernetes Secret, injected via `CONTINUWUITY_CONFIG`), mirroring
the upstream config file — see `config-example.toml` in the repo root or
https://continuwuity.org/configuration.html:

```yaml
config:
  server_name: example.com          # [global] key
  database_path: /data/db           # chart default; lives on the data PVC
  port: 8080
  well_known:                       # [global.well_known] table
    client: https://matrix.example.com
    server: matrix.example.com:443     # host:port, delegates federation to :443
  turn_uris: ["turn:turn.example.com:3478?transport=udp"]   # lists are fine
  matrix_rtc:                       # [global.matrix_rtc]
    foci:
      - type: livekit               # lists of maps become TOML inline tables
        livekit_service_url: https://livekit.example.com
  oauth:
    oidc:                           # arbitrary nesting depth
      discovery_url: https://auth.example.com
  experiments:                      # [global.experiments]
    msc4484: true
  cache_capacity_modifier: 1.5      # floats stay floats
  registration_token: null          # null/false-empty keys are skipped
```

Notes:

- `service.port` must match `config.port` (both default to 8080). `config.port`
  may also be a list (`[8080, 9090]`); the first port is named `http`.
- **Precedence** (upstream): environment variables override the config file,
  so anything in `extraEnv` wins over `config:`.
- Changes to `config:` update the `checksum/config` pod annotation, so the pod
  restarts on `helm upgrade`. (Continuwuity does not hot-reload the file unless
  you wire up config reload yourself.)
- Bring your own Secret with a complete `continuwuity.toml`:
  `existingConfigSecret: my-secret` (+ `existingConfigSecretKey` if the key
  isn't `continuwuity.toml`).

### Secrets

Three idiomatic ways, pick per-secret:

```yaml
# 1. It's already rendered into a Secret — just put it in config:
config:
  registration_token: "hunter2"

# 2. Reference your own Secret via env (overrides config file):
extraEnv:
  - name: CONTINUWUITY_REGISTRATION_TOKEN
    valueFrom:
      secretKeyRef:
        name: continuwuity-registration
        key: token

# 3. File-based options (e.g. oauth.oidc.client_secret_file): via extraVolumes
extraVolumes:
  - name: oidc
    secret:
      secretName: continuwuity-oidc
extraVolumeMounts:
  - name: oidc
    mountPath: /secrets/oidc
config:
  oauth:
    oidc:
      client_secret_file: /secrets/oidc/client_secret
```

## Existing secrets

All secret material can live in Secrets you create yourself — with
`kubectl`, Sealed Secrets, External Secrets Operator, or anything else that
produces a Secret. The chart only ever references them by name, so secret
values never appear in values files or in anything the chart renders:

| Secret | Where it goes |
| --- | --- |
| Registration/metrics/OIDC tokens, SMTP URI, ... (continuwuity config keys) | inline in `config:` (rendered into the chart's Secret), or `extraEnv` + `secretKeyRef` (env overrides the config file), or a fully external file via `existingConfigSecret` |
| `turn.authSecretRef: {name, key}` | coturn CLI arg + auto-added `CONTINUWUITY_TURN_SECRET` env on Continuwuity |
| `livekit.secretRef: {name, key}` (+ inline `livekit.key`, a public identifier) | `--keys "<key>: $(VAR)"` on livekit, `LIVEKIT_SECRET` on the jwt service |
| `turn.tls.certSecret` | coturn TURNS cert mount (keys `tls.crt`/`tls.key`) |

Example — create the Secret however you manage Secrets, then point the chart
at it (see `examples/existing-secrets.yaml`):

```sh
kubectl -n matrix create secret generic continuwuity-keys \
  --from-literal=turn-secret="$(pwgen -s 64 1)" \
  --from-literal=livekit-secret="<api secret from livekit-server generate-keys>" \
  --from-literal=registration="$(pwgen -s 24 1)"
```

```yaml
extraEnv:
  - name: CONTINUWUITY_REGISTRATION_TOKEN
    valueFrom:
      secretKeyRef: { name: continuwuity-keys, key: registration }

turn:
  enabled: true
  hostname: coturn.example.com
  authSecretRef: { name: continuwuity-keys, key: turn-secret }

livekit:
  enabled: true
  publicURL: https://livekit.example.com
  key: APIUxUnMnSkuFWV          # public key name — stays inline
  secretRef: { name: continuwuity-keys, key: livekit-secret }
```

How the values reach the software without being rendered anywhere:

- **coturn**: the chart's `turnserver.conf` omits `static-auth-secret` and the
  Deployment passes `--static-auth-secret=$(TURN_STATIC_AUTH_SECRET)` (k8s
  env-var expansion from your Secret). Continuwuity gets the same value via a
  `CONTINUWUITY_TURN_SECRET` env var, which overrides the config file per
  upstream precedence. Keep the secret alphanumeric (`pwgen -s` style) — the
  coturn image entrypoint shell-evaluates its arguments.
- **livekit-server**: the rendered `livekit.yaml` carries no `keys:`; the
  Deployment passes `--keys "APIUxUnMnSkuFWV: $(LIVEKIT_API_SECRET)"`.
  **lk-jwt-service** receives `LIVEKIT_SECRET` as a `secretKeyRef`.
- The chart fails the render if a secret is set both inline and by reference
  (`authSecret` + `authSecretRef`, `secret` + `secretRef`), or if you combine
  `livekit.secretRef` with a `configOverride`.
- Rotation: the values ride in env vars/CLI args, so updating the Secret
  reaches the pods on their next start — `kubectl rollout restart` the
  `-turn`/`-livekit`/`-livekit-jwt` deployments and the StatefulSet.

## Gateway API support

Requires the [Gateway API CRDs](https://gateway-api.sigs.k8s.io/) (`Gateway` +
`HTTPRoute`, v1) and an existing `Gateway`. The chart attaches HTTPRoutes to
it; it does not manage the Gateway itself.

```yaml
gateway:
  enabled: true
  hostnames: [matrix.example.com]   # client API, federation, and well-known
  parentRef:
    name: envoy-external            # your Gateway
    # namespace: network            # cross-namespace gateways
    # sectionName: https            # a specific listener
  requestTimeout: 240s               # GEP-1619 Duration applied per rule
  routes:
    - paths: [/_matrix, /_synapse, /.well-known/matrix]
      # filters: []                 # raw HTTPRoute filters passthrough
  wellKnown:
    enabled: true
    hostnames: [example.com]         # base-domain delegation
```

Why two routes: Matrix discovery uses `https://<server_name>/.well-known/matrix/*`.
When the server name is the base domain but the homeserver runs on a host
alias, the `wellKnown` route lets the base domain serve `.well-known/matrix`
from Continuwuity while everything else lives on the matrix hostname. When
matrix hostname == server name, you don't need it.

Federation over :8448 (instead of delegating to :443 via `well_known.server`):
add a listener on your Gateway for 8448 and route the federation endpoints
with a fully user-supplied manifest:

```yaml
gateway:
  additionalRoutes:
    - apiVersion: gateway.networking.k8s.io/v1
      kind: HTTPRoute
      metadata:
        name: {{ .Release.Name }}-federation-8448
      spec:
        parentRefs:
          - name: envoy-external
            sectionName: federation-8448   # listener serving 8448 with TLS
        hostnames: [example.com]
        rules:
          - matches:
              - path:
                  type: PathPrefix
                  value: /_matrix
            backendRefs:
              - group: ""
                kind: Service
                name: {{ .Release.Name }}-continuwuity
                port: 8080
```

**Timeout caveat:** Matrix clients long-poll `/_matrix/client/.../sync` and
federation sends can stream for a long time. If your Gateway implementation
applies a default request timeout (Envoy: 15s), long requests get cut. Set
`gateway.requestTimeout` (or per-route `timeouts`) to something safe like
`240s`, or leave unset if your implementation defaults to no timeout.

Routing `/` on the matrix hostname (e.g. to serve a client web app) is not
done by default — add a path/`additionalRoutes` as needed, e.g. `/` → Element
Web.

## Ingress (alternative or transitional)

Standard `networking.k8s.io/v1` Ingress with `className`, `hosts[].paths`
(default `Prefix`) and `tls`. Both `ingress` and `gateway` can be enabled at
once — handy for a cutover. For nginx-ingress, raise the proxy timeouts
(Matrix is websocket/long-poll heavy) and body size:

```yaml
ingress:
  annotations:
    nginx.ingress.kubernetes.io/proxy-read-timeout: "100"
    nginx.ingress.kubernetes.io/proxy-send-timeout: "100"
```

## Calls: TURN (coturn) and MatrixRTC (LiveKit)

This chart can deploy and wire the two components behind Matrix voice/video
calls — no manual Continuwuity config needed:

- **`turn.enabled`** → a coturn Deployment (hostNetwork by default, matching
  coturn's own recommendation) with shared-secret auth: the
  chart writes `turnserver.conf` into a Secret, and injects
  `config.turn_uris` + `config.turn_secret` into Continuwuity (a key you set
  in `config:` yourself always wins). Firewall on the node: 3478 udp+tcp,
  5349 tcp when `turn.tls.enabled`, and the relay range
  (`relayPortMin`–`relayPortMax`, default 49152–65535 per coturn).

- **`livekit.enabled`** → livekit-server **plus** element-hq/lk-jwt-service
  (the brokering service that mints LiveKit JWTs for your Matrix users), and
  injects `config.matrix_rtc.foci` pointing at `livekit.publicURL`. Verify
  with `curl -H "Authorization: Bearer <token>"
  https://<matrix-host>/_matrix/client/unstable/org.matrix.msc4143/rtc/transports`.

  When the Gateway API gateway is enabled, an HTTPRoute is created for the
  hostname in `publicURL` following the upstream reverse-proxy recipe:
  `/sfu/get*`, `/get_token*`, `/healthz*` → jwt service, everything else →
  livekit (websocket). The catch-all rule intentionally carries **no
  `timeouts.request`** — cutting websocket call traffic would end rooms;
  only the jwt rule adopts `livekit.gateway.requestTimeout`. Firewall on the
  node: `rtc.tcpPort` (7881) and the `udpPortStart–udpPortEnd` range
  (default 50100–50200). Block 7880 at the firewall so websockets only enter
  via the authenticated reverse proxy.

Both run `hostNetwork: true` by default (media relay ports bind on the node —
this is exactly how upstream's docker compose runs them); pin them to an edge
node with `nodeSelector`/`tolerations` and disable with `*: hostNetwork: false`
if your topology can publish the ranges another way. Both must not be scaled
past one replica per visible node.

Guard rails the chart enforces at render time:

- `turn.authSecret` / `livekit.*` / hostnames are required with
  actionable messages (the failures cite `pwgen`, `livekit-server
  generate-keys`, etc.).
- coturn's relay UDP range must not overlap livekit's rtc UDP range —
  upstream's "For LiveKit users" advice (`turn.relayPortMin: 50201`) is
  baked into the error message.

TURN-over-TLS on :443 multiplexing (SNI routing in front of coturn) is
out of the chart's scope by design — see upstream's
[calls/turn](https://continuwuity.org/calls/turn) appendix if you need it;
`turn.extraConfig` lets you add coturn options like `tcp-proxy-port`.

See `examples/calls.yaml` for a complete deployment.

## Metrics

`monitoring.enabled: true` sets `allow_prometheus_metrics` (unless you set
it yourself) and can render a `monitoring.coreos.com/v1` **PodMonitor**
(kube-prometheus-stack, VictoriaMetrics operator, …). Protect
`/_continuwuity/metrics` with a `prometheus_metrics_token` and/or a
NetworkPolicy — it is not routed by default.

```yaml
monitoring:
  enabled: true
  podMonitor:
    enabled: true
    labels:
      release: kube-prometheus-stack   # match your Prometheus selector
    bearerTokenSecret:
      name: continuwuity-metrics
      key: token
```

## Storage, backups, upgrades

- `persistence`: `volumeClaimTemplates` (defaults 8Gi RWO, kept on uninstall)
  unless `existingClaim`. `persistence.enabled: false` gives a testing
  `emptyDir`.
- Online RocksDB backups: mount a second PVC via
  `extraVolumes`/`extraVolumeMounts` and set
  `config.database_backup_path` (+ `database_backups_to_keep`).
- Pin the image by digest (`image.digest: sha256:…`) — `latest` moves fast.
  Mirrors of the default `forgejo.ellis.link/continuwuation/continuwuity`:
  `ghcr.io/continuwuity/continuwuity`, `docker.io/jadedblueeyes/continuwuity`,
  `registry.gitlab.com/continuwuity/continuwuity`.

## Security posture

The upstream image runs as root, has no ENTRYPOINT (the chart sets
`command: [/sbin/conduwuit]`) and needs no capabilities for the default
unprivileged port 8080. To replicate the upstream Kubernetes example exactly
(port :80 binding), keep the sysctl/capability toggles:

```yaml
config:
  port: 80
podSecurityContext:
  sysctls:
    - name: net.ipv4.ip_unprivileged_port_start
      value: "0"
securityContext:
  capabilities:
    add: [NET_BIND_SERVICE]
```

To run non-root instead (recommended where RBAC/psp demand it), ensure the PVC
is writable by that uid (`podSecurityContext.fsGroup: 1000`) and note that
Continuwuity writes everything under `database_path`:

```yaml
podSecurityContext:
  runAsNonRoot: true
  fsGroup: 1000
securityContext:
  allowPrivilegeEscalation: false
  capabilities:
    drop: [ALL]
```

## Probes

Defaults speak plain HTTP to `/_matrix/client/versions` on the port named
`http` — always available, even with federation disabled (the upstream example
probes `/_matrix/federation/v1/version`, which 404s when federation is off).
Fully configurable under `readinessProbe`/`livenessProbe`/`startupProbe`; if you
switch Continuwuity to UNIX sockets, disable them or use `tcpSocket`.

## Developing / testing the chart

```sh
helm lint charts/continuwuity --set config.server_name=example.com
helm template test charts/continuwuity --set config.server_name=example.com
```

Rendered manifests (Gateway API + PodMonitor CRDs included) validate against
upstream OpenAPI schemas with kubeconform:

```sh
helm template test charts/continuwuity -f examples/gateway.yaml \
  | kubeconform -strict -summary \
      -schema-location default \
      -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json'
```

See `values.yaml` for the full list of knobs (all passthrough fields with
comments), and `examples/` for complete deployment values.
