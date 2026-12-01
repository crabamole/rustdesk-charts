{{/*
Expand the name of the chart.
*/}}
{{- define "rustdesk.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Create a fully qualified app name.
*/}}
{{- define "rustdesk.fullname" -}}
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

{{/*
Chart name and version for helm.sh/chart label.
*/}}
{{- define "rustdesk.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Common labels applied to all resources.
*/}}
{{- define "rustdesk.labels" -}}
helm.sh/chart: {{ include "rustdesk.chart" .context }}
app.kubernetes.io/name: {{ .component }}
app.kubernetes.io/instance: {{ .context.Release.Name }}
{{- if .context.Chart.AppVersion }}
app.kubernetes.io/version: {{ .context.Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .context.Release.Service }}
{{- end -}}

{{/*
Selector labels for matching pods to deployments/services.
*/}}
{{- define "rustdesk.selectorLabels" -}}
app.kubernetes.io/name: {{ .component }}
app.kubernetes.io/instance: {{ .context.Release.Name }}
{{- end -}}

{{/*
Component fullname: <fullname>-<component>
*/}}
{{- define "rustdesk.componentName" -}}
{{- printf "%s-%s" (include "rustdesk.fullname" .context) .component -}}
{{- end -}}

{{/*
Whether OAuth2 is enabled (existingSecret provided or oidcMock enabled).
*/}}
{{- define "rustdesk.oauth2Enabled" -}}
{{- if or .Values.hbbs.oauth2.existingSecret (and .Values.oidcMock.enabled .Values.oidcMock.authorizeUrl) -}}
true
{{- end -}}
{{- end -}}

{{/*
Name of the Secret containing oauth2.toml.
*/}}
{{- define "rustdesk.oauth2SecretName" -}}
{{- if .Values.hbbs.oauth2.existingSecret -}}
{{- .Values.hbbs.oauth2.existingSecret -}}
{{- else -}}
{{- .Release.Name }}-hbbs-oauth2
{{- end -}}
{{- end -}}

{{/*
Pod imagePullSecrets from global.imagePullSecrets.
*/}}
{{- define "rustdesk.imagePullSecrets" -}}
{{- with .Values.global.imagePullSecrets }}
imagePullSecrets:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- end -}}

{{/*
Image reference with global registry override.
*/}}
{{- define "rustdesk.image" -}}
{{- $registry := .global.imageRegistry | default .image.registry -}}
{{- if $registry -}}
{{ $registry }}/{{ .image.repository }}:{{ .image.tag }}
{{- else -}}
{{ .image.repository }}:{{ .image.tag }}
{{- end -}}
{{- end -}}

{{/*
Fail on invalid database settings.
*/}}
{{- define "rustdesk.validateDatabase" -}}
{{- if .Values.postgresql.enabled -}}
{{- if or .Values.database.url .Values.database.existingSecret -}}
{{- fail "database.url/database.existingSecret must not be set when postgresql.enabled=true" -}}
{{- end -}}
{{- else if not (or .Values.database.url .Values.database.existingSecret) -}}
{{- fail "postgresql.enabled=false requires database.url or database.existingSecret" -}}
{{- end -}}
{{- end -}}

{{/*
Fail on 0.2.x values removed in 0.3.0, so a stale values file cannot silently
render with defaults (e.g. the bundled Postgres claim, whose size can't be
changed once the StatefulSet exists). Checked with hasKey so `false`/"" still
counts as set.
*/}}
{{- define "rustdesk.validateRemovedValues" -}}
{{- $removed := list "hbbs.persistence" "hbbs.databaseUrl" "hbbs.databaseUrlSecretName" "apiserver.enabled" "apiserver.databaseUrl" "apiserver.databaseUrlSecretName" -}}
{{- range $removed }}
{{- $parts := splitList "." . -}}
{{- $parent := index $parts 0 -}}
{{- $key := index $parts 1 -}}
{{- $parentValue := index $.Values $parent -}}
{{- if and $parentValue (hasKey $parentValue $key) -}}
{{- fail (printf "%s was removed in 0.3.0; see README.md 'Upgrading from 0.2.x'" .) -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Name of the Secret holding the bundled Postgres password.
*/}}
{{- define "rustdesk.postgresql.secretName" -}}
{{- .Values.postgresql.auth.existingSecret | default (include "rustdesk.componentName" (dict "context" . "component" "postgresql")) -}}
{{- end -}}

