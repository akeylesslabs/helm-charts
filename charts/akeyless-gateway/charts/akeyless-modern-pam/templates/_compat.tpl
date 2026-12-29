{{/*
Values written for the current bastion's unified chart, placed under this chart by a customer who
moved from sra.enabled to modernPam.enabled. Each key Modern PAM has an equivalent for is copied onto
it when the Modern PAM key is still at its default, so a Modern PAM value that differs from the default
wins. A CA public key from the current bastion's values also turns the SSH gate on, as it did there,
and a service type from them replaces a ClusterIP, because a value set to the default cannot be told
from one left alone. Every other such key is accepted and not applied. The parent chart's notes list
which was which, from the same two lists.

Included first in each template that reads the keys it sets, because validation runs
there. It changes .Values in place, and running it twice changes nothing more.
*/}}
{{- define "sra.compat" -}}
{{- $ssh := .Values.sshConfig | default dict -}}
{{- $svc := $ssh.service | default dict -}}
{{- if and $ssh.CAPublicKey (not .Values.ssh.caPublicKey) -}}
{{- /* Copied after the schema has run, so the key line it would check is checked here. */ -}}
{{- if not (regexMatch "^(ssh-rsa|ssh-ed25519|ecdsa-sha2-nistp[0-9]+) " (toString $ssh.CAPublicKey)) -}}
{{- fail "sshConfig.CAPublicKey must be a public key line that starts with its key type, such as ssh-rsa. It maps to ssh.caPublicKey." -}}
{{- end -}}
{{- $_ := set .Values.ssh "caPublicKey" $ssh.CAPublicKey -}}
{{- $_ := set .Values.ssh "enabled" true -}}
{{- end -}}
{{- if and $svc.type (eq .Values.ssh.service.type "ClusterIP") -}}
{{- $_ := set .Values.ssh.service "type" $svc.type -}}
{{- end -}}
{{- if and (include "sra.sshServed" $) (not (has .Values.ssh.service.type (list "ClusterIP" "NodePort" "LoadBalancer"))) -}}
{{- fail (printf "ssh.service.type is %q, which came from the current bastion key sshConfig.service.type. Modern PAM publishes the SSH gate as ClusterIP, NodePort or LoadBalancer." .Values.ssh.service.type) -}}
{{- end -}}
{{- if and (include "sra.sshServed" $) (eq .Values.ssh.service.type "NodePort") (not .Values.ssh.service.nodePort) -}}
{{- fail "ssh.service.type is NodePort and ssh.service.nodePort is not set. Modern PAM needs a fixed node port, so set ssh.service.nodePort, also when the type came from the current bastion key sshConfig.service.type." -}}
{{- end -}}
{{- if and (hasKey $svc "port") (not (kindIs "invalid" $svc.port)) (not .Values.ssh.service.port) -}}
{{- /* Copied after the schema has run, so the range it would check is checked here. Present
       rather than truthy, so a 0 is refused instead of read as unset. */ -}}
{{- $port := $svc.port -}}
{{- if not (or (kindIs "int" $port) (kindIs "int64" $port) (kindIs "float64" $port)) -}}
{{- fail (printf "sshConfig.service.port is %q, a %s, and the SSH Service port it maps to must be a number. Write it without quotes." (toString $port) (kindOf $port)) -}}
{{- end -}}
{{- if not (and (eq (float64 $port) (floor (float64 $port))) (ge (float64 $port) 1.0) (le (float64 $port) 65535.0)) -}}
{{- fail (printf "sshConfig.service.port is %v, and the SSH Service port it maps to is a whole number from 1 to 65535." $port) -}}
{{- end -}}
{{- $_ := set .Values.ssh.service "port" (int $port) -}}
{{- end -}}
{{- if and $svc.externalTrafficPolicy (not .Values.ssh.service.externalTrafficPolicy) -}}
{{- $_ := set .Values.ssh.service "externalTrafficPolicy" $svc.externalTrafficPolicy -}}
{{- end -}}
{{- if and $svc.annotations (not .Values.ssh.service.annotations) -}}
{{- $_ := set .Values.ssh.service "annotations" $svc.annotations -}}
{{- end -}}
{{- if and .Values.env (not .Values.extraEnv) -}}
{{- $_ := set .Values "extraEnv" .Values.env -}}
{{- end -}}
{{- end -}}
