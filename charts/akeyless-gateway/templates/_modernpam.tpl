{{/*
Where the gateway reaches the Modern PAM control API and web gate, the counterparts of the current bastion's two internal URLs.
The web console has one path. By default it is the gateway's proxy, which needs the second URL. Turning on
the Modern PAM ingress makes the ingress the path and leaves the gateway without the web URL, so the two never serve
the same console at once.
*/}}
{{- define "akeyless-gateway.modernPamGatewayConfig" }}
{{- $mp := .Values.modernPam }}
  - name: REMOTE_ACCESS_SSH_SERVICE_INTERNAL_URL
    value: "http://{{ include "sra.fullname" .Subcharts.modernPam }}.{{ .Release.Namespace }}.{{ include "akeyless-gateway.clusterSvcDomain" . }}:{{ $mp.control.port }}"
{{- if and $mp.web.enabled (not $mp.ingress.enabled) }}
  - name: REMOTE_ACCESS_WEB_SERVICE_INTERNAL_URL
    value: "http://{{ include "sra.fullname" .Subcharts.modernPam }}.{{ .Release.Namespace }}.{{ include "akeyless-gateway.clusterSvcDomain" . }}:{{ $mp.web.port }}"
{{- end }}
{{- end -}}

{{/*
The gateway Service's in-cluster origin, named by this chart's own fullname helper so its fullnameOverride and
nameOverride apply. Modern PAM reads it through the ConfigMap below, because a subchart never sees the parent's
values. Port 8000 serves TLS when the gateway's TLS setting is on, so the scheme follows it.
*/}}
{{- define "akeyless-gateway.serviceOrigin" -}}
{{- $scheme := ternary "https" "http" .Values.globalConfig.TLSConf.enabled -}}
{{- printf "%s://%s.%s.%s:%v" $scheme (include "akeyless-gateway.fullname" .) .Release.Namespace (include "akeyless-gateway.clusterSvcDomain" .) .Values.gateway.service.port -}}
{{- end -}}