{{/*
Database env vars for an app container. Usage:
  env:
    {{- include "rustdesk.databaseEnv" (dict "context" $ "var" "DB_URL") | nindent 12 }}
Both apps call this, so they always point at the same database.
*/}}
{{- define "rustdesk.databaseEnv" -}}
{{- $ctx := .context -}}
{{- include "rustdesk.validateDatabase" $ctx -}}
{{- if $ctx.Values.postgresql.enabled -}}
{{- $host := include "rustdesk.componentName" (dict "context" $ctx "component" "postgresql") -}}
- name: DATABASE_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ include "rustdesk.postgresql.secretName" $ctx }}
      key: password
- name: {{ .var }}
  value: {{ printf "postgres://%s:$(DATABASE_PASSWORD)@%s:5432/%s" $ctx.Values.postgresql.auth.username $host $ctx.Values.postgresql.auth.database | quote }}
{{- else if $ctx.Values.database.existingSecret -}}
- name: {{ .var }}
  valueFrom:
    secretKeyRef:
      name: {{ $ctx.Values.database.existingSecret }}
      key: {{ $ctx.Values.database.existingSecretKey }}
{{- else -}}
- name: {{ .var }}
  valueFrom:
    secretKeyRef:
      name: {{ include "rustdesk.componentName" (dict "context" $ctx "component" "database") }}
      key: url
{{- end -}}
{{- end -}}

{{/*
Login is OIDC-only and the api-server refuses to start without a provider file.
*/}}
{{- define "rustdesk.validateOidc" -}}
{{- if and .Values.oidcMock.enabled (not .Values.oidcMock.authorizeUrl) -}}
{{- fail "oidcMock.authorizeUrl is required while oidcMock.enabled; set it, or set oidcMock.enabled: false when using your own IdP (hbbs.oauth2.existingSecret)" -}}
{{- end -}}
{{- if not (include "rustdesk.oauth2Enabled" .) -}}
{{- fail "login is OIDC-only: set hbbs.oauth2.existingSecret (your IdP; see README 'OIDC provider') or oidcMock.authorizeUrl (quickstart mock)" -}}
{{- end -}}
{{- end -}}

