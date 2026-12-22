{{/* Namespace: continuwuity helpers ------------------------------------------------ */}}

{{- define "continuwuity.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Create a default fully qualified app name (max 63 chars).
*/}}
{{- define "continuwuity.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $name := default .Chart.Name .Values.nameOverride -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "continuwuity.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "continuwuity.selectorLabels" -}}
app.kubernetes.io/name: {{ include "continuwuity.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "continuwuity.labels" -}}
helm.sh/chart: {{ include "continuwuity.chart" . }}
{{ include "continuwuity.selectorLabels" . }}
{{- with .Chart.AppVersion }}
app.kubernetes.io/version: {{ . | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end -}}

{{- define "continuwuity.serviceAccountName" -}}
{{- if .Values.serviceAccount.create -}}
{{- default (include "continuwuity.fullname" .) .Values.serviceAccount.name -}}
{{- else -}}
{{- default "default" .Values.serviceAccount.name -}}
{{- end -}}
{{- end -}}

{{/*
Image reference. digest wins over tag; tag defaults to the chart appVersion.
*/}}
{{- define "continuwuity.image" -}}
{{- $tag := default (printf "%s" .Chart.AppVersion) .Values.image.tag -}}
{{- if .Values.image.digest -}}
{{- printf "%s@%s" .Values.image.repository .Values.image.digest -}}
{{- else -}}
{{- printf "%s:%s" .Values.image.repository $tag -}}
{{- end -}}
{{- end -}}

{{/*
True/false string helpers (compare with `eq (include ...) "true"`).
usesConfig: the chart renders its <name>-config ConfigMap from
values.config. Config bodies are non-secret by construction (see the
ref-only gates below), so they live in ConfigMaps; the user-provided
existingConfigSecret/existingConfigMap variants mount instead.
mountsConfig: a config file gets mounted at all.
*/}}
{{- define "continuwuity.usesConfig" -}}
{{- if or .Values.existingConfigSecret .Values.existingConfigMap -}}
{{- print "false" -}}
{{- else if or .Values.monitoring.enabled .Values.turn.enabled .Values.livekit.enabled (not (empty (get .Values "config"))) -}}
{{- print "true" -}}
{{- else -}}
{{- print "false" -}}
{{- end -}}
{{- end -}}

{{- define "continuwuity.mountsConfig" -}}
{{- if or (eq (include "continuwuity.usesConfig" .) "true") .Values.existingConfigSecret .Values.existingConfigMap -}}
{{- print "true" -}}
{{- else -}}
{{- print "false" -}}
{{- end -}}
{{- end -}}

{{/*
Image reference for the ancillary (turn/livekit/jwt) images. Context: the
image values map with required repository, fallbackDefault for chart pins.
*/}}
{{- define "continuwuity.imageRef" -}}
{{- if .digest -}}
{{- printf "%s@%s" .repository .digest -}}
{{- else if .tag -}}
{{- printf "%s:%s" .repository .tag -}}
{{- else -}}
{{- printf "%s:latest" .repository -}}
{{- end -}}
{{- end -}}

{{/*
Hostname derived from livekit.publicURL ("https://livekit.example.com" ->
"livekit.example.com"). Empty when the URL is unset/malformed (validated).
*/}}
{{- define "continuwuity.livekitHostname" -}}
{{- regexFind "://([^/:?#]+)" (default "" .Values.livekit.publicURL) | trimPrefix "://" -}}
{{- end -}}

{{/*
Comma-separated homeserver list for lk-jwt-service: explicit
jwt.fullAccessHomeservers, else [config.server_name].
*/}}
{{- define "continuwuity.livekitHomeservers" -}}
{{- $hs := default (list) .Values.livekit.jwt.fullAccessHomeservers -}}
{{- if empty $hs -}}
{{- $cfgV := get .Values "config" | default dict -}}
{{- if hasKey $cfgV "server_name" -}}
{{- $n := index $cfgV "server_name" -}}
{{- if not (empty $n) -}}{{- list $n | join "," -}}{{- end -}}
{{- end -}}
{{- else -}}
{{- $hs | join "," -}}
{{- end -}}
{{- end -}}

{{/* ---------------------------------------------------------------------
Validation: fails the render with actionable messages. Emits nothing when OK.
Included at the top of the StatefulSet so it runs for every full render.
*/}}
{{- define "continuwuity.validate" -}}
{{- $hasNameEnv := false -}}
{{- range $e := .Values.extraEnv -}}
{{- $n := default "" (index $e "name") -}}
{{- if or (eq $n "CONTINUWUITY_SERVER_NAME") (eq $n "CONDUWUIT_SERVER_NAME") -}}
{{- $hasNameEnv = true -}}
{{- end -}}
{{- end -}}
{{- $cfgV := get .Values "config" | default dict -}}
{{- $cfgName := "" -}}
{{- if hasKey $cfgV "server_name" -}}
{{- $cfgName = index $cfgV "server_name" -}}
{{- end -}}
{{- $cfgHasName := not (empty $cfgName) -}}

{{- if and (not $cfgHasName) (not $hasNameEnv) (not .Values.existingConfigSecret) (empty .Values.extraEnvFrom) -}}
{{- fail "config.server_name is required: set it with --set config.server_name=example.com (or -f your values file). It becomes the Matrix server name used in all user/room IDs and cannot be changed later without wiping the database. Alternatives: set CONTINUWUITY_SERVER_NAME via extraEnv, provide an existingConfigSecret, or use extraEnvFrom." -}}
{{- end -}}

{{- if and .Values.ingress.enabled (empty .Values.ingress.hosts) -}}
{{- fail "ingress.enabled is true but ingress.hosts is empty. Add at least one host, e.g. --set ingress.hosts[0].host=matrix.example.com" -}}
{{- end -}}

{{- if .Values.gateway.enabled -}}
{{- if and .Values.gateway.wellKnown.enabled (empty .Values.gateway.wellKnown.hostnames) -}}
{{- fail "gateway.wellKnown.enabled is true but gateway.wellKnown.hostnames is empty. Set it to the base domain(s), e.g. [example.com]." -}}
{{- end -}}
{{- $mainRoute := not (empty .Values.gateway.hostnames) -}}
{{- $wkRoute := and .Values.gateway.wellKnown.enabled (not (empty .Values.gateway.wellKnown.hostnames)) -}}
{{- $hasExtra := not (empty .Values.gateway.additionalRoutes) -}}
{{- $lkRoute := and .Values.livekit.enabled .Values.livekit.gateway.enabled -}}
{{- if and (not $mainRoute) (not $wkRoute) (not $hasExtra) (not $lkRoute) -}}
{{- fail "gateway.enabled is true but no routes would be created: set gateway.hostnames (e.g. [matrix.example.com]), enable gateway.wellKnown, enable livekit, and/or provide gateway.additionalRoutes." -}}
{{- end -}}
{{- $parentName := default "" .Values.gateway.parentRef.name -}}
{{- if and (or $mainRoute $wkRoute $lkRoute) (empty $parentName) -}}
{{- fail "gateway.parentRef.name is required when the gateway is enabled. Set it to the name of the existing Gateway (e.g. envoy-external); namespace/sectionName can scope it further." -}}
{{- end -}}
{{- end -}}

{{- /* coturn validation */}}
{{- if .Values.turn.enabled -}}
{{- if empty .Values.turn.hostname -}}
{{- fail "turn.hostname is required when turn.enabled: the public DNS name of the TURN server (e.g. coturn.example.com), used to build config.turn_uris." -}}
{{- end -}}
{{- if not (empty .Values.turn.authSecret) -}}
{{- fail "turn.authSecret (inline) is removed - config objects are non-secret ConfigMaps. Point turn.authSecretRef.name at an existing Secret (e.g. `continuwuity-keys`)." -}}
{{- end -}}
{{- if empty .Values.turn.authSecretRef.name -}}
{{- fail "turn.authSecretRef.name is required when turn.enabled: an existing Secret holding the shared secret (config objects are ConfigMaps; secret material only travels by env/reference)." -}}
{{- end -}}
{{- if and .Values.turn.tls.enabled (empty .Values.turn.tls.certSecret) -}}
{{- fail "turn.tls.certSecret is required when turn.tls.enabled: an existing Secret with keys tls.crt/tls.key for TURN-over-TLS." -}}
{{- end -}}
{{- end -}}

{{- /* livekit validation */}}
{{- if .Values.livekit.enabled -}}
{{- $lkHost := include "continuwuity.livekitHostname" . -}}
{{- if or (empty .Values.livekit.publicURL) (empty $lkHost) -}}
{{- fail "livekit.publicURL is required when livekit.enabled and must look like https://livekit.example.com (scheme + host). It is served to clients as matrix_rtc foci livekit_service_url." -}}
{{- end -}}
{{- if empty .Values.livekit.key -}}
{{- fail "livekit.key is required when livekit.enabled — the API key name (a public identifier) from `docker run --rm livekit/livekit-server generate-keys`." -}}
{{- end -}}
{{- if not (empty .Values.livekit.secret) -}}
{{- fail "livekit.secret (inline) is removed - config objects are non-secret ConfigMaps. Point livekit.secretRef.name at an existing Secret (e.g. `continuwuity-keys`)." -}}
{{- end -}}
{{- if empty .Values.livekit.secretRef.name -}}
{{- fail "livekit.secretRef.name is required when livekit.enabled: an existing Secret holding the raw api secret (config objects are ConfigMaps; secret material only travels by env/reference)." -}}
{{- end -}}
{{- if and (not (empty .Values.livekit.configOverride)) (not (empty .Values.livekit.secretRef.name)) -}}
{{- fail "livekit: configOverride replaces the whole livekit.yaml, so livekit.secretRef cannot apply — inline the keys in your override, or drop configOverride and use secretRef." -}}
{{- end -}}
{{- if empty (include "continuwuity.livekitHomeservers" .) -}}
{{- fail "livekit.jwt.fullAccessHomeservers is required when livekit.enabled and config.server_name is not set in values (e.g. [example.com])." -}}
{{- end -}}
{{- end -}}

{{- /* LB-mode service exposure sanity */}}
{{- if and .Values.turn.enabled .Values.turn.service.exposeRelayPorts .Values.turn.hostNetwork -}}
{{- fail "turn.service.exposeRelayPorts only applies with turn.hostNetwork: false (otherwise the Service is not rendered). Unset it or switch networking mode." -}}
{{- end -}}
{{- if and .Values.turn.enabled .Values.turn.service.exposeRelayPorts (gt (add1 (sub (int .Values.turn.relayPortMax) (int .Values.turn.relayPortMin))) 300) -}}
{{- fail (printf "turn.service.exposeRelayPorts renders one Service port per relay port and is capped at 300: the current range %d-%d is too wide. Narrow turn.relayPortMin/Max (e.g. 50201-50300)." (int .Values.turn.relayPortMin) (int .Values.turn.relayPortMax)) -}}
{{- end -}}
{{- if and .Values.livekit.enabled .Values.livekit.service.exposeRtcPorts .Values.livekit.hostNetwork -}}
{{- fail "livekit.service.exposeRtcPorts only applies with livekit.hostNetwork: false. Unset it or switch networking mode." -}}
{{- end -}}
{{- if and .Values.livekit.enabled .Values.livekit.service.exposeRtcPorts (gt (add1 (sub (int .Values.livekit.rtc.udpPortEnd) (int .Values.livekit.rtc.udpPortStart))) 300) -}}
{{- fail (printf "livekit.service.exposeRtcPorts renders one Service port per rtc UDP port and is capped at 300: the current range %d-%d is too wide. Narrow livekit.rtc.udpPortStart/End (e.g. 50100-50200)." (int .Values.livekit.rtc.udpPortStart) (int .Values.livekit.rtc.udpPortEnd)) -}}
{{- end -}}

{{- /* coturn relay range must not collide with livekit's rtc UDP range */}}
{{- if and .Values.turn.enabled .Values.livekit.enabled -}}
{{- $tS := int .Values.turn.relayPortMin -}}
{{- $tE := int .Values.turn.relayPortMax -}}
{{- $lS := int .Values.livekit.rtc.udpPortStart -}}
{{- $lE := int .Values.livekit.rtc.udpPortEnd -}}
{{- if and (le $tS $lE) (le $lS $tE) -}}
{{- fail (printf "turn relay UDP range %d-%d overlaps livekit rtc UDP range %d-%d — both run with hostNetwork on a node. Set turn.relayPortMin: 50201 as upstream suggests (https://continuwuity.org/calls/turn, 'For LiveKit users') or narrow the livekit range." $tS $tE $lS $lE) -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/* ---------------------------------------------------------------------
TOML generation for values.config.

Contract: values.config is a map. String/int/float/bool/list keys render in
the current [global] table; nested maps render as nested TOML tables; maps
used as values inside lists/tables render as inline tables. nil/null keys
are skipped so a values file can keep documented-but-off keys. Output is
built by string concatenation so whitespace is always explicit.
*/}}

{{- define "continuwuity.tomlKey" -}}
{{- $k := toString . -}}
{{- if regexMatch "^[A-Za-z0-9_-]+$" $k -}}
{{- $k -}}
{{- else -}}
{{- toJson $k -}}
{{- end -}}
{{- end -}}

{{- define "continuwuity.tomlValue" -}}
{{- if kindIs "invalid" . -}}
{{- fail (print "continuwuity config: nil is not a valid TOML value inside a list/inline table; use a concrete value or delete that entry. Got: " (toString .)) -}}
{{- else if kindIs "string" . -}}
{{- toJson . -}}
{{- else if kindIs "float64" . -}}
{{- /* Helm's -f values loader surfaces ALL numbers as float64; integral
       values are rendered as TOML integers (port, sizes, counts), genuine
       fractions keep a decimal point. */ -}}
{{- $i := int64 . -}}
{{- if eq (float64 $i) . -}}
{{- toString $i -}}
{{- else -}}
{{- $s := toString . -}}
{{- if or (contains "." $s) (contains "e" $s) (contains "E" $s) -}}
{{- $s -}}
{{- else -}}
{{- printf "%s.0" $s -}}
{{- end -}}
{{- end -}}
{{- else if kindIs "map" . -}}
{{- include "continuwuity.tomlInlineTable" . -}}
{{- else if kindIs "slice" . -}}
{{- include "continuwuity.tomlArray" . -}}
{{- else -}}
{{- toString . -}}
{{- end -}}
{{- end -}}

{{- define "continuwuity.tomlArray" -}}
{{- $out := "[" -}}
{{- range $i, $el := . -}}
{{- if $i -}}
{{- $out = print $out ", " -}}
{{- end -}}
{{- $out = print $out (include "continuwuity.tomlValue" $el) -}}
{{- end -}}
{{- print $out "]" -}}
{{- end -}}

{{- define "continuwuity.tomlInlineTable" -}}
{{- $out := "{" -}}
{{- $n := 0 -}}
{{- range $k, $v := . -}}
{{- if kindIs "invalid" $v -}}
{{- else -}}
{{- if $n -}}
{{- $out = print $out ", " -}}
{{- end -}}
{{- $out = print $out (include "continuwuity.tomlKey" $k) " = " (include "continuwuity.tomlValue" $v) -}}
{{- $n = add1 $n -}}
{{- end -}}
{{- end -}}
{{- print $out "}" -}}
{{- end -}}

{{- define "continuwuity.tomlPath" -}}
{{- $out := "[" -}}
{{- range $i, $seg := . -}}
{{- if $i -}}
{{- $out = print $out "." -}}
{{- end -}}
{{- $out = print $out (include "continuwuity.tomlKey" (toString $seg)) -}}
{{- end -}}
{{- print $out "]" -}}
{{- end -}}

{{/*
 Renders the scalar keys of one table, then each nested sub-table with its
 header. Context: dict with prefix (list of segments) and data (map).
 Recursion is safe: depth matches arbitrary config nesting.
*/}}
{{- define "continuwuity.tomlTable" -}}
{{- $data := .data -}}
{{- $prefix := .prefix -}}
{{- $out := "" -}}
{{- range $k, $v := $data -}}
{{- if kindIs "invalid" $v -}}
{{- else if kindIs "map" $v -}}
{{- else -}}
{{- $out = print $out (include "continuwuity.tomlKey" (toString $k)) " = " (include "continuwuity.tomlValue" $v) "\n" -}}
{{- end -}}
{{- end -}}
{{- range $k, $v := $data -}}
{{- if and (kindIs "map" $v) (not (empty $v)) -}}
{{- $out = print $out "\n" (include "continuwuity.tomlPath" (concat $prefix (list $k))) "\n" (include "continuwuity.tomlTable" (dict "data" $v "prefix" (concat $prefix (list $k)))) -}}
{{- end -}}
{{- end -}}
{{- print $out -}}
{{- end -}}

{{/*
 The full continuwuity.toml body for the config Secret. If monitoring.enabled
 and the user has not set allow_prometheus_metrics themselves, it is injected.
*/}}
{{- define "continuwuity.requireNoOidcClientSecretInConfig" -}}
{{- /* The config body renders into a world-readable ConfigMap. Config
       options that carry SECRET material must travel via extraEnv +
       secretKeyRef (env vars override the file per upstream precedence).
       Gates the three known secret-bearing [global] options. */ -}}
{{- $c := .Values.config -}}
{{- if hasKey $c "registration_token" -}}
{{- fail "config.registration_token would end up in a ConfigMap - remove it and inject CONTINUWUITY_REGISTRATION_TOKEN via extraEnv + secretKeyRef." -}}
{{- end -}}
{{- if hasKey $c "turn_secret" -}}
{{- fail "config.turn_secret would end up in a ConfigMap - remove it; the turn secret is injected from turn.authSecretRef via CONTINUWUITY_TURN_SECRET." -}}
{{- end -}}
{{- if and (hasKey $c "oauth") (kindIs "map" (index $c "oauth")) (hasKey (index $c "oauth") "oidc") (kindIs "map" (index (index $c "oauth") "oidc")) -}}
{{- if hasKey (index (index $c "oauth") "oidc") "client_secret" -}}
{{- fail "config.oauth.oidc.client_secret would end up in a ConfigMap - remove it and inject CONTINUWUITY_OAUTH__OIDC_CLIENT_SECRET via extraEnv + secretKeyRef." -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "continuwuity.configToml" -}}
{{- include "continuwuity.requireNoOidcClientSecretInConfig" . -}}
{{- $cfg := get .Values "config" | default dict | deepCopy -}}
{{- if not (empty $cfg) -}}
{{- if and .Values.monitoring.enabled (not (hasKey $cfg "allow_prometheus_metrics")) -}}
{{- $_ := set $cfg "allow_prometheus_metrics" true -}}
{{- end -}}
{{- else if .Values.monitoring.enabled -}}
{{- $_ := set $cfg "allow_prometheus_metrics" true -}}
{{- end -}}
{{- /* coturn wiring: inject turn_uris/turn_secret when the user hasn't
       set those keys in config (a present key always wins). */ -}}
{{- if .Values.turn.enabled -}}
{{- if not (hasKey $cfg "turn_uris") -}}
{{- $uris := list (printf "turn:%s:%d?transport=udp" .Values.turn.hostname (int .Values.turn.listenPort)) (printf "turn:%s:%d?transport=tcp" .Values.turn.hostname (int .Values.turn.listenPort)) -}}
{{- if .Values.turn.tls.enabled -}}
{{- $uris = append $uris (printf "turns:%s:%d?transport=tcp" .Values.turn.hostname (int .Values.turn.tls.port)) -}}
{{- end -}}
{{- $_ := set $cfg "turn_uris" $uris -}}
{{- end -}}
{{- /* turn_secret travels only via the CONTINUWUITY_TURN_SECRET env var
       from turn.authSecretRef - never in the (ConfigMap) config body. */ -}}
{{- end -}}
{{- /* livekit wiring: inject matrix_rtc.foci pointing at publicURL when the
       user hasn't set foci themselves. */ -}}
{{- if .Values.livekit.enabled -}}
{{- $rtc := default dict (get $cfg "matrix_rtc") -}}
{{- if not (hasKey $rtc "foci") -}}
{{- $_ := set $rtc "foci" (list (dict "type" "livekit" "livekit_service_url" .Values.livekit.publicURL)) -}}
{{- $_ := set $cfg "matrix_rtc" $rtc -}}
{{- end -}}
{{- end -}}
{{- $body := "" -}}
{{- if not (empty $cfg) -}}
{{- $body = print "[global]\n" (include "continuwuity.tomlTable" (dict "data" $cfg "prefix" (list "global"))) -}}
{{- end -}}
{{- print $body -}}
{{- end -}}

{{/* ---------------------------------------------------------------------
Gateway API fragment builders (explicit string building, zero whitespace
guesswork). All fragments are indented relative to column 0 and get
nindent'ed by the caller.
*/}}

{{/*
 parentRefs entry. Context: gateway.parentRef values map.
*/}}
{{- define "continuwuity.gatewayParentRef" -}}
{{- $out := print "- group: " (default "gateway.networking.k8s.io" .group) "\n" -}}
{{- $out = print $out "  kind: " (default "Gateway" .kind) "\n" -}}
{{- $out = print $out "  name: " (quote (toString .name)) "\n" -}}
{{- with .namespace -}}
{{- $out = print $out "  namespace: " (quote (toString .)) "\n" -}}
{{- end -}}
{{- with .sectionName -}}
{{- $out = print $out "  sectionName: " (quote (toString .)) "\n" -}}
{{- end -}}
{{- print $out -}}
{{- end -}}

{{/*
 coturn turnserver.conf body for the turn config ConfigMap. Deterministic
 string building; the shared secret travels as the --static-auth-secret
 CLI argument via $(TURN_STATIC_AUTH_SECRET) env expansion - never here.
*/}}
{{- define "continuwuity.coturnConf" -}}
{{- $t := .Values.turn -}}
{{- $out := print "use-auth-secret\n" -}}
{{- $realm := $t.realm -}}
{{- if empty $realm -}}{{- $realm = $t.hostname -}}{{- end -}}
{{- $out = print $out "realm=" $realm "\n" -}}
{{- $out = print $out "listening-port=" (int $t.listenPort) "\n" -}}
{{- if $t.tls.enabled -}}
{{- $out = print $out "tls-listening-port=" (int $t.tls.port) "\n" -}}
{{- $out = print $out "cert=/tls/tls.crt\npkey=/tls/tls.key\n" -}}
{{- else -}}
{{- $out = print $out "no-tls\nno-dtls\n" -}}
{{- end -}}
{{- $out = print $out "min-port=" (int $t.relayPortMin) "\n" -}}
{{- $out = print $out "max-port=" (int $t.relayPortMax) "\n" -}}
{{- if not (empty $t.externalIP) -}}
{{- $out = print $out "external-ip=" $t.externalIP "\n" -}}
{{- end -}}
{{- if not (empty $t.listeningIP) -}}
{{- $out = print $out "listening-ip=" $t.listeningIP "\n" -}}
{{- end -}}
{{- $out = print $out "fingerprint\nno-cli\n" -}}
{{- if not (empty $t.extraConfig) -}}
{{- $out = print $out $t.extraConfig "\n" -}}
{{- end -}}
{{- print $out -}}
{{- end -}}

{{/*
 livekit.yaml body for the livekit config Secret, built as data and rendered
 with toYaml so escaping/typing is handled by Helm. Falls back to
 configOverride (a complete file) when set.
*/}}
{{- define "continuwuity.livekitConfig" -}}
{{- $lk := .Values.livekit -}}
{{- if not (empty $lk.configOverride) -}}
{{- print $lk.configOverride -}}
{{- else -}}
{{- $rtc := dict "tcp_port" (int $lk.rtc.tcpPort) "port_range_start" (int $lk.rtc.udpPortStart) "port_range_end" (int $lk.rtc.udpPortEnd) "use_external_ip" $lk.rtc.useExternalIP "enable_loopback_candidate" $lk.rtc.enableLoopbackCandidate -}}
{{- if not (empty $lk.rtc.externalIPs) -}}
{{- /* livekit-server >= 1.14: external_ip was removed; a pinned VIP is set
       via node_ip, and use_external_ip must be false for it to take
       effect (config-sample.yaml precedence). */ -}}
{{- $_ := set $rtc "node_ip" (index $lk.rtc.externalIPs 0) -}}
{{- $_ := set $rtc "use_external_ip" false -}}
{{- end -}}
{{- $cfg := dict "port" 7880 "bind_addresses" (list "") "rtc" $rtc "room" (dict "auto_create" $lk.room.autoCreate) -}}
{{- /* Keys are injected via the --keys CLI argument (env expansion from
       secretRef); never in the (ConfigMap) config body. */ -}}
{{- if not (empty $lk.redis) -}}
{{- $_ := set $cfg "redis" $lk.redis -}}
{{- end -}}
{{- toYaml $cfg -}}
{{- end -}}
{{- end -}}

{{/*
 One HTTPRoute rule. Context: dict with ctx, svcPort, paths (may be empty for
 a catch-all rule), requestTimeout, filters, timeouts, and optionally
 backendName (defaults to this chart's Service when unset).
*/}}
{{- define "continuwuity.gatewayRule" -}}
{{- $backend := default (include "continuwuity.fullname" .ctx) .backendName -}}
{{- $out := "" -}}
{{- if not (empty .paths) -}}
{{- $out = "- matches:\n" -}}
{{- range $p := .paths -}}
{{- $out = print $out "  - path:\n      type: PathPrefix\n      value: " (quote (toString $p)) "\n" -}}
{{- end -}}
{{- $out = print $out "  backendRefs:\n" -}}
{{- else -}}
{{- $out = "- backendRefs:\n" -}}
{{- end -}}
{{- $out = print $out "    - group: \"\"\n      kind: Service\n      name: " (quote $backend) "\n      port: " (toString .svcPort) "\n      weight: 1\n" -}}
{{- if not (empty .filters) -}}
{{- $out = print $out "  filters:\n" (toYaml .filters | trim | nindent 4) -}}
{{- end -}}
{{- if or (not (empty .requestTimeout)) (not (empty .timeouts)) -}}
{{- $out = print $out "  timeouts:\n" -}}
{{- if not (empty .requestTimeout) -}}
{{- $out = print $out "    request: " (quote (toString .requestTimeout)) "\n" -}}
{{- end -}}
{{- if not (empty .timeouts) -}}
{{- $out = print $out (toYaml .timeouts | trim | nindent 4) -}}
{{- end -}}
{{- end -}}
{{- print $out -}}
{{- end -}}
