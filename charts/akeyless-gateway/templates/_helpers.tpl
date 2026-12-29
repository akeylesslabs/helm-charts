{{/* vim: set filetype=mustache: */}}
{{/*
Expand the name of the chart.
*/}}
{{- define "akeyless-gateway.name" -}}
    {{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "akeyless-gateway.fullname" -}}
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
Create chart name and version as used by the chart label.
*/}}
{{- define "akeyless-gateway.chart" -}}
    {{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "akeyless-gateway.namePrefix" -}}
{{- if .Values.gateway.namePrefix -}}
{{- .Values.gateway.namePrefix -}}
{{- else -}}
unified
{{- end -}}
{{- end -}}

{{/*
Check provided imagePullSecrets
*/}}
{{- define "akeyless-gateway.imagePullSecrets" -}}
  {{- if not (empty .Values.gateway.deployment.image.imagePullSecrets) }}
    imagePullSecrets:
      - name: {{ printf "%s" .Values.gateway.deployment.image.imagePullSecrets }}
  {{- end -}}
{{- end -}}
{{- define "cache.imagePullSecrets" -}}
  {{- if not (empty .Values.globalConfig.clusterCache.imagePullSecrets) }}
    imagePullSecrets:
      - name: {{ printf "%s" .Values.globalConfig.clusterCache.imagePullSecrets }}
  {{- end -}}
{{- end -}}
{{/*
Common labels
*/}}
{{- define "akeyless-gateway.labels" -}}
helm.sh/chart: {{ include "akeyless-gateway.chart" . }}
{{ include "akeyless-gateway.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: Helm
app.kubernetes.io/part-of: {{ include "akeyless-gateway.name" . }}
{{- end -}}

{{/*
Selector labels
*/}}
{{- define "akeyless-gateway.selectorLabels" -}}
app.kubernetes.io/name: {{ include "akeyless-gateway.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "akeyless-gateway.containerName" -}}
  {{- print "akeyless-gateway" -}}
{{- end -}}

{{/*
OpenShift Route metadata.name for a single rule.
Includes servicePort plus host/path identity so rules that share a port still
get distinct names. Sanitizes to DNS-1123 and keeps the result within 63 chars.
Usage: {{ include "akeyless-gateway.routeName" (dict "root" $ "rule" .) }}
*/}}
{{- define "akeyless-gateway.routeName" -}}
{{- $root := .root -}}
{{- $rule := .rule -}}
{{- $path := $rule.path | default $root.Values.gateway.route.path | default "/" -}}
{{- $base := $rule.servicePort -}}
{{- if or $rule.hostname (ne $path "/") -}}
{{- $identity := printf "%s|%s|%s" $rule.servicePort ($rule.hostname | default "") $path -}}
{{- $hostRaw := ($rule.hostname | default "") | lower | replace "." "-" -}}
{{- $hostSlug := regexReplaceAll "[^a-z0-9-]+" $hostRaw "-" | trimAll "-" -}}
{{- $pathRaw := $path | trimPrefix "/" | trimSuffix "/" | lower | replace "/" "-" -}}
{{- $pathSlug := regexReplaceAll "[^a-z0-9-]+" $pathRaw "-" | trimAll "-" -}}
{{- if $hostSlug -}}
{{- $base = printf "%s-%s" $base $hostSlug -}}
{{- end -}}
{{- if $pathSlug -}}
{{- $base = printf "%s-%s" $base $pathSlug -}}
{{- end -}}
{{- if gt (len $base) 40 -}}
{{- $base = printf "%s-%s" $rule.servicePort ($identity | sha256sum | trunc 8) -}}
{{- end -}}
{{- end -}}
{{- $suffix := printf "-%s" $base -}}
{{- printf "%s%s" (include "akeyless-gateway.fullname" $root | trunc (sub 63 (len $suffix) | int) | trimSuffix "-") $suffix -}}
{{- end -}}

{{/*
Gateway container image (repository:tag).
*/}}
{{- define "akeyless-gateway.gatewayImage" -}}
{{- $repository := "akeyless/gateway" -}}
{{- $tag := .Values.version | default .Values.gateway.deployment.image.tag | default .Chart.Annotations.gatewayVersion | default "latest" -}}
{{- if .Values.gateway.deployment.image.repository -}}
{{- $repository = .Values.gateway.deployment.image.repository -}}
{{- end -}}
{{- printf "%s:%s" $repository $tag -}}
{{- end -}}

{{/*
Create the name of the service account to use
*/}}
{{- define "akeyless-gateway.serviceAccountName" -}}
{{- if .Values.globalConfig.serviceAccount.create -}}
    {{ default (include "akeyless-gateway.fullname" .) .Values.globalConfig.serviceAccount.serviceAccountName }}
{{- else -}}
    {{ default "default" .Values.globalConfig.serviceAccount.serviceAccountName }}
{{- end -}}
{{- end -}}

{{/*
Get the Ingress TLS secret.
*/}}
{{- define "akeyless-gateway.ingressSecretTLSName" -}}
    {{- if .existingSecret -}}
        {{- printf "%s" .existingSecret -}}
    {{- else -}}
        {{- printf "%s-tls" .hostname -}}
    {{- end -}}
{{- end -}}

{{/*
Generate chart secret name
*/}}
{{- define "akeyless-gateway.secretName" -}}
    {{- if .Values.existingSecret -}}
        {{- printf "%s" .Values.existingSecret -}}
    {{- else -}}
        {{- printf "%s-conf-secret" $.Release.Name -}}
    {{- end -}}
{{- end -}}

{{- define "akeyless-gateway.clusterCacheImage" -}}
  {{- if .Values.globalConfig.clusterCache.image -}}
  {{- printf "image: %s:%s\n" (required "A valid .Values.globalConfig.clusterCache.image.repository entry required!" .Values.globalConfig.clusterCache.image.repository) (required "A valid .Values.globalConfig.clusterCache.image.tag entry required!" .Values.globalConfig.clusterCache.image.tag | toString)  -}}
  {{- printf "imagePullPolicy: %s" (.Values.globalConfig.clusterCache.image.imagePullPolicy | default "IfNotPresent"  | quote ) -}}
  {{- else -}}
  {{- printf "image: %s\n" ("public.ecr.aws/docker/library/redis:8.6.6-alpine" | quote) -}}
  {{- printf "imagePullPolicy: %s\n" ("IfNotPresent" | quote) -}}
  {{- end -}}
{{- end -}}

{{/* Define REDIS_MAXMEMORY as 80% of the pod's memory limit */}}
{{- define "akeyless-gateway.redisMaxmemory" -}}
{{- $memoryLimit := "" -}}
{{- if .Values.strictSecurityPolicy.enabled -}}
  {{- if and .Values.globalConfig.clusterCache.resources .Values.globalConfig.clusterCache.resources.limits .Values.globalConfig.clusterCache.resources.limits.memory -}}
    {{- $memoryLimit = .Values.globalConfig.clusterCache.resources.limits.memory | toString -}}
  {{- else -}}
    {{- $memoryLimit = .Values.strictSecurityPolicy.resources.limits.memory | toString -}}
  {{- end -}}
{{- else -}}
  {{- $memoryLimit = .Values.globalConfig.clusterCache.resources.limits.memory | toString -}}
{{- end -}}
{{- $memoryLimitBytes := 0 -}}
{{- if regexMatch "^[0-9]+$" $memoryLimit -}}
  {{- $memoryLimitBytes = $memoryLimit | mulf 1 -}} {{/* Direct byte value */}}
{{- else if regexMatch "^[0-9]+Gi$" $memoryLimit -}}
  {{- $memoryLimitBytes = (trimSuffix "Gi" $memoryLimit | mulf 1073741824) -}} {{/* GiB to bytes */}}
{{- else if regexMatch "^[0-9]+Mi$" $memoryLimit -}}
  {{- $memoryLimitBytes = (trimSuffix "Mi" $memoryLimit | mulf 1048576) -}} {{/* MiB to bytes */}}
{{- else if regexMatch "^[0-9]+[M]$" $memoryLimit -}}
    {{- $memoryLimitBytes = (trimSuffix "M" $memoryLimit | mulf 1048576) -}} {{/* Megabytes to bytes */}}
{{- else if regexMatch "^[0-9]+e[0-9]+$" $memoryLimit -}}
  {{- $memoryLimitBytes = $memoryLimit | mulf 1 -}} {{/* Handle scientific notation (e.g., 129e6) */}}
{{- else if regexMatch "^[0-9]+[kK]$" $memoryLimit -}}
  {{- $memoryLimitBytes = (trimSuffix "k" $memoryLimit | mulf 1024) -}} {{/* Kilobytes to bytes */}}
{{- else -}}
  {{- fail "Unsupported memory format" -}}
{{- end -}}
{{- $redisMaxmemory := $memoryLimitBytes | mulf 0.8 | floor -}}  {{/* Calculate 80% and round down */}}
{{- $redisMaxmemory | printf "%.0f" -}}  {{/* Print the value as an integer */}}
{{- end -}}

{{- define "akeyless-gateway.clusterCache.secretName" -}}
  {{- if empty .Values.globalConfig.clusterCache.cachePasswordExistingSecret }}
  {{- printf "%s-cache-secret" $.Release.Name -}}
  {{- else if not (empty .Values.globalConfig.clusterCache.cachePasswordExistingSecret) }}
    {{- printf "%s" .Values.globalConfig.clusterCache.cachePasswordExistingSecret }}
  {{- end }}
{{- end }}

{{- define "akeyless-gateway.clusterCache.enabled" -}}
{{- if or
  (eq .Values.globalConfig.gatewayAuth.gatewayAccessType "uid")
  (ne .Values.globalConfig.clusterCache.enabled false)
  .Values.cacheHA.enabled
-}}
true
{{- else -}}
false
{{- end -}}
{{- end -}}

{{- define "akeyless-gateway.clusterCache.refuseOwnedLabels" -}}
{{- range $key, $_ := (.userLabels | default dict) }}
{{- if hasKey $.ownedLabels $key }}
{{- fail (printf "globalConfig.clusterCache.%s.labels.%s is reserved: the chart sets this label on the cluster cache %s" $.object $key $.object) }}
{{- end }}
{{- end }}
{{- end }}

{{- define "akeyless-gateway.clusterCache.labels" -}}
name: {{ include "akeyless-gateway.clusterCache.SvcName" . }}
component: cache
{{- end }}

{{- define "akeyless-gateway.clusterCache.enableTls" -}}
  {{- if .Values.cacheHA.enabled -}}
    {{- and .Values.cacheHA.redis.tlsPort .Values.cacheHA.enabled -}}
  {{- else -}}
    {{- and .Values.globalConfig.clusterCache.enableTls (include "akeyless-gateway.clusterCache.enabled" .) -}}
  {{- end -}}
{{- end }}

{{- define "akeyless-gateway.clusterCache.pvcName" -}}
  {{- printf "%s-cache" (include "akeyless-gateway.fullname" .) }}
{{- end -}}

{{- define "akeyless-gateway.cache-ha.fullname" -}}
  {{- if .Values.cacheHA.enabled -}}
    {{- if contains .Values.cacheHA.nameOverride .Release.Name -}}
      {{- printf "%s" (.Release.Name | trunc 63 | trimSuffix "-") -}}
    {{- else -}}
      {{- printf "%s-%s" .Release.Name (.Values.cacheHA.nameOverride | default "cache-ha") -}}
    {{- end -}}
  {{- end -}}
{{- end -}}

{{- define "akeyless-gateway.clusterCache.generatedCacheTlsSecretName" -}}
{{- if .Values.cacheHA.enabled -}}
{{- printf "%s-crt" (include "akeyless-gateway.cache-ha.fullname" .) }}
{{- else -}}
{{- printf "%s-crt" (include "akeyless-gateway.fullname" .) }}
{{- end -}}
{{- end -}}

{{- define "akeyless-gateway.clusterCache.cacheTlsSecretName" -}}
{{- if .Values.cacheHA.enabled -}}
{{- printf "%s" (tpl .Values.cacheHA.tls.secretName .) }}
{{- else -}}
{{- default (include "akeyless-gateway.clusterCache.generatedCacheTlsSecretName" .) "" }}
{{- end -}}
{{- end -}}


{{- define "akeyless-gateway.clusterCache.SvcName" -}}
{{- printf "%s-cache-svc" (include "akeyless-gateway.fullname" .) -}}
{{- end -}}

{{- define "akeyless-gateway.clusterCache.cacheAddress" -}}
{{- $serviceName := (include "akeyless-gateway.clusterCache.SvcName" .) }}
{{- $port := 6379 }}
{{- if .Values.cacheHA.enabled -}}
{{- $serviceName = (include "redis-ha.fullname" .Subcharts.cacheHA) }}
{{- $port = .Values.cacheHA.redis.port }}
{{- if eq (include "akeyless-gateway.clusterCache.enableTls" .) "true" -}}
{{- $port = .Values.cacheHA.redis.tlsPort }}
{{- end -}}
{{- end -}}
{{- printf "%s.%s.svc:%v" $serviceName .Release.Namespace $port }}
{{- end -}}

{{- define "akeyless-gateway.clusterCache.sentinelAddress" -}}
{{- $port := .Values.cacheHA.sentinel.port }}
{{- $serviceName := (include "akeyless-gateway.clusterCache.SvcName" .) }}
{{- if eq (include "akeyless-gateway.clusterCache.enableTls" .) "true" -}}
{{- $port = .Values.cacheHA.sentinel.tlsPort }}
{{- end -}}
{{- if .Values.cacheHA.enabled -}}
{{- $serviceName = (include "redis-ha.fullname" .Subcharts.cacheHA) }}
{{- end -}}
{{- printf "%s.%s.svc:%v" $serviceName .Release.Namespace $port }}
{{- end -}}

{{- define "akeyless-gateway.clusterCache.tlsVolume" -}}
- name: cache-tls
  secret:
    secretName: {{ include "akeyless-gateway.clusterCache.cacheTlsSecretName" . }}
{{- end -}}

{{- define "akeyless-gateway.clusterCache.tlsVolumeMountPath" -}}
/opt/akeyless/cache/certs
{{- end -}}

{{- define "akeyless-gateway.clusterCache.tlsVolumeMounts" -}}
- name: cache-tls
  mountPath: {{ include "akeyless-gateway.clusterCache.tlsVolumeMountPath" . }}
  readOnly: true
{{- end -}}

{{- define "akeyless-gateway.customCA.extend" -}}
{{- if and .enabled (eq (.mode | default "extend") "extend") -}}true{{- end -}}
{{- end -}}

{{- define "akeyless-gateway.customCA.replace" -}}
{{- if and .enabled (eq (.mode | default "extend") "replace") -}}true{{- end -}}
{{- end -}}

{{- define "akeyless-gateway.customCA.gatewayTrustTaken" -}}
{{- $paths := list "/etc/ssl/certs" "/usr/local/share/ca-certificates" -}}
{{- $names := list "etc-ssl-certs" "usr-local-ca-certificates" -}}
{{- $taken := false -}}
{{- range .Values.gateway.deployment.extraVolumeMounts -}}
{{- if has (trimSuffix "/" (toString .mountPath)) $paths -}}{{- $taken = true -}}{{- end -}}
{{- end -}}
{{- if not .Values.gateway.deployment.readOnlyRootFilesystem -}}
{{- range .Values.gateway.deployment.extraVolumes -}}
{{- if has (toString .name) $names -}}{{- $taken = true -}}{{- end -}}
{{- end -}}
{{- end -}}
{{- if and (eq .Values.gateway.persistence.enabled true) (has (trimSuffix "/" (toString .Values.gateway.persistence.mountPath)) $paths) -}}{{- $taken = true -}}{{- end -}}
{{- if and .Values.gateway.secretsStore.enabled (has (trimSuffix "/" (toString .Values.gateway.secretsStore.mountPath)) $paths) -}}{{- $taken = true -}}{{- end -}}
{{- if $taken -}}true{{- end -}}
{{- end -}}

{{- define "akeyless-gateway.customCA.gatewayExtend" -}}
{{- if and (include "akeyless-gateway.customCA.extend" .Values.gateway.customCA) (not (include "akeyless-gateway.customCA.gatewayTrustTaken" .)) -}}true{{- end -}}
{{- end -}}

{{- define "akeyless-gateway.customCA.gatewayReplace" -}}
{{- if or (include "akeyless-gateway.customCA.replace" .Values.gateway.customCA) (and (include "akeyless-gateway.customCA.extend" .Values.gateway.customCA) (include "akeyless-gateway.customCA.gatewayTrustTaken" .)) -}}true{{- end -}}
{{- end -}}

{{- define "akeyless-gateway.customCA.sourceVolume" -}}
{{- $ca := .ca -}}
- name: {{ $ca.volumeName | quote }}
{{- if eq ($ca.volumeType | lower) "configmap" }}
  configMap:
    name: {{ $ca.volumeSourceName | required (printf "%s.volumeSourceName is required when %s.enabled is true" .key .key) | quote }}
{{- else if eq ($ca.volumeType | lower) "secret" }}
  secret:
    secretName: {{ $ca.volumeSourceName | required (printf "%s.volumeSourceName is required when %s.enabled is true" .key .key) | quote }}
{{- else }}
  {{- fail (printf "%s.volumeType must be either 'configmap' or 'secret', got %s" .key $ca.volumeType) }}
{{- end }}
{{- end -}}

{{- define "akeyless-gateway.customCA.replaceMount" -}}
- name: {{ .volumeName | quote }}
  mountPath: /etc/ssl/certs/ca-certificates.crt
  subPath: ca-certificates.crt
{{- end -}}

{{- define "akeyless-gateway.customCA.trustVolumes" -}}
- name: usr-local-ca-certificates
  emptyDir: {}
- name: etc-ssl-certs
  emptyDir: {}
{{- end -}}

{{- define "akeyless-gateway.customCA.trustVolumeMounts" -}}
- name: usr-local-ca-certificates
  mountPath: /usr/local/share/ca-certificates
- name: etc-ssl-certs
  mountPath: /etc/ssl/certs
{{- end -}}

{{- define "akeyless-gateway.customCA.initContainer" -}}
- name: custom-ca-trust
  image: {{ .image | quote }}
  imagePullPolicy: {{ .pullPolicy }}
  {{- with .securityContext }}
  {{- . | nindent 2 }}
  {{- end }}
  {{- with .resources }}
  resources:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  command:
    - /bin/sh
    - -ec
    - |
      src=/custom-ca/ca-certificates.crt
      if command -v awk >/dev/null 2>&1 && command -v openssl >/dev/null 2>&1; then
        work=/trust/usr-local-ca-certificates/.custom-ca-check
        mkdir -p "$work"
        tr -d '\r' < "$src" | awk -v d="$work" '/^-----BEGIN CERTIFICATE-----$/ { n++; f = d "/" n ".pem"; w = 1 } w { print > f } /^-----END CERTIFICATE-----$/ { if (w) close(f); w = 0 }'
        total=0
        good=0
        for f in "$work"/*.pem; do
          [ -e "$f" ] || continue
          total=$((total + 1))
          if openssl x509 -noout -in "$f" >/dev/null 2>&1; then
            good=$((good + 1))
          fi
        done
        rm -rf "$work"
        if [ "$good" -eq 0 ] || [ "$good" -lt "$total" ]; then
          echo "customCA: warning: ca-certificates.crt in {{ .ca.volumeType }} {{ .ca.volumeSourceName }} holds $total PEM certificates and $good parse; TLS clients skip the rest. Put each BEGIN and END marker on its own line." >&2
        fi
      fi
      cp -RP /etc/ssl/certs/. /trust/etc-ssl-certs/
      cp -RP /usr/local/share/ca-certificates/. /trust/usr-local-ca-certificates/
      cp /custom-ca/ca-certificates.crt /trust/usr-local-ca-certificates/custom-ca.crt
      printf '\n' >> /trust/etc-ssl-certs/ca-certificates.crt
      cat /custom-ca/ca-certificates.crt >> /trust/etc-ssl-certs/ca-certificates.crt
  volumeMounts:
    - name: {{ .ca.volumeName | quote }}
      mountPath: /custom-ca
      readOnly: true
    - name: usr-local-ca-certificates
      mountPath: /trust/usr-local-ca-certificates
    - name: etc-ssl-certs
      mountPath: /trust/etc-ssl-certs
{{- end -}}

{{- define "akeyless-gateway.clusterCache.password" }}
{{- /*### REDIS_PASS instead of REDIS_PASSWORD due to bc*/}}
  - name: REDIS_PASS
    valueFrom:
      secretKeyRef:
{{- if .Values.cacheHA.enabled }}
        name: {{ if .Values.cacheHA.existingSecret }}{{ tpl .Values.cacheHA.existingSecret . }}{{else}}{{ printf "%s" (include "akeyless-gateway.cache-ha.fullname" .) }}{{end}}
        key: {{ .Values.cacheHA.authKey }}
{{- else }}
        name: {{ include "akeyless-gateway.clusterCache.secretName" . }}
        key: cache-pass
{{- end -}}
{{- end -}}

{{- define "akeyless-gateway.enableScaleOutOnDisconnectedMode" -}}
{{- if eq (.Values.globalConfig.clusterCache.enableScaleOutOnDisconnectedMode) true -}}
true
{{- else -}}
false
{{- end -}}
{{- end -}}

{{- define "akeyless-gateway.useEncryptionKeyExistingSecret" -}}
{{- if or .Values.globalConfig.clusterCache.encryptionKeyExistingSecret .Values.cacheHA.encryptionKeyExistingSecret -}}
true
{{- else -}}
false
{{- end -}}
{{- end -}}

{{- define "akeyless-gateway.clusterCacheEncryptionKeySecret" -}}
    {{- if eq "true" (include "akeyless-gateway.useEncryptionKeyExistingSecret" .) -}}
        {{- if .Values.globalConfig.clusterCache.encryptionKeyExistingSecret -}}
            {{- .Values.globalConfig.clusterCache.encryptionKeyExistingSecret -}}
        {{- else -}}
            {{- .Values.cacheHA.encryptionKeyExistingSecret -}}
        {{- end -}}
    {{- else if (and
      (eq "true" (include "akeyless-gateway.enableScaleOutOnDisconnectedMode" .))
      (eq "true" (include "akeyless-gateway.clusterCache.enabled" .))
    ) -}}
      {{- printf "%s-cache-encryption-key" $.Release.Name -}}
    {{- end -}}
{{- end -}}

{{- define "akeyless-gateway.clusterCacheConfig" }}
  - name: USE_CLUSTER_CACHE
    value: "true"
  - name: REDIS_ADDR
    value: {{ include "akeyless-gateway.clusterCache.cacheAddress" . }}
  - name: ENABLE_CACHE_TLS
    value: {{ include "akeyless-gateway.clusterCache.enableTls" . | quote }}
  {{- if (eq "true" (include "akeyless-gateway.clusterCache.enableTls" . )) }}
  - name: CACHE_REDIS_CA_PATH
    value: "{{ printf "%s/%s" (include "akeyless-gateway.clusterCache.tlsVolumeMountPath" .) .Values.cacheHA.tls.caCertFile }}"
  - name: CACHE_REDIS_KEY_PATH
    value: "{{ printf "%s/%s" (include "akeyless-gateway.clusterCache.tlsVolumeMountPath" .) .Values.cacheHA.tls.keyFile }}"
  - name: CACHE_REDIS_CERT_PATH
    value: "{{ printf "%s/%s" (include "akeyless-gateway.clusterCache.tlsVolumeMountPath" .) .Values.cacheHA.tls.certFile }}"
  {{- end }}
  - name: STORE_CACHE_ENCRYPTION_KEY_TO_K8S_SECRETS
    value: {{ include "akeyless-gateway.enableScaleOutOnDisconnectedMode" . | quote }}
  {{- if eq "true" (include "akeyless-gateway.enableScaleOutOnDisconnectedMode" .) }}
  {{- $secretName := include "akeyless-gateway.clusterCacheEncryptionKeySecret" . }}
  {{- if $secretName }}
  - name: CACHE_ENCRYPTION_KEY_SECRET_NAME
    value: {{ $secretName | quote }}
  {{- end }}
  {{- end }}
  {{- include "akeyless-gateway.clusterCache.password" . }}
{{- end -}}
{{/*
Check customer fragment
*/}}

{{- define "akeyless-gateway.root.config.path" -}}
{{- if not .Values.gatewayRootMode }}
    {{- printf "/home/akeyless" -}}
{{- else }}
    {{- printf "/root" -}}
{{- end -}}
{{- end -}}

{{/*
Check gateway access-id
*/}}
{{- define "akeyless-gateway.gatewayAccessIdExist" -}}
    {{- if .Values.globalConfig.gatewayAuth.gatewayAccessId -}}
        {{ include "akeyless-gateway.secretName" . }}
    {{- else if .Values.globalConfig.gatewayAuth.gatewayCredentialsExistingSecret -}}
        {{- printf "%s" .Values.globalConfig.gatewayAuth.gatewayCredentialsExistingSecret -}}
    {{- end -}}
{{- end -}}

{{- define "akeyless-gateway.allowedAccessPermissionsExist" -}}
    {{- if .Values.globalConfig.allowedAccessPermissions -}}
        {{ include "akeyless-gateway.secretName" . }}
    {{- else if .Values.globalConfig.allowedAccessPermissionsExistingSecret -}}
        {{- printf "%s" .Values.globalConfig.allowedAccessPermissionsExistingSecret -}}
    {{- end -}}
{{- end -}}

{{/*
check gateway auth config
*/}}
{{- define "akeyless-gateway.akeylessGatewayAuthConfig" }}
  - name: GATEWAY_ACCESS_TYPE
    value: {{ .Values.globalConfig.gatewayAuth.gatewayAccessType }}
  {{- if not (eq (include "akeyless-gateway.gatewayAccessIdExist" .) "") }}
  - name: GATEWAY_ACCESS_ID
    valueFrom:
      secretKeyRef:
        name: {{ include "akeyless-gateway.gatewayAccessIdExist" . }}
        key: gateway-access-id
  {{- end }}
  {{- if eq .Values.globalConfig.gatewayAuth.gatewayAccessType "access_key" }}
  - name: GATEWAY_ACCESS_KEY
    valueFrom:
      secretKeyRef:
        name: {{ .Values.globalConfig.gatewayAuth.gatewayCredentialsExistingSecret }}
        key: gateway-access-key
  {{- end }}
  {{- if eq .Values.globalConfig.gatewayAuth.gatewayAccessType "alicloud" }}
  {{- $userSet := false }}
  {{- range .Values.globalConfig.env }}
  {{- if eq (toString .name) "ADMIN_ACCESS_ID_TYPE" }}
  {{- $userSet = true }}
  {{- end }}
  {{- end }}
  {{- if not $userSet }}
  - name: ADMIN_ACCESS_ID_TYPE
    value: alicloud
  {{- end }}
  {{- end }}
{{- end -}}

{{- define "akeyless-gateway.ClusterName" -}}
  {{- if .Values.globalConfig.clusterName }}
  - name: CLUSTER_NAME
    value: {{ .Values.globalConfig.clusterName }}
  {{- end }}
{{- end -}}


{{/*
Get serviceAccountName
*/}}
{{- define "akeyless-gateway.getServiceAccountName" -}}
    {{- if and (not .Values.globalConfig.serviceAccount.serviceAccountName) ( not .Values.globalConfig.serviceAccount.create )  }}
        {{- printf "default" -}}
    {{- else if not .Values.globalConfig.serviceAccount.serviceAccountName }}
        {{- printf "%s-akeyless-gateway" .Release.Name }}
    {{- else -}}
        {{- printf "%s" $.Values.globalConfig.serviceAccount.serviceAccountName }}
    {{- end -}}
{{- end -}}

{{- define "deployment.type" -}}
    {{- if .Values.gateway.deploymentType -}}
        {{- if eq .Values.gateway.deploymentType "DaemonSet" -}}
            {{- printf "DaemonSet" -}}
        {{- else -}}
            {{- printf "Deployment" -}}
        {{- end -}}
    {{- else -}}
        {{- printf "Deployment" -}}
    {{- end -}}
{{- end -}}

{{/*
Akeyless sra imagePullSecrets
*/}}
{{- define "akeyless-sra.imagePullSecrets" -}}
  {{- if not (empty .Values.sra.image.imagePullSecrets) }}
    imagePullSecrets:
      - name: {{ printf "%s" .Values.sra.image.imagePullSecrets }}
  {{- end -}}
{{- end -}}

{{/*
Akeyless sra web Common labels
*/}}

{{- define "akeyless-sra-web.labels" -}}
helm.sh/chart: {{ include "akeyless-gateway.chart" . }}
{{ include "akeyless-sra-web.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: Helm
app.kubernetes.io/part-of: {{ include "akeyless-gateway.name" . }}
{{- end -}}

{{/*
Selector web labels
*/}}

{{- define "akeyless-sra-web.selectorLabels" -}}
app.kubernetes.io/name: {{ (include "akeyless-gateway.name" .) | trunc 54 | trimSuffix "-" }}-sra-web
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{/*
Akeyless sra web Common labels
*/}}

{{- define "akeyless-sra-ssh.labels" -}}
helm.sh/chart: {{ include "akeyless-gateway.chart" . }}
{{ include "akeyless-sra-ssh.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: Helm
app.kubernetes.io/part-of: {{ include "akeyless-gateway.name" . }}
{{- end -}}

{{/*
Selector ssh labels
*/}}

{{- define "akeyless-sra-ssh.selectorLabels" -}}
app.kubernetes.io/name: {{ (include "akeyless-gateway.name" .) | trunc 54 | trimSuffix "-" }}-sra-ssh
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}
{{/*
Get the Ingress TLS secret.
*/}}
{{- define "web-access-sra.ingressSecretTLSName" -}}
    {{- if .Values.sra.webConfig.ingress.existingSecret -}}
        {{- printf "%s" .Values.sra.webConfig.ingress.existingSecret -}}
    {{- else -}}
        {{- printf "%s-tls" .Values.sra.webConfig.ingress.hostname -}}
    {{- end -}}
{{- end -}}

{{/*
Generate chart secret name
*/}}
{{- define "web-access-sra.secretName" -}}
{{ default (include "akeyless-gateway.fullname" .) }}
{{- end -}}

{{- define "akeyless-gateway-sra-ssh-service.selectorLabels" -}}
app.kubernetes.io/name: {{ (include "akeyless-gateway.name" .) | trunc 38 | trimSuffix "-" }}-gateway-sra-ssh-services
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "httpProxySettings" -}}
  {{- if .Values.globalConfig.httpProxySettings.http_proxy }}
  - name: HTTP_PROXY
    value: {{ .Values.globalConfig.httpProxySettings.http_proxy }}
  - name: http_proxy
    value: {{ .Values.globalConfig.httpProxySettings.http_proxy }}
  {{- end }}
  {{- if .Values.globalConfig.httpProxySettings.https_proxy }}
  - name: HTTPS_PROXY
    value: {{ .Values.globalConfig.httpProxySettings.https_proxy }}
  - name: https_proxy
    value: {{ .Values.globalConfig.httpProxySettings.https_proxy }}
  {{- end }}
  {{- if .Values.globalConfig.httpProxySettings.no_proxy }}
  - name: NO_PROXY
    value: {{ .Values.globalConfig.httpProxySettings.no_proxy }}
  - name: no_proxy
    value: {{ .Values.globalConfig.httpProxySettings.no_proxy }}
  {{- end }}
{{- end -}}

{{- define "akeyless-gateway.chartMetadata" }}
  - name: chart_name
    value: {{ .Chart.Name }}
  - name: chart_version
    value: {{ .Chart.Version }}
{{- end -}}

{{- define "akeyless-gateway.unifiedGatewayFlag" }}
  - name: UNIFIED_GATEWAY
    value: "true"
{{- end -}}

{{- define "akeyless-gateway.clusterSvcDomain" -}}
svc.{{ default "cluster.local" .Values.clusterDomain }}
{{- end -}}

{{- define "akeyless-gateway.unifiedGatewayConfig" }}
  {{ include "akeyless-gateway.unifiedGatewayFlag" . }}
  - name: GATEWAY_URL
    value: "http://{{ include "akeyless-gateway.fullname" . }}.{{ .Release.Namespace }}.{{ include "akeyless-gateway.clusterSvcDomain" . }}:8000"
  - name: INTERNAL_GATEWAY_API
    value: "http://{{ include "akeyless-gateway.fullname" . }}-internal.{{ .Release.Namespace }}.{{ include "akeyless-gateway.clusterSvcDomain" . }}:8080"
{{- end -}}

{{- define "akeyless-gateway.SraWebServiceConfig" }}
  - name: REMOTE_ACCESS_WEB_SERVICE_INTERNAL_URL
    value: "http://web-{{ include "akeyless-gateway.fullname" . }}.{{ .Release.Namespace }}.{{ include "akeyless-gateway.clusterSvcDomain" . }}:8888"
{{- end -}}

{{- define "akeyless-gateway.SraSshServiceConfig" }}
  - name: REMOTE_ACCESS_SSH_SERVICE_INTERNAL_URL
    value: "http://ssh-{{ include "akeyless-gateway.fullname" . }}-internal.{{ .Release.Namespace }}.{{ include "akeyless-gateway.clusterSvcDomain" . }}:9900"
{{- end -}}

{{- define "akeyless-gateway.unifiedGatewaySraWebConfig" }}
  {{ include "akeyless-gateway.unifiedGatewayConfig" . }}
  {{ include "akeyless-gateway.SraSshServiceConfig" . }}
  - name: REMOTE_ACCESS_SSH_ENDPOINT
    value: "ssh-{{ include "akeyless-gateway.fullname" . }}.{{ .Release.Namespace }}.{{ include "akeyless-gateway.clusterSvcDomain" . }}:{{ .Values.sra.sshConfig.service.port }}"
{{- end -}}

{{- define "akeyless-gateway.unifiedGatewaySraGatewayConfig" }}
  {{ include "akeyless-gateway.SraWebServiceConfig" . }}
  {{ include "akeyless-gateway.SraSshServiceConfig" . }}
{{- end -}}


{{- define "akeyless-sra-ssh.webNamePrefix" -}}
{{- if .Values.sra.webConfig.namePrefix -}}
{{- .Values.sra.webConfig.namePrefix -}}
{{- else -}}
web
{{- end -}}
{{- end -}}


{{- define "akeyless-sra-ssh.sshNamePrefix" -}}
{{- if .Values.sra.sshConfig.namePrefix -}}
{{- .Values.sra.sshConfig.namePrefix -}}
{{- else -}}
ssh
{{- end -}}
{{- end -}}

{{/*
Strict Security Policy - Pod-level securityContext
Renders pod-level securityContext when strictSecurityPolicy.enabled is true
Usage: {{ include "akeyless-gateway.strictPodSecurityContext" . }}
*/}}
{{- define "akeyless-gateway.strictPodSecurityContext" -}}
{{- if .Values.strictSecurityPolicy.enabled }}
securityContext:
  runAsNonRoot: true
  runAsUser: 1001
  runAsGroup: 1001
  fsGroup: 1001
  seccompProfile:
    type: RuntimeDefault
{{- end -}}
{{- end -}}

{{/*
Strict Security Policy - Container-level securityContext
Renders container-level securityContext when strictSecurityPolicy.enabled is true
Usage: {{ include "akeyless-gateway.strictContainerSecurityContext" . }}
*/}}
{{- define "akeyless-gateway.strictContainerSecurityContext" -}}
{{- if .Values.strictSecurityPolicy.enabled }}
securityContext:
  runAsNonRoot: true
  runAsUser: 1001
  runAsGroup: 1001
  allowPrivilegeEscalation: false
  capabilities:
    drop:
      - ALL
  readOnlyRootFilesystem: false
{{- end -}}
{{- end -}}

{{/*
Strict Security Policy - Resource limits
Renders resource requests/limits when strictSecurityPolicy.enabled is true
Falls back to provided resources if they exist
Usage: {{ include "akeyless-gateway.strictResources" (dict "resources" .Values.gateway.resources "context" .) }}
*/}}
{{- define "akeyless-gateway.strictResources" -}}
{{- $resources := .resources -}}
{{- $context := .context -}}
{{- if $context.Values.strictSecurityPolicy.enabled }}
{{- if or (empty $resources) (and (not $resources.requests) (not $resources.limits)) }}
requests:
  cpu: {{ $context.Values.strictSecurityPolicy.resources.requests.cpu | quote }}
  memory: {{ $context.Values.strictSecurityPolicy.resources.requests.memory | quote }}
limits:
  cpu: {{ $context.Values.strictSecurityPolicy.resources.limits.cpu | quote }}
  memory: {{ $context.Values.strictSecurityPolicy.resources.limits.memory | quote }}
{{- else }}
{{- toYaml $resources }}
{{- end }}
{{- else }}
{{- toYaml $resources }}
{{- end -}}
{{- end -}}

{{/*
SSH Bastion Phase A - Narrow capability set
For SRA SSH only - minimum caps needed for mount/mknod/adduser operations and session teardown
Usage: {{ include "akeyless-gateway.sshBastionPhaseACaps" . }}
*/}}
{{- define "akeyless-gateway.sshBastionPhaseACaps" -}}
capabilities:
  drop:
    - ALL
  add:
    - SYS_CHROOT     # sshd privilege separation: chroot("/run/sshd") [preauth]
    - AUDIT_WRITE    # sshd session: linux_audit_write_entry after pubkey auth
    - SYS_ADMIN      # Required for mount --bind /dev/pts
    - MKNOD          # Required for mknod device nodes in jail
    - DAC_OVERRIDE   # Required for adduser/deluser/jail permissions
    - CHOWN          # Required by adduser + chroot setup
    - SETUID         # Required by adduser + chroot setup
    - SETGID         # Required by adduser + chroot setup
    - FOWNER         # Required by adduser + chroot setup
    - KILL           # Required to stop session processes on kickout and disconnect
{{- end -}}

{{/*
SRA Web — always rootless (UID 1001). Bastion image default USER; not gated on strictSecurityPolicy.
*/}}
{{- define "akeyless-sra-web.podSecurityContext" -}}
securityContext:
  runAsNonRoot: true
  runAsUser: 1001
  runAsGroup: 1001
  fsGroup: 1001
  seccompProfile:
    type: RuntimeDefault
{{- end -}}

{{- define "akeyless-sra-web.containerSecurityContext" -}}
securityContext:
  runAsNonRoot: true
  runAsUser: 1001
  runAsGroup: 1001
  allowPrivilegeEscalation: false
  capabilities:
    drop:
      - ALL
  readOnlyRootFilesystem: {{ .Values.sra.webConfig.deployment.readOnlyRootFilesystem | default false }}
{{- end -}}

{{- define "akeyless-sra-web.writablePaths" -}}
seeded:
  - /etc/guacamole
  - /home/akeyless
  - /opt/tomcat/webapps
  - /portal/static
  - /var/lib/postgresql/14/portal
empty:
  - /opt/tomcat/logs
  - /opt/tomcat/temp
  - /opt/tomcat/work
  - /run/postgresql
  - /shared-folder
  - /tmp
  - /var/lib/php/sessions
  - /var/log/postgresql
{{- end -}}

{{- define "akeyless-sra-web.writablePathsInitContainer" -}}
{{- $paths := include "akeyless-sra-web.writablePaths" . | fromYaml -}}
- name: writable-paths
  image: "{{ include "akeyless-sra.image" . }}"
  imagePullPolicy: {{ .Values.sra.image.pullPolicy }}
  {{- include "akeyless-sra-web.containerSecurityContext" . | nindent 2 }}
  resources:
    {{- include "akeyless-gateway.containerResources" (dict "resources" .Values.sra.webConfig.resources "strict" .Values.strictSecurityPolicy) | nindent 4 }}
  command:
    - /bin/sh
    - -ec
    - |
      for path in {{ join " " $paths.seeded }}; do
        rm -rf "/writable$path"
        mkdir -p "/writable$path"
        cp -a "$path/." "/writable$path/"
      done
      for path in {{ join " " $paths.empty }}; do
        mkdir -p "/writable$path"
      done
      chmod 0700 /writable/var/lib/postgresql/14/portal
  volumeMounts:
    - name: writable-paths
      mountPath: /writable
{{- end -}}

{{- define "akeyless-sra-web.writablePathsVolumeMounts" -}}
{{- $paths := include "akeyless-sra-web.writablePaths" . | fromYaml -}}
{{- range concat $paths.seeded $paths.empty }}
- name: writable-paths
  mountPath: {{ . }}
  subPath: {{ trimPrefix "/" . }}
{{- end }}
{{- end -}}

{{/*
SRA SSH — Phase A only (root + narrow caps). Non-root SSH deferred to a follow-up epic.
*/}}
{{- define "akeyless-sra-ssh.podSecurityContext" -}}
securityContext:
  runAsUser: 0
  runAsGroup: 0
{{- end -}}

{{- define "akeyless-sra-ssh.containerSecurityContext" -}}
securityContext:
  allowPrivilegeEscalation: true
  # The SSH bastion sets up a per-session chroot jail and bind-mounts /dev/pts, which requires the
  # mount syscall. On nodes with AppArmor enabled, the default container profile blocks mount even
  # when CAP_SYS_ADMIN is granted, so the bastion runs AppArmor-unconfined. Requires Kubernetes 1.30+;
  # on older clusters use the container.apparmor.security.beta.kubernetes.io annotation instead.
  appArmorProfile:
    type: Unconfined
  {{- include "akeyless-gateway.sshBastionPhaseACaps" . | nindent 2 }}
{{- end -}}

{{/*
Validate no plaintext secrets in env when strict security policy is enabled
Usage: {{ include "akeyless-gateway.validateNoPlaintextSecrets" . }}
*/}}
{{- define "akeyless-gateway.validateNoPlaintextSecrets" -}}
{{- if .Values.strictSecurityPolicy.enabled }}
  {{- $sensitivePattern := "(?i)(token|key|password|secret|credential)" -}}
  {{- $allowPlaintextEnvNames := list "AKEYLESS_URL" "SRA_RECORDING_CAPTURE_KEYSTROKES" -}}
  {{- range .Values.globalConfig.env }}
    {{- if and (regexMatch $sensitivePattern .name) (not .valueFrom) (not (has .name $allowPlaintextEnvNames)) }}
      {{- fail (printf "strictSecurityPolicy.enabled: detected potential secret '%s' in globalConfig.env. Use secretKeyRef or existingSecret instead" .name) }}
    {{- end }}
  {{- end }}
  {{- range .Values.sra.env }}
    {{- if and (regexMatch $sensitivePattern .name) (not .valueFrom) (not (has .name $allowPlaintextEnvNames)) }}
      {{- fail (printf "strictSecurityPolicy.enabled: detected potential secret '%s' in sra.env. Use secretKeyRef or existingSecret instead" .name) }}
    {{- end }}
  {{- end }}
  {{- with .Values.modernPam }}
  {{- $mp := . }}
  {{- /* The bundled chart still maps env to extraEnv, so a value under env reaches the pod and is scanned too. */}}
  {{- range $list := list "extraEnv" "env" }}
  {{- range (index $mp $list | default list) }}
    {{- if and (regexMatch $sensitivePattern .name) (not .valueFrom) (not (has .name $allowPlaintextEnvNames)) }}
      {{- fail (printf "strictSecurityPolicy.enabled: detected potential secret '%s' in modernPam.%s. Use secretKeyRef or existingSecret instead" .name $list) }}
    {{- end }}
  {{- end }}
  {{- end }}
  {{- end }}
{{- end }}
{{- end -}}

{{- define "akeyless-gateway.containerSecurityContext" -}}
{{- if or .Values.gateway.deployment.containerSecurityContext .Values.strictSecurityPolicy.enabled .Values.gateway.deployment.readOnlyRootFilesystem -}}
securityContext:
  {{- if .Values.strictSecurityPolicy.enabled }}
  runAsNonRoot: true
  runAsUser: 1001
  runAsGroup: 1001
  allowPrivilegeEscalation: false
  capabilities:
    drop:
      - ALL
  readOnlyRootFilesystem: {{ .Values.gateway.deployment.readOnlyRootFilesystem }}
  {{- else }}
  {{- with .Values.gateway.deployment.containerSecurityContext }}
  {{- toYaml . | nindent 2 }}
  {{- end }}
  {{- if .Values.gateway.deployment.readOnlyRootFilesystem }}
  readOnlyRootFilesystem: true
  {{- end }}
  {{- end }}
{{- end }}
{{- end -}}

{{- define "akeyless-sra.image" -}}
{{ .Values.sra.image.repository | default "akeyless/zero-trust-bastion" }}:{{ .Values.sra.image.tag | default .Chart.Annotations.sraVersion }}
{{- end -}}

{{- define "akeyless-sra.customCA.initSecurityContext" -}}
securityContext:
  allowPrivilegeEscalation: false
  capabilities:
    drop:
      - ALL
{{- end -}}

{{- define "akeyless-gateway.containerResources" -}}
{{- $r := .resources | default dict -}}
{{- if .strict.enabled -}}
requests:
{{- if $r.requests }}
  {{- toYaml $r.requests | nindent 2 }}
{{- else }}
  cpu: {{ .strict.resources.requests.cpu | quote }}
  memory: {{ .strict.resources.requests.memory | quote }}
{{- end }}
limits:
{{- if $r.limits }}
  {{- toYaml $r.limits | nindent 2 }}
{{- else }}
  cpu: {{ .strict.resources.limits.cpu | quote }}
  memory: {{ .strict.resources.limits.memory | quote }}
{{- end }}
{{- else -}}
{{- toYaml .resources -}}
{{- end -}}
{{- end -}}

{{- define "akeyless-gateway.customCA.initResources" -}}
{{- if .ca.resources -}}
{{- toYaml .ca.resources -}}
{{- else -}}
{{- include "akeyless-gateway.containerResources" (dict "resources" .resources "strict" .strict) -}}
{{- end -}}
{{- end -}}
