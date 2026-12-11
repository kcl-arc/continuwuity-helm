# continuwuity-helm

Helm chart for [Continuwuity](https://continuwuity.org) — the community
continuwuation of Conduwuit, a Matrix homeserver in Rust — on Kubernetes.

```
charts/continuwuity/          the chart
  templates/httproute.yaml    Gateway API (HTTPRoute) routing
  templates/ingress.yaml      classic Ingress routing
  templates/turn.yaml         optional bundled coturn (TURN/STUN)
  templates/livekit.yaml      optional livekit + lk-jwt-service (MatrixRTC calls)
  templates/secret-config.yaml values.config rendered to continuwuity.toml
examples/                     complete, deployable values files
config-example.toml           upstream-generated reference config (274 keys,
                              with the env var name for every option)
example.yaml                  upstream's example StatefulSet (kept for reference)
```

Quickstart:

```sh
helm install matrix ./charts/continuwuity \
  -n matrix --create-namespace \
  --set config.server_name=example.com \
  --set config.well_known.server=matrix.example.com:443 \
  --set gateway.enabled=true \
  --set gateway.hostnames[0]=matrix.example.com \
  --set gateway.parentRef.name=your-gateway
```

See [charts/continuwuity/README.md](charts/continuwuity/README.md) for the full
documentation: configuration passthrough (`values.config` →
`continuwuity.toml` with every upstream option available), Gateway API well-
known delegation and federation routing, Ingress, bundled TURN (coturn) and
MatrixRTC calls (LiveKit + lk-jwt-service) with automatic Continuwuity
wiring, metrics/PodMonitor, storage and security posture.
