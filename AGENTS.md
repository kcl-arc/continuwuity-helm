Continuwuity doesn't support horizontal scalability or distributed loading natively. However, a deployment in Kubernetes is very similar to the docker setup. This is because Continuwuity can be fully configured using environment variables. A sample StatefulSet is shared below. The only thing missing is a PVC definition (named continuwuity-data) for the volume mounted to the StatefulSet, an Ingress resources to point your webserver to the Continuwuity Pods, and a Service resource (targeting app.kubernetes.io/name: continuwuity) to glue the Ingress and Pod together.

## Working in this repo (chart development notes)

The deliverable is the Helm chart in `charts/continuwuity/` — upstream's
Kubernetes gaps listed above (PVC, Ingress, Service) plus Gateway API support
are all covered by the chart. `example.yaml` in the root is upstream's sample
StatefulSet kept for reference; `config-example.toml` is the authoritative
list of config options (each with its `CONTINUWUITY_*` env var name).

Validate changes before claiming done:

    helm lint charts/continuwuity --set config.server_name=example.com
    helm template t charts/continuwuity --set config.server_name=example.com > /tmp/out.yaml
    # schema-validate incl. Gateway API v1 + PodMonitor CRDs:
    nix-shell -p kubeconform --run 'kubeconform -strict -summary \
      -schema-location default \
      -schema-location "https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json" /tmp/out.yaml'

Pitfalls learned the hard way:

- Helm's `-f` values loader surfaces ALL numbers as float64 (port and
  max_request_size render as 8080.0/2e+07). `_helpers.tpl` renders integral
  floats as TOML ints; do not regress `continuwuity.tomlValue` when editing,
  and round-trip test the Secret's rendered `continuwuity.toml` with
  Python `tomllib`.
- Continuwuity reads the config file's `[global]` table (figment
  `select("global")`); the generated TOML must keep that wrapper section.
- helm/kubectl already live in /etc/profiles/per-user/glyn/bin (helm v3.20);
  kubeconform needs the datreeio CRD catalog (kubeconform 0.7+ template vars
  are `.Group`/`.ResourceKind`/`.ResourceAPIVersion`, not `.Resource`).
- PodMonitor `bearerTokenSecret` is a FLATTENED SecretKeySelector
  (`{name: <n>, key: <k>}`), NOT `{secretKeyRef: {..}}` — the CRD rejects the
  wrapped form.
- `write_file`/`patch` auto-lint rejects `templates/*.yaml` content ("fails
  .yaml syntax validation") because Helm `{{ }}` isn't valid YAML — a false
  positive; write those files via the execute_code kernel (plain Python
  str.replace) and let `helm template` do the real validation.
- The image `forgejo.ellis.link/continuwuation/continuwuity` runs as root, has
  NO entrypoint (chart sets `command: [/sbin/conduwuit]`), and current
  releases have no `database_backend` config key — `config-example.toml`
  governs which options exist; `example.yaml` is stale on that point.
- Git commits in glyn's repos are GPG-signed and the agent-side gpg-agent
  passphrase cache is cold: hand glyn the exact
  `git add <files> && git commit -m ...` command instead of committing.
