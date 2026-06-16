{{/* SPDX-License-Identifier: AGPL-3.0-or-later */}}

{{- define "fluxer.namespace" -}}
{{ .Values.namespace | default "fluxer" }}
{{- end }}

{{- define "fluxer.labels" -}}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: fluxer
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version }}
{{- end }}

{{- define "fluxer.selectorLabels" -}}
app.kubernetes.io/name: {{ .name }}
app.kubernetes.io/instance: {{ .context.Release.Name }}
{{- end }}

{{/*
Full image path for a Fluxer application service.
Usage: include "fluxer.appImage" (dict "name" "fluxer-api" "root" .)
*/}}
{{- define "fluxer.appImage" -}}
{{ .root.Values.image.registry }}/{{ .name }}:{{ .root.Values.image.tag }}
{{- end }}

{{/*
Name of the Secret that holds sensitive env vars.
*/}}
{{- define "fluxer.secretName" -}}
{{- if .Values.existingSecretName -}}
{{ .Values.existingSecretName }}
{{- else -}}
fluxer-secrets
{{- end -}}
{{- end }}

{{/*
Public base URL, e.g. https://chat.example.com
*/}}
{{- define "fluxer.publicUrl" -}}
{{- $scheme := .Values.scheme | default "https" -}}
{{- $domain := required "domain is required" .Values.domain -}}
{{- $port := int .Values.port | default 443 -}}
{{- if or (and (eq $scheme "https") (eq $port 443)) (and (eq $scheme "http") (eq $port 80)) -}}
{{ $scheme }}://{{ $domain }}
{{- else -}}
{{ $scheme }}://{{ $domain }}:{{ $port }}
{{- end -}}
{{- end }}

{{/*
imagePullSecrets block, empty when none configured.
*/}}
{{- define "fluxer.imagePullSecrets" -}}
{{- if .Values.image.pullSecrets }}
imagePullSecrets:
{{- range .Values.image.pullSecrets }}
  - name: {{ . }}
{{- end }}
{{- end }}
{{- end }}

{{/*
envFrom block used by every Fluxer application service.
References the shared ConfigMap and Secret.
*/}}
{{- define "fluxer.envFrom" -}}
envFrom:
  - configMapRef:
      name: fluxer-config
  - secretRef:
      name: {{ include "fluxer.secretName" . }}
{{- end }}

{{/*
Standard Deployment for a Fluxer application service.
Parameters:
  name        - k8s resource name and app.kubernetes.io/name value
  image       - image name (without registry/tag)
  replicas    - replica count
  port        - container port (default 8080)
  command     - optional command override (list)
  noProbe     - skip health probes
  startupSeconds - how long to allow for startup (default 90s → failureThreshold=18 at 5s)
  extraEnv    - list of additional env vars
  resources   - resources block
  context     - the Helm . context
*/}}
{{- define "fluxer.deployment" }}
{{- $name := .name -}}
{{- $port := int (.port | default 8080) -}}
{{- $ctx := .context -}}
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ $name }}
  namespace: {{ include "fluxer.namespace" $ctx }}
  labels:
    {{- include "fluxer.labels" $ctx | nindent 4 }}
    {{- include "fluxer.selectorLabels" (dict "name" $name "context" $ctx) | nindent 4 }}
spec:
  replicas: {{ .replicas | default 1 }}
  selector:
    matchLabels:
      {{- include "fluxer.selectorLabels" (dict "name" $name "context" $ctx) | nindent 6 }}
  template:
    metadata:
      labels:
        {{- include "fluxer.labels" $ctx | nindent 8 }}
        {{- include "fluxer.selectorLabels" (dict "name" $name "context" $ctx) | nindent 8 }}
    spec:
      {{- include "fluxer.imagePullSecrets" $ctx | nindent 6 }}
      securityContext:
        runAsNonRoot: true
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: {{ $name }}
          image: {{ include "fluxer.appImage" (dict "name" .image "root" $ctx) }}
          imagePullPolicy: IfNotPresent
          securityContext:
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: false
          {{- if .command }}
          command: {{ .command | toJson }}
          {{- end }}
          ports:
            - name: http
              containerPort: {{ $port }}
              protocol: TCP
          {{- include "fluxer.envFrom" $ctx | nindent 10 }}
          {{- if .extraEnv }}
          env:
            {{- toYaml .extraEnv | nindent 12 }}
          {{- end }}
          {{- if not .noProbe }}
          livenessProbe:
            httpGet:
              path: /_health
              port: http
            initialDelaySeconds: 10
            periodSeconds: 15
            timeoutSeconds: 5
            failureThreshold: 3
          readinessProbe:
            httpGet:
              path: /_health
              port: http
            initialDelaySeconds: 5
            periodSeconds: 5
            timeoutSeconds: 3
            failureThreshold: 3
          startupProbe:
            httpGet:
              path: /_health
              port: http
            periodSeconds: 5
            timeoutSeconds: 3
            failureThreshold: {{ div (int (.startupSeconds | default 90)) 5 }}
          {{- end }}
          resources:
            {{- toYaml .resources | nindent 12 }}
{{- end }}

{{/*
Standard ClusterIP Service for a Fluxer application service.
*/}}
{{- define "fluxer.service" -}}
apiVersion: v1
kind: Service
metadata:
  name: {{ .name }}
  namespace: {{ include "fluxer.namespace" .context }}
  labels:
    {{- include "fluxer.labels" .context | nindent 4 }}
    {{- include "fluxer.selectorLabels" (dict "name" .name "context" .context) | nindent 4 }}
spec:
  type: ClusterIP
  selector:
    {{- include "fluxer.selectorLabels" (dict "name" .name "context" .context) | nindent 4 }}
  ports:
    - name: http
      port: {{ int (.port | default 8080) }}
      targetPort: http
      protocol: TCP
{{- end }}