{{/*
Settings the web client and hbbs cannot work without.
*/}}
{{- define "rustdesk.validateClientSettings" -}}
{{- if hasKey .Values.hbbs "relayAddress" -}}
{{- fail "hbbs.relayAddress was removed: set publicHost instead (see UPGRADING.md)" -}}
{{- end -}}
{{- if not .Values.publicHost -}}
{{- fail "publicHost is required: the host[:port] clients reach the web client through (e.g. rustdesk.example.com)" -}}
{{- end -}}
{{- if .Values.webclient.env.RUSTDESK_KEY -}}
{{- fail "webclient.env.RUSTDESK_KEY is no longer used: the web client reads the public key from the keypair Secret; remove it" -}}
{{- end -}}
{{- range $k := list "ingress" "realIp" -}}
{{- if hasKey $.Values $k -}}{{- fail (printf "%s was removed: clients reach the servers through the Istio Gateway (see UPGRADING.md)" $k) -}}{{- end -}}
{{- end -}}
{{- if hasKey .Values.webclient "nginx" -}}{{- fail "webclient.nginx was removed: clients reach the servers through the Istio Gateway (see UPGRADING.md)" -}}{{- end -}}
{{- if not .Values.istio.gateway -}}{{- fail "istio.gateway is required: the <namespace>/<name> of the Istio Gateway clients connect through" -}}{{- end -}}
{{- if not .Values.trustedProxies -}}{{- fail "trustedProxies is required: CIDRs of the gateway pods and of any proxy in front of the gateway that sets X-Forwarded-For (never a TCP-only load balancer)" -}}{{- end -}}
{{- range $c := list "hbbs" "hbbr" "apiserver" -}}
{{- if hasKey (index $.Values $c "env") "TRUSTED_PROXIES" -}}{{- fail (printf "%s.env.TRUSTED_PROXIES: set trustedProxies instead" $c) -}}{{- end -}}
{{- end -}}
{{- range $c := list "hbbs" "apiserver" -}}
{{- if hasKey (index $.Values $c "env") "DEVICE_ADMISSION" -}}{{- fail (printf "%s.env.DEVICE_ADMISSION: set deviceAdmission instead" $c) -}}{{- end -}}
{{- end -}}
{{- range $k := list "ADMISSION_WEBHOOK_URL" "ADMISSION_WEBHOOK_KEY" -}}
{{- if hasKey $.Values.apiserver.env $k -}}{{- fail (printf "apiserver.env.%s: set deviceAdmission.webhook instead" $k) -}}{{- end -}}
{{- end -}}
{{- range $k := list "AUDIT_EXPORT_ENDPOINT" "AUDIT_EXPORT_HEADERS_DIR" "AUDIT_EXPORT_TLS_DIR" "POD_NAME" -}}
{{- if hasKey $.Values.apiserver.env $k -}}{{- fail (printf "apiserver.env.%s: set auditExport instead" $k) -}}{{- end -}}
{{- end -}}
{{- if and (not .Values.auditExport.endpoint) (or .Values.auditExport.headersSecret .Values.auditExport.caSecret) -}}
{{- fail "auditExport.headersSecret and auditExport.caSecret need auditExport.endpoint" -}}
{{- end -}}
{{- with .Values.deviceAdmission.webhook.url -}}
{{- if not $.Values.deviceAdmission.enabled -}}{{- fail "deviceAdmission.webhook needs deviceAdmission.enabled: true" -}}{{- end -}}
{{- if not $.Values.deviceAdmission.webhook.keySecret -}}{{- fail "deviceAdmission.webhook.keySecret is required when deviceAdmission.webhook.url is set" -}}{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Checks the keypair Secret when installing against a cluster (`lookup` is empty
when rendering offline). The namespace's default ServiceAccount tells an absent
Secret apart from offline rendering without cluster-wide permissions.
*/}}
{{- define "rustdesk.validateKeypair" -}}
{{- $name := .Values.keypair.secretName -}}
{{- $secret := lookup "v1" "Secret" .Release.Namespace $name -}}
{{- if $secret -}}
{{- $data := $secret.data | default dict -}}
{{- range list .Values.keypair.privateKeyKey .Values.keypair.publicKeyKey -}}
{{- if not (hasKey $data .) -}}
{{- fail (printf "keypair Secret %s has no key %q (see README 'Generate keypair')" $name .) -}}
{{- end -}}
{{- end -}}
{{- $pub := index $data .Values.keypair.publicKeyKey | b64dec | trim | b64dec -}}
{{- $priv := index $data .Values.keypair.privateKeyKey | b64dec | trim | b64dec -}}
{{- if or (ne (len $pub) 32) (ne (len $priv) 64) -}}
{{- fail (printf "keypair Secret %s: expected base64 ed25519 keys (32-byte public, 64-byte private); generate them with rustdesk-utils genkeypair" $name) -}}
{{- end -}}
{{- if ne (substr 32 64 $priv) $pub -}}
{{- fail (printf "keypair Secret %s: the public key does not belong to the private key" $name) -}}
{{- end -}}
{{- else if lookup "v1" "ServiceAccount" .Release.Namespace "default" -}}
{{- fail (printf "keypair Secret %s not found in namespace %s; create it first (see README 'Generate keypair')" $name .Release.Namespace) -}}
{{- end -}}
{{- end -}}

{{/*
Checks the admission webhook key Secret like the keypair Secret (offline
rendering skips it). Runs only when deviceAdmission.webhook.url is set.
*/}}
{{- define "rustdesk.validateWebhookKey" -}}
{{- if .Values.deviceAdmission.webhook.url -}}
{{- $name := .Values.deviceAdmission.webhook.keySecret -}}
{{- $secret := lookup "v1" "Secret" .Release.Namespace $name -}}
{{- if $secret -}}
{{- $data := $secret.data | default dict -}}
{{- range list "id_ed25519" "id_ed25519.pub" -}}
{{- if not (hasKey $data .) -}}
{{- fail (printf "admission webhook key Secret %s has no key %q (create it from `rustdesk-api admission keygen`)" $name .) -}}
{{- end -}}
{{- end -}}
{{- $pub := index $data "id_ed25519.pub" | b64dec | trim | b64dec -}}
{{- $priv := index $data "id_ed25519" | b64dec | trim | b64dec -}}
{{- if or (ne (len $pub) 32) (ne (len $priv) 64) -}}
{{- fail (printf "admission webhook key Secret %s: expected base64 ed25519 keys (32-byte public, 64-byte private); generate them with rustdesk-api admission keygen" $name) -}}
{{- end -}}
{{- if ne (substr 32 64 $priv) $pub -}}
{{- fail (printf "admission webhook key Secret %s: the public key does not belong to the private key" $name) -}}
{{- end -}}
{{- else if lookup "v1" "ServiceAccount" .Release.Namespace "default" -}}
{{- fail (printf "admission webhook key Secret %s not found in namespace %s; create it first (see README 'Admission webhook')" $name .Release.Namespace) -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Ingress-only NetworkPolicy for .component, accepting .port from .from (component
names) or, without .from, from anywhere; .extra adds more {port, from} rules.
*/}}
{{- define "rustdesk.networkPolicy" -}}
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: {{ include "rustdesk.componentName" (dict "context" .context "component" .component) }}
  labels:
    {{- include "rustdesk.labels" (dict "context" .context "component" .component) | nindent 4 }}
