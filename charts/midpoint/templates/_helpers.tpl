{{- define "midpoint.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "midpoint.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{- define "midpoint.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "midpoint.labels" -}}
helm.sh/chart: {{ include "midpoint.chart" . }}
app.kubernetes.io/name: {{ include "midpoint.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/* Selector labels of one component: (dict "context" . "component" "midpoint") */}}
{{- define "midpoint.selectorLabels" -}}
app.kubernetes.io/name: {{ include "midpoint.name" .context }}
app.kubernetes.io/instance: {{ .context.Release.Name }}
app.kubernetes.io/component: {{ .component }}
{{- end }}

{{- define "midpoint.image" -}}
{{- printf "%s:%s" .Values.image.repository (default (printf "%s-alpine" .Chart.AppVersion) .Values.image.tag) }}
{{- end }}

{{- define "midpoint.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "midpoint.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{- define "midpoint.headlessServiceName" -}}
{{- printf "%s-headless" (include "midpoint.fullname" . | trunc 54 | trimSuffix "-") }}
{{- end }}

{{- define "midpoint.credentialsSecretName" -}}
{{- default (printf "%s-credentials" (include "midpoint.fullname" . | trunc 51 | trimSuffix "-")) .Values.credentials.existingSecret }}
{{- end }}

{{- define "midpoint.credentialsJobName" -}}
{{- printf "%s-credentials" (include "midpoint.fullname" . | trunc 51 | trimSuffix "-") }}
{{- end }}

{{- define "midpoint.postgresql.fullname" -}}
{{- printf "%s-postgresql" (include "midpoint.fullname" . | trunc 52 | trimSuffix "-") }}
{{- end }}

{{- define "midpoint.clustered" -}}
{{- if or .Values.clustering.enabled (gt (int .Values.replicaCount) 1) }}true{{- end }}
{{- end }}

{{- define "midpoint.database.host" -}}
{{- if .Values.postgresql.enabled }}
{{- include "midpoint.postgresql.fullname" . }}
{{- else }}
{{- required "externalDatabase.host is required when postgresql.enabled is false" .Values.externalDatabase.host }}
{{- end }}
{{- end }}

{{- define "midpoint.database.port" -}}
{{- if .Values.postgresql.enabled }}5432{{- else }}{{ .Values.externalDatabase.port }}{{- end }}
{{- end }}

{{- define "midpoint.database.jdbcUrl" -}}
{{- if and (not .Values.postgresql.enabled) .Values.externalDatabase.jdbcUrl }}
{{- .Values.externalDatabase.jdbcUrl }}
{{- else }}
{{- printf "jdbc:postgresql://%s:%s/%s" (include "midpoint.database.host" .) (include "midpoint.database.port" .) .Values.database.name }}
{{- end }}
{{- end }}

{{/* Repository settings shared by the init container (ninja) and midPoint itself. */}}
{{- define "midpoint.repositoryEnv" -}}
- name: MP_SET_midpoint_repository_database
  value: postgresql
- name: MP_SET_midpoint_repository_jdbcUrl
  value: {{ include "midpoint.database.jdbcUrl" . | quote }}
- name: MP_SET_midpoint_repository_jdbcUsername
  value: {{ .Values.database.username | quote }}
- name: MP_SET_midpoint_repository_jdbcPassword_FILE
  value: /opt/midpoint/credentials/repository-password
{{- end }}

{{- define "midpoint.hasPostInitialObjects" -}}
{{- if or .Values.postInitialObjects .Values.postInitialObjectsConfigMaps }}true{{- end }}
{{- end }}

{{/* Fail early on combinations that would start but not work. */}}
{{- define "midpoint.validate" -}}
{{- if and (gt (int .Values.replicaCount) 1) (not .Values.keystore.existingSecret) (not .Values.persistence.existingClaim) }}
{{- fail "replicaCount > 1 needs a keystore shared by all nodes: set keystore.existingSecret or persistence.existingClaim" }}
{{- end }}
{{- end }}
