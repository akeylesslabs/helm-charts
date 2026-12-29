{{/*
The name objects get when nothing overrides it. Fixed rather than .Chart.Name, which is the
alias when a parent chart bundles this one under another name, and an alias may not be DNS-1123.
*/}}
{{- define "sra.defaultName" -}}akeyless-modern-pam{{- end -}}

{{/* Chart name, overridable. */}}
{{- define "sra.name" -}}
{{- default (include "sra.defaultName" .) .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "sra.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- include "sra.releaseScopedName" (dict "release" .Release.Name "name" (default (include "sra.defaultName" .) .Values.nameOverride)) -}}
{{- end -}}
{{- end -}}

{{/* The fullname rule for a given chart name. Arguments: release, name. */}}
{{- define "sra.releaseScopedName" -}}
{{- if contains .name .release -}}
{{- .release | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .release .name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}

{{/*
Every value is quoted. A release named n, y, no, yes, on or off is a YAML 1.1
boolean, so an unquoted release name renders a label the Kubernetes decoder
rejects, and the error it reports names neither the label nor the release.
*/}}
{{- define "sra.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" | quote }}
{{ include "sra.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service | quote }}
{{- end -}}

{{- define "sra.selectorLabels" -}}
app.kubernetes.io/name: {{ include "sra.name" . | quote }}
app.kubernetes.io/instance: {{ .Release.Name | quote }}
{{- end -}}

{{/*
The bastion container's name, which operators type in kubectl logs and exec. It
is fixed rather than derived from nameOverride, so a parent chart's override
cannot change what those commands need.
*/}}
{{- define "sra.containerName" -}}akeyless-modern-pam{{- end -}}

{{- define "sra.serviceAccountName" -}}
{{- if .Values.serviceAccount.create -}}
{{- default (include "sra.fullname" .) .Values.serviceAccount.name -}}
{{- else -}}
{{- default "default" .Values.serviceAccount.name -}}
{{- end -}}
{{- end -}}

{{/* The host key Secret's name for a fullname. Argument: the fullname. */}}
{{- define "sra.hostKeySecretFor" -}}
{{- printf "%s-hostkey" . -}}
{{- end -}}

{{- define "sra.hostKeySecretName" -}}
{{- default (include "sra.hostKeySecretFor" (include "sra.fullname" .)) .Values.ssh.hostKey.existingSecret -}}
{{- end -}}

{{/*
Names this chart had before, in the order they are preferred: bundled in the gateway chart, where it
was named modern-pam, then standalone. A release moved from standalone into the gateway chart holds
both, and the gateway's is the key its clients met last.
*/}}
{{- define "sra.previousChartNames" -}}modern-pam sra{{- end -}}

{{/*
The Secret an earlier chart name generated for this release, when no Secret under the current name
exists yet, or nothing. The hook copies it to the current name once, so the identity survives the
rename and later upgrades never search again. It must carry this release's instance and name labels
and hold the key, so another release's Secret that happens to match the name is never taken.
*/}}
{{- define "sra.adoptedHostKeySecret" -}}
{{- if and (include "sra.sshServed" $) (not .Values.ssh.hostKey.existingSecret) -}}
{{- $current := include "sra.hostKeySecretName" . -}}
{{- $picked := "" -}}
{{- if not (include "sra.lookupSecret" (dict "root" . "name" $current) | fromJson) -}}
{{- range $chartName := splitList " " (include "sra.previousChartNames" $) -}}
{{- $candidate := include "sra.hostKeySecretFor" (include "sra.releaseScopedName" (dict "release" $.Release.Name "name" $chartName)) -}}
{{- if and (not $picked) (ne $candidate $current) -}}
{{- $secret := include "sra.lookupSecret" (dict "root" $ "name" $candidate) | fromJson -}}
{{- $labels := dig "metadata" "labels" (dict) $secret -}}
{{- if and (hasKey (get $secret "data" | default dict) $.Values.ssh.hostKey.key) (eq (get $labels "app.kubernetes.io/instance") $.Release.Name) (eq (get $labels "app.kubernetes.io/name") $chartName) -}}
{{- $picked = $candidate -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- $picked -}}
{{- end -}}
{{- end -}}

{{/*
The SSH Service's name, one place rather than the suffix typed again at every
call site. service.yaml and NOTES.txt used to repeat the suffix as literal string
concatenation, which is one contributor's memory away from a Service the notes
never mention, or notes that name one which does not exist.
*/}}
{{- define "sra.sshServiceName" -}}
{{- printf "%s-ssh" (include "sra.fullname" .) -}}
{{- end -}}

{{- define "sra.webPortName" -}}web{{- end -}}

{{/*
A Service name is a DNS label of at most 63 characters, and the SSH Service adds a suffix after the
fullname is trimmed to 63, so a long release name renders a name the API server refuses
at install. Refused here instead, naming the longest release name this chart's name leaves room for.
*/}}
{{- define "sra.validateNameLength" -}}
{{- $limit := 63 -}}
{{- $longest := include "sra.sshServiceName" . -}}
{{- if and (include "sra.sshServed" .) (gt (len $longest) $limit) -}}
{{- if .Values.fullnameOverride -}}
{{- fail (printf "fullnameOverride makes the Service name %s %d characters, past the %d Kubernetes allows. Use a fullnameOverride of at most %d characters." $longest (len $longest) $limit (sub $limit (sub (len $longest) (len (include "sra.fullname" .))))) -}}
{{- else -}}
{{- $name := default (include "sra.defaultName" .) .Values.nameOverride -}}
{{- $budget := sub $limit (len (printf "-%s-ssh" $name)) -}}
{{- fail (printf "the release name %s is %d characters, which makes the Service name %s %d characters, past the %d Kubernetes allows. With the name %s a release name may be at most %d characters." .Release.Name (len .Release.Name) $longest (len $longest) $limit $name $budget) -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
The SSH gate is served only with a CA public key, which the binary treats as its on switch.
Every template that publishes or mounts for the gate asks this, so ssh.enabled without a key
renders no SSH port, Service or host key, and Portal sessions are unaffected.
*/}}
{{- define "sra.sshServed" -}}
{{- if and .Values.ssh.enabled .Values.ssh.caPublicKey -}}true{{- end -}}
{{- end -}}

{{/*
Each listener binds its own port, and the process exits when a second bind on
one port fails. The Ingress also relies on the web port never being the
control API's.
*/}}
{{- define "sra.validatePorts" -}}
{{- $seen := dict (toString .Values.control.port) "control.port" -}}
{{- $gates := list -}}
{{- if (include "sra.sshServed" $) }}{{ $gates = append $gates (list "ssh.port" .Values.ssh.port) }}{{ end -}}
{{- if .Values.web.enabled }}{{ $gates = append $gates (list "web.port" .Values.web.port) }}{{ end -}}
{{- if .Values.guacd.enabled }}{{ $gates = append $gates (list "guacd.port" .Values.guacd.port) }}{{ end -}}
{{- range $gates -}}
{{- $name := index . 0 -}}
{{- $port := toString (index . 1) -}}
{{- if hasKey $seen $port -}}
{{- fail (printf "%s and %s are both %s. Each listener needs its own port, or the second bind fails and the process exits." (get $seen $port) $name $port) -}}
{{- end -}}
{{- $_ := set $seen $port $name -}}
{{- end -}}
{{- end -}}

{{- define "sra.ingressTLSSecretName" -}}
{{- default (printf "%s-tls" .hostname) .existingSecret -}}
{{- end -}}

{{/*
The probe keys a values file may set. Picked rather than merged, so what a
probe checks stays fixed even when schema validation is skipped. Kubernetes
requires a liveness successThreshold of 1, so only readiness takes one.
*/}}
{{- define "sra.livenessProbeTimings" -}}
{{- pick (default (dict) .Values.livenessProbe) "initialDelaySeconds" "periodSeconds" "timeoutSeconds" "failureThreshold" | toYaml -}}
{{- end -}}

{{- define "sra.readinessProbeTimings" -}}
{{- pick (default (dict) .Values.readinessProbe) "initialDelaySeconds" "periodSeconds" "timeoutSeconds" "failureThreshold" "successThreshold" | toYaml -}}
{{- end -}}

{{/*
Both gates verify target host keys against the same file, so either one being
enabled means the pod needs it, unless the non-production switch turns checking
off. With neither, the binary refuses to start rather than trust whatever
answers. The switch drops the file because the binary lets a configured file
win over it, so a mounted one would leave checking on.
*/}}
{{- define "sra.dialsTargets" -}}
{{- if or .Values.web.enabled (include "sra.sshServed" $) -}}true{{- end -}}
{{- end -}}

{{- define "sra.needsKnownHosts" -}}
{{- if and (include "sra.dialsTargets" .) (not (include "sra.allowsUnverifiedHostKeys" .)) -}}true{{- end -}}
{{- end -}}

{{- define "sra.unverifiedTargetHostKeys" -}}
{{- if and (include "sra.dialsTargets" .) (include "sra.allowsUnverifiedHostKeys" .) -}}true{{- end -}}
{{- end -}}

{{/* Listed keys and the switch together would leave the reader unsure which one holds. */}}
{{- define "sra.validateKnownHosts" -}}
{{- $kh := .Values.ssh.knownHosts -}}
{{- if and (include "sra.allowsUnverifiedHostKeys" .) (or $kh.entries $kh.existingSecret) -}}
{{- fail "ssh.knownHosts.allowUnverifiedNonProduction is true while ssh.knownHosts.entries or ssh.knownHosts.existingSecret is set. A listed key wins over the switch, so checking would stay on. Remove the switch to check host keys, or remove the keys to stop checking outside production." -}}
{{- end -}}
{{- end -}}

{{/*
The volume the gateway certificate store reaches guacd through. Both containers
name the file by the same path, so it is defined once here.
*/}}
{{- define "sra.guacdTrust" -}}
{{- if and .Values.guacd.enabled (include "sra.hasGatewayConfigUrl" .) -}}true{{- end -}}
{{- end -}}

{{/*
Bundled in the gateway chart, this chart cannot name the gateway's Service: the gateway's
fullnameOverride and nameOverride are the parent's values, which a subchart never sees. The
parent derives both addresses with its own naming rules and publishes them in a ConfigMap
under this name. It depends on the release name alone, which both charts share. Not cut to
63 characters: a ConfigMap name may run to 253, and a cut would merge long release names.
*/}}
{{- define "sra.gatewayAddressConfigMapName" -}}
{{- printf "%s-pam-gateway" .Release.Name -}}
{{- end -}}

{{- define "sra.gatewayAddressUrlKey" -}}url{{- end -}}

{{- define "sra.gatewayAddressConfigUrlKey" -}}configUrl{{- end -}}

{{- define "sra.hasGatewayConfigUrl" -}}
{{- if or .Values.gateway.configUrl .Values.gateway.fromGatewayChart -}}true{{- end -}}
{{- end -}}

{{/*
The value of a gateway address variable: the chart value when set, which always wins, else
the key in the gateway chart's ConfigMap. Not optional, so a missing ConfigMap or key shows
as CreateContainerConfigError on the pod. Arguments: root, value, key.
*/}}
{{- define "sra.gatewayAddressEnv" -}}
{{- if or .value (not .root.Values.gateway.fromGatewayChart) -}}
value: {{ .value | quote }}
{{- else -}}
valueFrom:
  configMapKeyRef:
    name: {{ include "sra.gatewayAddressConfigMapName" .root }}
    key: {{ .key }}
{{- end -}}
{{- end -}}

{{/*
The product token in every path inside the pod, kept apart from the chart name
so the two can change independently. The image and its documentation name the
same paths, so a change here is a change there too.
*/}}
{{- define "sra.podPathName" -}}modern-pam{{- end -}}

{{- define "sra.configDir" -}}/etc/{{ include "sra.podPathName" . }}{{- end -}}

{{- define "sra.guacdTrustDir" -}}/run/{{ include "sra.podPathName" . }}-guacd-trust{{- end -}}

{{- define "sra.guacdTrustBundle" -}}{{ include "sra.guacdTrustDir" . }}/bundle.pem{{- end -}}

{{/*
Both Services render from one definition so they cannot drift apart as they are tuned. The SSH gate has
a Service of its own because it is the one port users outside the cluster reach, and a single type over
it and the internal ports would publish the session-brokering API to whoever can reach the gate.
Arguments: root, name, exposure, and ports, a list of dicts with name, port and the nodePort a NodePort
type pins it to.
*/}}
{{- define "sra.service" -}}
{{- $root := .root -}}
apiVersion: v1
kind: Service
metadata:
  name: {{ .name }}
  labels:
    {{- include "sra.labels" $root | nindent 4 }}
  {{- with .exposure.annotations }}
  annotations:
    {{- toYaml . | nindent 4 }}
  {{- end }}
spec:
  type: {{ .exposure.type }}
  {{- if ne .exposure.type "ClusterIP" }}
  {{- with .exposure.externalTrafficPolicy }}
  externalTrafficPolicy: {{ . }}
  {{- end }}
  {{- end }}
  {{- with .exposure.sessionAffinity }}
  {{- if ne . "" }}
  sessionAffinity: {{ . }}
  {{- end }}
  {{- end }}
  {{- if eq .exposure.type "LoadBalancer" }}
  {{- with .exposure.loadBalancerSourceRanges }}
  loadBalancerSourceRanges:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- end }}
  selector:
    {{- include "sra.selectorLabels" $root | nindent 4 }}
  ports:
    {{- range $p := .ports }}
    - name: {{ $p.name }}
      port: {{ $p.port | int }}
      targetPort: {{ $p.name }}
      protocol: TCP
      {{- if and (eq $.exposure.type "NodePort") $p.nodePort }}
      nodePort: {{ $p.nodePort | int }}
      {{- end }}
    {{- end }}
{{- end -}}

{{/*
The web console shares the internal Service with the control API, so a web.service setting that would
route to it from outside would publish the session-brokering API too. The block stays accepted at its
defaults, for values written before the two shared a Service, and anything else is refused. The console
leaves the cluster through the Ingress, which routes to its port alone.
*/}}
{{- define "sra.validateWebService" -}}
{{- $svc := .Values.web.service | default dict -}}
{{- $set := list -}}
{{- if and $svc.type (ne $svc.type "ClusterIP") }}{{ $set = append $set (printf "type %s" $svc.type) }}{{ end -}}
{{- range $k := list "annotations" "nodePort" "webNodePort" "loadBalancerSourceRanges" "externalTrafficPolicy" "sessionAffinity" "port" -}}
{{- if index $svc $k }}{{ $set = append $set $k }}{{ end -}}
{{- end -}}
{{- if $set -}}
{{- fail (printf "web.service sets %s. The web console shares the internal Service with the control API, so it is not published on its own: publish it through the ingress block, or, for a gateway outside the cluster, publish both through control.service with control.publishToUntrustedNetworks." (join ", " $set)) -}}
{{- end -}}
{{- end -}}

{{/*
Whether an exposure block is asking a platform to route to it at all: a
routable type, or a non-empty annotation set. Shared so the acknowledgement
backstop below and the install notes banner read the same predicate the
schema's serviceAsksForRouting rule does, instead of each block re-deriving
it and drifting from the other two.
Arguments: exposure.
*/}}
{{- define "sra.exposureAsksForRouting" -}}
{{- if or (ne .type "ClusterIP") (gt (len (.annotations | default (dict))) 0) -}}true{{- end -}}
{{- end -}}

{{/*
A switch that accepts a weaker posture counts only as a YAML boolean true. A template reads any
non-empty string as true, so "false", "no" or "0" from --set-string or a quoted values file would
otherwise accept it, and with schema validation skipped nothing else would stop them. A value that
is set and not a boolean is refused by name. Arguments: name, value. Prints true or nothing.
*/}}
{{- define "sra.acknowledges" -}}
{{- if not (or (kindIs "invalid" .value) (kindIs "bool" .value)) -}}
{{- fail (printf "%s is %q, a %s. It accepts a weaker posture, so only a boolean true counts: write true or false without quotes." .name (toString .value) (kindOf .value)) -}}
{{- end -}}
{{- if and (kindIs "bool" .value) .value -}}true{{- end -}}
{{- end -}}

{{- define "sra.publishesControl" -}}
{{- include "sra.acknowledges" (dict "name" "control.publishToUntrustedNetworks" "value" .Values.control.publishToUntrustedNetworks) -}}
{{- end -}}

{{- define "sra.allowsInProcessBroker" -}}
{{- include "sra.acknowledges" (dict "name" "broker.allowInProcessNonProduction" "value" .Values.broker.allowInProcessNonProduction) -}}
{{- end -}}

{{- define "sra.allowsUnverifiedHostKeys" -}}
{{- include "sra.acknowledges" (dict "name" "ssh.knownHosts.allowUnverifiedNonProduction" "value" .Values.ssh.knownHosts.allowUnverifiedNonProduction) -}}
{{- end -}}

{{/*
Exposure settings that only apply to some Service types. Kubernetes ignores or
rejects them on the others, so an operator who narrows the source ranges on a
Service that is not a load balancer believes they have firewalled a listener
that is still open to everything. Refused rather than dropped, because a value
that silently does nothing is the failure this chart is built to avoid.

A Service that also carries a routing acknowledgement passes it as
"acknowledged", the output of sra.acknowledges, plus "acknowledgedBy" (the
values path that grants it). Where
schema validation is the only place that requires the acknowledgement,
--skip-schema-validation removes the requirement along with the rest of the
schema. This is the mechanical backstop: it reads the same predicate the
schema does, so it holds even when the schema does not run.
Arguments: field, exposure, and optionally acknowledged, acknowledgedBy, publishesOwnPort, pinsWebPort.
*/}}
{{- define "sra.validateExposure" -}}
{{- $field := .field -}}
{{- $t := .exposure.type -}}
{{- if and .exposure.port (not .publishesOwnPort) }}
{{- fail (printf "%s.port is set, and only ssh.service publishes a port other than its listener's. This Service publishes %s.port." $field (trimSuffix ".service" $field)) }}
{{- end }}
{{- if and .exposure.webNodePort (ne $field "control.service") }}
{{- fail (printf "%s.webNodePort is set, and only control.service carries the web console's port." $field) }}
{{- end }}
{{- if and .exposure.webNodePort (ne $t "NodePort") }}
{{- fail (printf "%s.webNodePort applies only to a NodePort Service, and the type is %s. A fixed port on any other type is ignored, so set the type to NodePort or drop the port." $field $t) }}
{{- end }}
{{- if and .exposure.webNodePort (hasKey . "pinsWebPort") (not .pinsWebPort) }}
{{- fail (printf "%s.webNodePort is set and web.enabled is false, so no console port carries it." $field) }}
{{- end }}
{{- if and .pinsWebPort (eq $t "NodePort") (not .exposure.webNodePort) }}
{{- fail (printf "%s.type is NodePort and %s.webNodePort is not set. The web console shares this Service, and a node port the cluster picks is recorded nowhere a caller could read, so pin it the way nodePort pins the control API." $field $field) }}
{{- end }}
{{- if and .exposure.webNodePort (eq (toString .exposure.webNodePort) (toString .exposure.nodePort)) }}
{{- fail (printf "%s.nodePort and %s.webNodePort are both %v. Each port of a Service needs its own node port." $field $field .exposure.nodePort) }}
{{- end }}
{{- if and .exposure.nodePort (ne $t "NodePort") }}
{{- fail (printf "%s.nodePort applies only to a NodePort Service, and the type is %s. A fixed port on any other type is ignored, so set the type to NodePort or drop the port." $field $t) }}
{{- end }}
{{- if and .exposure.loadBalancerSourceRanges (ne $t "LoadBalancer") }}
{{- fail (printf "%s.loadBalancerSourceRanges applies only to a LoadBalancer Service, and the type is %s. On any other type it restricts nothing, which reads as a firewall that is not there." $field $t) }}
{{- end }}
{{- if and .exposure.externalTrafficPolicy (eq $t "ClusterIP") }}
{{- fail (printf "%s.externalTrafficPolicy applies only to a NodePort or LoadBalancer Service, and the type is ClusterIP. Kubernetes rejects the field on a ClusterIP Service, so this would fail at apply rather than here." $field) }}
{{- end }}
{{- if hasKey . "acknowledged" }}
{{- if and (eq (include "sra.exposureAsksForRouting" .exposure) "true") (ne .acknowledged "true") }}
{{- fail (printf "%s asks a platform to route to it, either because its type (%s) is routable or because it carries an annotation, and %s does not say that is intended. This check runs at template execution, so it still holds when schema validation is skipped." $field $t .acknowledgedBy) }}
{{- end }}
{{- end }}
{{- end -}}

{{/*
What the SSH gate advertises through its status endpoint, which is the port a
client is told to dial. It follows what this chart actually publishes, because
the two disagreeing sends every client to a port nothing is listening on. The
override covers a proxy in front that answers somewhere else.
*/}}
{{- define "sra.sshExternalPort" -}}
{{- if .Values.ssh.externalPort -}}
{{- .Values.ssh.externalPort -}}
{{- else if eq .Values.ssh.service.type "NodePort" -}}
{{- .Values.ssh.service.nodePort -}}
{{- else -}}
{{- include "sra.sshServicePort" . -}}
{{- end -}}
{{- end -}}

{{/*
The port the SSH Service publishes, which may differ from the port the gate listens on: the
process runs as non-root and cannot bind below 1024, so 22 is reached through the Service. A
value left empty publishes the gate's own port, as the Service did before the key existed.
*/}}
{{- define "sra.sshServicePort" -}}
{{- default .Values.ssh.port .Values.ssh.service.port -}}
{{- end -}}

{{/*
GOMEMLIMIT at nine tenths of the memory limit, in bytes, or the collector lets the heap
reach about twice what is live and a pod past its limit loses every session. JSON for the
deployment and the notes: "value", or "unconverted" naming a limit this cannot convert,
which sets nothing rather than fail an upgrade over a second line behind the recording
budget. Neither key without a limit or when extraEnv sets GOMEMLIMIT.
*/}}
{{- define "sra.goMemLimit" -}}
{{- $limit := dig "limits" "memory" "" (.Values.resources | default dict) -}}
{{- $own := false -}}
{{- range .Values.extraEnv }}{{ if eq .name "GOMEMLIMIT" }}{{ $own = true }}{{ end }}{{ end -}}
{{- $answer := dict -}}
{{- if and $limit (not $own) -}}
{{- $bytes := "" -}}
{{- $number := "[0-9]+(?:[.][0-9]+)?" -}}
{{- $suffixed := printf "^(%s)(Ki|Mi|Gi|Ti|k|M|G|T)?$" $number -}}
{{- if not (kindIs "string" $limit) -}}
{{- $bytes = float64 $limit -}}
{{- else if regexMatch $suffixed $limit -}}
{{- $units := dict "" 1 "k" 1000 "M" 1000000 "G" 1000000000 "T" 1000000000000 "Ki" 1024 "Mi" 1048576 "Gi" 1073741824 "Ti" 1099511627776 -}}
{{- $bytes = mulf (regexReplaceAll $suffixed $limit "${1}") (get $units (regexReplaceAll $suffixed $limit "${2}")) -}}
{{- else if regexMatch (printf "^%s[eE][+]?[0-9]+$" $number) $limit -}}
{{- $bytes = float64 $limit -}}
{{- end -}}
{{- /* GOMEMLIMIT is an int64 byte count. Past that the float conversion is undefined, and
helm on amd64 renders a negative value the Go runtime refuses at boot. */ -}}
{{- $int64Ceiling := 9.2e18 -}}
{{- if kindIs "float64" $bytes -}}
{{- $nineTenths := mulf $bytes 0.9 -}}
{{- /* Below one byte the value floors to zero or less. The Go runtime refuses a negative
GOMEMLIMIT at boot, and at zero it collects on nearly every allocation. */ -}}
{{- if and (ge $nineTenths 1.0) (lt $nineTenths $int64Ceiling) -}}
{{- $_ := set $answer "value" ($nineTenths | floor | int64 | toString) -}}
{{- end -}}
{{- end -}}
{{- if not (hasKey $answer "value") -}}
{{- $_ := set $answer "unconverted" (toString $limit) -}}
{{- end -}}
{{- end -}}
{{- toJson $answer -}}
{{- end -}}

{{/*
The recording budget and the queued output are held on the Go heap, so together they have to
fit under the GOMEMLIMIT this chart sets, beside what the rest of the process holds. Past it
the collector runs without pause and the pod is killed for memory, which drops every live
session.
*/}}
{{- define "sra.validateRecordingBudget" -}}
{{- $limit := (include "sra.goMemLimit" . | fromJson).value -}}
{{- if and .Values.recording.enabled $limit -}}
{{- $processMiB := 100 -}}
{{- $budgetMiB := int64 .Values.recording.consolidationBudgetMiB -}}
{{- $queuedMiB := int64 .Values.recording.queuedOutputMiB -}}
{{- $limitMiB := div (int64 $limit) 1048576 -}}
{{- if gt (add $budgetMiB $queuedMiB $processMiB) $limitMiB -}}
{{- fail (printf "recording.consolidationBudgetMiB is %d and recording.queuedOutputMiB is %d, and with the %d MiB the rest of the process holds they do not fit under the %d MiB GOMEMLIMIT this chart sets from resources.limits.memory. Lower them or raise the limit." $budgetMiB $queuedMiB $processMiB $limitMiB) -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Names the chart itself emits, each with the chart value that sets it where there
is one. A duplicate in extraEnv is not a merge: the container takes the last
entry, and extraEnv is rendered last, so a collision silently overrides the
chart's own value rather than being rejected.
*/}}
{{- define "sra.managedEnvNames" -}}
MODERN_PAM_LOG_LEVEL=logLevel MODERN_PAM_DEFAULT_SESSION_TTL=defaultSessionTTL MODERN_PAM_AUTH_MODE MODERN_PAM_GATEWAY_URL=gateway.url MODERN_PAM_BROKER_ACCESS_ID=broker.accessId MODERN_PAM_BROKER_ACCESS_KEY=broker.existingSecret MODERN_PAM_ALLOW_IN_PROCESS_BROKER=broker.allowInProcessNonProduction MODERN_PAM_CA_BUNDLE_FILE=gateway.caBundle.existingSecret MODERN_PAM_CONTROL_ADDR=control.port MODERN_PAM_SSH_ADDR=ssh.port MODERN_PAM_SSH_EXTERNAL_PORT=ssh.externalPort MODERN_PAM_SSH_CA_PUBLIC_KEY=ssh.caPublicKey MODERN_PAM_SSH_HOST_KEY_FILE=ssh.hostKey MODERN_PAM_SSH_ALLOW_AGENT_FORWARDING=ssh.allowAgentForwarding MODERN_PAM_SSH_ALLOW_PORT_FORWARDING=ssh.allowPortForwarding MODERN_PAM_SSH_EXTRA_ARGS=ssh.extraArgs MODERN_PAM_SSH_CLIENT_ALIVE_INTERVAL=ssh.keepalive.clientAliveInterval MODERN_PAM_SSH_CLIENT_ALIVE_COUNT_MAX=ssh.keepalive.clientAliveCountMax MODERN_PAM_SSH_SERVER_ALIVE_INTERVAL=ssh.keepalive.serverAliveInterval MODERN_PAM_SSH_SERVER_ALIVE_COUNT_MAX=ssh.keepalive.serverAliveCountMax MODERN_PAM_SSH_KNOWN_HOSTS_FILE=ssh.knownHosts MODERN_PAM_SSH_TARGET_INSECURE_HOST_KEY=ssh.knownHosts.allowUnverifiedNonProduction MODERN_PAM_ALLOW_INSECURE_TARGET_HOST_KEY=ssh.knownHosts.allowUnverifiedNonProduction MODERN_PAM_WEB_ADDR=web.port MODERN_PAM_WEB_ALLOWED_ORIGINS=web.allowedOrigins MODERN_PAM_GUACD_ADDR=guacd.port MODERN_PAM_GATEWAY_CONFIG_URL=gateway.configUrl MODERN_PAM_REFUSAL_REPORT=gateway.refusalReport MODERN_PAM_GUACD_TRUST_BUNDLE_FILE MODERN_PAM_RECORDING_ENABLED=recording.enabled MODERN_PAM_RECORDING_CAPTURE_KEYSTROKES=recording.captureKeystrokes MODERN_PAM_RECORDING_CAPTURE_OUTPUT=recording.captureOutput MODERN_PAM_RECORDING_MASKING=recording.masking MODERN_PAM_RECORDING_HIDE_NOTIFICATION=recording.hideNotification MODERN_PAM_RECORDING_MASK_PATTERNS=recording.maskPatterns MODERN_PAM_RECORDING_CONSOLIDATION_BUDGET_MIB=recording.consolidationBudgetMiB MODERN_PAM_RECORDING_QUEUED_OUTPUT_MIB=recording.queuedOutputMiB MODERN_PAM_RECORDING_S3_BUCKET=recording.s3.bucket MODERN_PAM_RECORDING_S3_REGION=recording.s3.region MODERN_PAM_RECORDING_S3_KEY_PREFIX=recording.s3.keyPrefix MODERN_PAM_RECORDING_S3_ACCESS_KEY_ID_FILE=recording.s3.existingSecret MODERN_PAM_RECORDING_S3_SECRET_ACCESS_KEY_FILE=recording.s3.existingSecret MODERN_PAM_RECORDING_S3_SESSION_TOKEN_FILE=recording.s3.sessionTokenKey MODERN_PAM_RECORDING_S3_PROXY_URL=recording.s3.proxy.url MODERN_PAM_RECORDING_S3_PROXY_USERNAME_FILE=recording.s3.proxy.existingSecret MODERN_PAM_RECORDING_S3_PROXY_PASSWORD_FILE=recording.s3.proxy.existingSecret MODERN_PAM_RECORDING_AZURE_ACCOUNT=recording.azure.account MODERN_PAM_RECORDING_AZURE_CONTAINER=recording.azure.container MODERN_PAM_RECORDING_AZURE_KEY_PREFIX=recording.azure.keyPrefix MODERN_PAM_RECORDING_AZURE_CLIENT_ID=recording.azure.clientId MODERN_PAM_RECORDING_AZURE_CREDENTIAL_ITEM=recording.azure.credentialItem MODERN_PAM_RECORDING_AZURE_ENDPOINT=recording.azure.endpoint MODERN_PAM_RECORDING_AZURE_PROXY_URL=recording.azure.proxy.url MODERN_PAM_RECORDING_AZURE_PROXY_USERNAME_FILE=recording.azure.proxy.existingSecret MODERN_PAM_RECORDING_AZURE_PROXY_PASSWORD_FILE=recording.azure.proxy.existingSecret
{{- end -}}

{{/*
Settings that switch off a guarantee rather than configure one. Each disables a
check the software makes on its own behalf, so none of them may come from a
values file, whether or not the chart also sets the name.
*/}}
{{- define "sra.deniedEnvNames" -}}
MODERN_PAM_ALLOW_IN_PROCESS_BROKER MODERN_PAM_ALLOW_DISABLED_AUTHORIZATION MODERN_PAM_ALLOW_INSECURE_TARGET_HOST_KEY MODERN_PAM_ALLOW_INSECURE_WEBRDP_CERT MODERN_PAM_AUTH_MODE MODERN_PAM_SSH_TARGET_INSECURE_HOST_KEY MODERN_PAM_WEBRDP_INSECURE_IGNORE_CERT MODERN_PAM_CA_BUNDLE MODERN_PAM_RECORDING_S3_ACCESS_KEY_ID MODERN_PAM_RECORDING_S3_SECRET_ACCESS_KEY MODERN_PAM_RECORDING_S3_SESSION_TOKEN MODERN_PAM_RECORDING_S3_PROXY_USERNAME MODERN_PAM_RECORDING_S3_PROXY_PASSWORD MODERN_PAM_RECORDING_AZURE_PROXY_USERNAME MODERN_PAM_RECORDING_AZURE_PROXY_PASSWORD
{{- end -}}

{{/*
The selector is immutable once a Deployment exists, and a podLabels key that
repeats one of its labels renders the key twice. Whichever value survives
decoding, the pod may stop matching the selector that is supposed to own it.
Refused for the same reason a colliding environment variable is: silently
winning is the dangerous outcome, not the conflict.
*/}}
{{- define "sra.validatePodLabels" -}}
{{- $selector := include "sra.selectorLabels" . | fromYaml -}}
{{- range $k, $v := .Values.podLabels }}
{{- if hasKey $selector $k }}
{{- fail (printf "podLabels: %s is one of this chart's selector labels and cannot be redefined. A Deployment selector is immutable, and overriding it detaches the pods from the controller that owns them." $k) }}
{{- end }}
{{- end }}
{{- end -}}

{{/*
Settings were named under SRA_ before the product was. The binary still reads the
old names with a warning, but a values file is reviewed at upgrade, so the render
refuses them there and names the new one. One prefix rule, so no name list here
can drift from the binary.
*/}}
{{- define "sra.validateEnv" -}}
{{- $legacyPrefix := "SRA_" -}}
{{- $prefix := "MODERN_PAM_" -}}
{{- $denied := splitList " " (include "sra.deniedEnvNames" .) -}}
{{- $managed := dict -}}
{{- range splitList " " (include "sra.managedEnvNames" .) }}
{{- $pair := splitn "=" 2 . }}
{{- $_ := set $managed $pair._0 (default "" $pair._1) }}
{{- end }}
{{- $deniedReason := "It turns off a protection the software enforces for itself: anonymous authorization, an unverified target host key, an unvalidated remote-desktop certificate, an inline trust root or recording credential that bypasses plaintext checks, or the privileged broker sharing an address space with every protocol engine. Configure the supported value instead." -}}
{{- range .Values.extraEnv }}
{{- if hasPrefix $legacyPrefix .name }}
{{- $current := printf "%s%s" $prefix (trimPrefix $legacyPrefix .name) }}
{{- if has $current $denied }}
{{- fail (printf "extraEnv: %s was renamed %s, and neither name can be set from chart values. %s" .name $current $deniedReason) }}
{{- end }}
{{- if hasKey $managed $current }}
{{- $value := get $managed $current }}
{{- if $value }}
{{- fail (printf "extraEnv: %s was renamed %s, and this chart sets %s from the value %s. Set %s instead of an extraEnv entry." .name $current $current $value $value) }}
{{- end }}
{{- fail (printf "extraEnv: %s was renamed %s, which this chart sets itself. Remove the entry." .name $current) }}
{{- end }}
{{- fail (printf "extraEnv: %s is under the old %s prefix, which this chart refuses. If it names a setting, that setting is now %s." .name $legacyPrefix $current) }}
{{- end }}
{{- if has .name $denied }}
{{- fail (printf "extraEnv: %s cannot be set from chart values. %s" .name $deniedReason) }}
{{- end }}
{{- if hasKey $managed .name }}
{{- $value := get $managed .name }}
{{- if $value }}
{{- fail (printf "extraEnv: %s is already set by this chart. A duplicate does not merge, it wins, so this would silently override the chart's own value. Set %s instead of an extraEnv entry." .name $value) }}
{{- end }}
{{- fail (printf "extraEnv: %s is already set by this chart. A duplicate does not merge, it wins, so this would silently override the chart's own value. Use the matching chart value instead." .name) }}
{{- end }}
{{- end }}
{{- end -}}

{{/*
Baseline container hardening, shared so the two containers cannot drift apart.
seccompProfile is what stock restricted pod-security actually checks for, and
it is the field most often left off.
*/}}
{{- define "sra.baseContainerSecurityContext" -}}
runAsNonRoot: true
allowPrivilegeEscalation: false
capabilities:
  drop:
    - ALL
seccompProfile:
  type: RuntimeDefault
{{- end -}}

{{/*
The proxy block of the recording destination in use, as JSON.
*/}}
{{- define "sra.recordingProxy" -}}
{{- if eq .Values.recording.destination "azure-blob" -}}
{{- toJson .Values.recording.azure.proxy -}}
{{- else -}}
{{- toJson .Values.recording.s3.proxy -}}
{{- end -}}
{{- end -}}

{{/* One replica. A prepared session lives in the memory of the pod that prepared it. */}}
{{- define "sra.validateReplicas" -}}
{{- if gt (int .Values.replicaCount) 1 -}}
{{- fail (printf "replicaCount is %d and Modern PAM runs exactly one replica. A prepared session lives in the memory of the pod that prepared it, so a launch and its attach landing on two pods fails. Autoscaling and a second replica wait for sessions to be shared between pods." (int .Values.replicaCount)) -}}
{{- end -}}
{{- end -}}