spec:
  podSelector:
    matchLabels:
      {{- include "rustdesk.selectorLabels" (dict "context" .context "component" .component) | nindent 6 }}
  policyTypes: [Ingress]
  ingress:
    {{- range prepend (.extra | default list) (dict "port" .port "from" .from) }}
    - ports:
        - port: {{ .port }}
      {{- if .from }}
      from:
        {{- range .from }}
        {{- if eq . "gateway" }}
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: {{ $.context.Values.istio.gatewayPods.namespace }}
          podSelector:
            matchLabels:
              {{- toYaml $.context.Values.istio.gatewayPods.labels | nindent 14 }}
        {{- else }}
        - podSelector:
            matchLabels:
              {{- include "rustdesk.selectorLabels" (dict "context" $.context "component" .) | nindent 14 }}
        {{- end }}
        {{- end }}
      {{- end }}
    {{- end }}
{{- end -}}

{{/*
Service account used by every pod.
*/}}
{{- define "rustdesk.serviceAccountName" -}}
{{- if .Values.serviceAccount.create -}}
{{- default (include "rustdesk.fullname" .) .Values.serviceAccount.name -}}
{{- else -}}
{{- default "default" .Values.serviceAccount.name -}}
{{- end -}}
{{- end -}}

{{/*
Spread a component's pods over nodes, without blocking scheduling when it can't.
*/}}
{{- define "rustdesk.topologySpread" -}}
topologySpreadConstraints:
  - maxSkew: 1
    topologyKey: kubernetes.io/hostname
    whenUnsatisfiable: ScheduleAnyway
    labelSelector:
      matchLabels:
        {{- include "rustdesk.selectorLabels" . | nindent 8 }}
{{- end -}}

{{/*
Public relay URLs hbbs hands out, one per hbbr pod: wss://<publicHost>/ws/relay/<n>
(ws:// when apiserver.env.PUBLIC_URL is plain http).
*/}}
{{/*
The api-server's PUBLIC_URL: apiserver.env.PUBLIC_URL, else https://<publicHost>.
*/}}
{{- define "rustdesk.publicUrl" -}}
{{- index (.Values.apiserver.env | default dict) "PUBLIC_URL" | default (printf "https://%s" .Values.publicHost) -}}
{{- end -}}

{{- define "rustdesk.relayUrls" -}}
{{- $publicUrl := include "rustdesk.publicUrl" . -}}
{{- $scheme := ternary "ws" "wss" (hasPrefix "http://" $publicUrl) -}}
{{- $urls := list -}}
{{- range $i := until (int .Values.hbbr.replicas) -}}
{{- $urls = append $urls (printf "%s://%s/ws/relay/%d" $scheme $.Values.publicHost $i) -}}
{{- end -}}
{{- join "," $urls -}}
{{- end -}}

{{/*
hbbr readiness URLs hbbs polls, in the same order as rustdesk.relayUrls.
*/}}
{{- define "rustdesk.relayChecks" -}}
{{- $name := include "rustdesk.componentName" (dict "context" . "component" "hbbr") -}}
{{- $urls := list -}}
{{- range $i := until (int .Values.hbbr.replicas) -}}
{{- $urls = append $urls (printf "http://%s-%d:21122/readyz" $name $i) -}}
{{- end -}}
{{- join "," $urls -}}
{{- end -}}

{{/*
Pod annotations: Istio sidecars off (the gateway reaches pods in plain text), then the
component's podAnnotations, then `extra` (checksums).
*/}}
{{- define "rustdesk.podAnnotations" -}}
{{- $a := merge (dict) (.extra | default dict) (index .context.Values .component "podAnnotations" | default dict) (dict "sidecar.istio.io/inject" "false") -}}
{{- toYaml $a -}}
{{- end -}}
