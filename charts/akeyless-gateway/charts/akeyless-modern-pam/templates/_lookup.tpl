{{/*
The chart's one cluster read, as JSON, in a file of its own. helm template has no cluster to
read, so the render test swaps this file for one that answers with fixtures.
Arguments: root, name.
*/}}
{{- define "sra.lookupSecret" -}}
{{- lookup "v1" "Secret" .root.Release.Namespace .name | toJson -}}
{{- end -}}
