{{/*
The Modern PAM chart's fullname, which the gateway needs to find its Services. It repeats the
subchart's rule: the full override if set, else the release name when it already holds the
name akeyless-modern-pam, else release-akeyless-modern-pam. The alias would give a mixed case name.
*/}}
{{- define "akeyless-gateway.modernPamFullname" -}}
{{- if .Values.modernPam.fullnameOverride -}}
{{- .Values.modernPam.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $name := default "akeyless-modern-pam" .Values.modernPam.nameOverride -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Where the gateway reaches the Modern PAM control API and web gate, the counterparts of the current bastion's two internal URLs.
The web console has one path. By default it is the gateway's proxy, which needs the second URL. Turning on
the Modern PAM ingress makes the ingress the path and leaves the gateway without the web URL, so the two never serve
the same console at once.
*/}}
{{- define "akeyless-gateway.modernPamGatewayConfig" }}
{{- $mp := .Values.modernPam }}
  - name: REMOTE_ACCESS_SSH_SERVICE_INTERNAL_URL
    value: "http://{{ include "akeyless-gateway.modernPamFullname" . }}.{{ .Release.Namespace }}.{{ include "akeyless-gateway.clusterSvcDomain" . }}:{{ $mp.control.port }}"
{{- if and $mp.web.enabled (not $mp.ingress.enabled) }}
  - name: REMOTE_ACCESS_WEB_SERVICE_INTERNAL_URL
    value: "http://{{ include "akeyless-gateway.modernPamFullname" . }}.{{ .Release.Namespace }}.{{ include "akeyless-gateway.clusterSvcDomain" . }}:{{ $mp.web.port }}"
{{- end }}
{{- end -}}
