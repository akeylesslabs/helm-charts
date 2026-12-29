# Akeyless Gateway

This repository contains the official Akeyless Gateway Helm chart for installing and configuring the Gateway on Kubernetes.

For full documentation on this Helm chart please see the [official docs](https://docs.akeyless.io/docs/gateway-chart)


## Prerequisites

To use the charts here, [Helm](https://helm.sh/) must be configured for your
Kubernetes cluster. Setting up Kubernetes and Helm is outside the scope of
this README. Please refer to the Kubernetes and Helm documentation.

### Horizontal Autoscaling

The Kubernetes [metrics server](https://github.com/kubernetes-sigs/metrics-server) must be configured in your cluster.


## Add Akeyless Repository

To install the latest version of this chart, add the Akeyless Helm repository

```bash
helm repo add akeyless https://akeylesslabs.github.io/helm-charts
helm repo update
```

## Installing the Chart

Please see all supported options directly on the Akeyless Docs website along with more
detailed installation instructions.

To install the chart run the following:
```bash
helm install gateway akeyless/akeyless-gateway
```

## Upgrade Notes

### 3.20.0: Modern PAM behind `modernPam.enabled`

Nothing changes unless you set `modernPam.enabled: true`, which defaults to `false`. See [Modern PAM](#modern-pam).

The bundled Modern PAM chart is a pre-release build, version `0.12.0-dev-d13756c`, packaged from Modern PAM main
at d13756c, which holds the derived gateway address, so that this chart can prove it. It is not a Modern PAM release, and the
released 0.12.x replaces it before this chart is released.

### 3.14.0: Claude Workload Identity Federation

Two new values, both off by default, so the upgrade changes nothing unless you enable one. See [Claude Workload Identity Federation](#claude-workload-identity-federation).

- `gateway.anthropicWorkloadIdentity.enabled` mounts an Anthropic-audience token for the Claude target's File token source.
- `gateway.anthropicWorkloadIdentity.tokenRequest.enabled` creates a Role and RoleBinding named `<release>-akeyless-gateway-token-request` for the Kubernetes token source. They let the Gateway's dedicated service account request tokens for itself only. On the `default` service account the render fails.

Kubernetes only lets a user create a Role that grants permissions the user already holds. So before you enable `tokenRequest`, the user that runs `helm upgrade` needs, in the namespace, permission to create Roles and RoleBindings, and also `create` on `serviceaccounts/token` for the Gateway's service account. Ask the cluster administrator for that narrow permission rather than `escalate` or `bind`.

### 3.13.0: custom CA extends the trust store

From 3.13.0 `gateway.customCA` and `sra.customCA` default to `mode: extend`: the bundle is added to the image trust store. Before 3.13.0 the bundle replaced `/etc/ssl/certs/ca-certificates.crt`.

| Release before the upgrade | Effect of the upgrade to 3.13.0 or later |
| --- | --- |
| `customCA.enabled: false` | None. |
| `customCA.enabled: true`, bundle holds only your CAs | Public roots are trusted again, beside your CAs. The pods restart with the new init container. |
| `customCA.enabled: true`, bundle holds public roots and your CAs | No change in trust. The pods restart with the new init container. |
| You need the earlier behaviour | Set `mode: replace`. The pod spec stays as before the upgrade. |

### 3.12.1: SRA SSH replicas

From 3.12.1 the SRA SSH deployment sets `spec.replicas` from `sra.sshConfig.replicaCount` only when `sra.sshConfig.hpa.enabled` is false, the same as the SRA web and Gateway deployments. Earlier versions did the opposite.

| Release before the upgrade | Effect of the first upgrade to 3.12.1 or later |
| --- | --- |
| SSH HPA off, default values | None. The deployment keeps 1 replica. |
| SSH HPA off, `sra.sshConfig.replicaCount` set | The deployment scales to `replicaCount`. Before 3.12.1 the value was ignored. |
| SSH HPA off, scaled by hand | The deployment scales to `replicaCount`. Set `replicaCount` to the count you run before the upgrade. |
| SSH HPA on | Helm removes `spec.replicas` from the deployment, so it scales to 1 and the HPA scales it back. SSH sessions on the removed pods end. |

With the SSH HPA on, run the first upgrade to 3.12.1 or later in a maintenance window:

1. Before the upgrade, record the current count: `kubectl get hpa -n <namespace>`.
2. Run `helm upgrade`.
3. Confirm the HPA restored the count and the SSH pods are ready: `kubectl get hpa,deployment -n <namespace>`.

Later upgrades do not change `spec.replicas`, and the HPA stays in control.

## Modern PAM

Modern PAM is the next generation of the Akeyless remote access bastion, in an internal release for testers. It installs beside this
gateway, from the Modern PAM chart bundled here under the alias `modernPam`. It is off by default.

Install it into a namespace of its own, so you can see exactly what it created and remove it cleanly. The bastion
needs a Secret that holds its own access key, created first in that namespace:

```bash
kubectl create namespace akeyless
kubectl -n akeyless create secret generic akeyless-modern-pam-broker --from-literal=accessKey=<the access key>
helm install gateway akeyless/akeyless-gateway --namespace akeyless -f values.yaml
```

```yaml
modernPam:
  enabled: true
  broker:
    accessId: p-xxxxxxxxxxxx          # an API key identity of its own, not the gateway's
    existingSecret: akeyless-modern-pam-broker # a Secret holding that identity's key under the key accessKey
    allowInProcessNonProduction: true # required to run it, and NON-PRODUCTION ONLY: the broker shares the bastion's process, so use it for evaluation
  ssh:
    enabled: true
    caPublicKey: ssh-rsa AAAA...      # the gateway's SSH certificate issuer public key
    knownHosts:
      entries: ["[10.0.0.5]:22 ssh-ed25519 AAAA..."]   # one per target. Browser and SSH sessions to a target that is not listed are refused
```

### The `modernPam` keys

| Key | What it does | Default |
|---|---|---|
| `enabled` | Installs Modern PAM beside the gateway | `false` |
| `gateway.url` | Overrides the gateway API address Modern PAM finds by itself. Ends in `/v2` | derived |
| `gateway.configUrl` | Overrides the gateway configuration address, where Modern PAM registers and reports sessions | derived |
| `gateway.wait.timeout` | How long the pod waits for the gateway before it starts | `5m` |
| `broker.accessId` | The access id of the identity Modern PAM signs in with. Required | none |
| `broker.existingSecret` | The Secret that holds that identity's access key. Required | none |
| `broker.accessKeyKey` | The key inside that Secret | `accessKey` |
| `broker.allowInProcessNonProduction` | Accepts that this build is for evaluation, not production. Required to start | `false` |
| `ssh.enabled` | Turns the SSH gate on. Needs `ssh.caPublicKey` | `false` |
| `ssh.caPublicKey` | The gateway's SSH certificate issuer public key, one line | none |
| `ssh.knownHosts.entries` | The host key of every target, in `known_hosts` format. A target that is not listed is refused | none |
| `ssh.knownHosts.existingSecret` | A Secret you manage that holds the same file | none |
| `ssh.service.port` | The port clients dial on the SSH Service. The container always listens on 2222, and `22` is allowed here | `2222` |
| `ssh.service.type` | How the SSH Service is published. `ClusterIP` is reachable only inside the cluster | `ClusterIP` |
| `ssh.service.loadBalancerSourceRanges` | The client addresses a load balancer admits. Empty admits every address | none |
| `web.enabled`, `web.port` | The browser session gate and its port | `true`, `8888` |
| `control.port` | The port of the API the gateway uses to start sessions. It never leaves the cluster | `9900` |
| `ingress.enabled`, `ingress.rules` | Publishes the web gate through your ingress controller, one host name per rule | `false` |
| `replicaCount` | Modern PAM runs one replica, and a larger number is refused with the reason | `1` |
| `podDisruptionBudget.enabled` | A budget that allows one disruption | `false` |
| `extraEnv` | Extra environment variables. Settings Modern PAM manages itself are refused here | none |
| `image.digest` | The bastion image, pinned by digest. A released chart carries the digest its release signed | empty in this snapshot |

- **Modern PAM finds this gateway by itself.** The chart writes the gateway Service's address to the ConfigMap
  `<release>-pam-gateway`, as `http://<gateway-service>.<namespace>.svc.<cluster-domain>:<gateway.service.port>`
  with `/api/v2` for the API, and `https` when `globalConfig.TLSConf.enabled` is true. `<gateway-service>` is the
  gateway's own name, so `fullnameOverride` and `nameOverride` apply, and `<cluster-domain>` is `clusterDomain`,
  `cluster.local` by default. Modern PAM reads it when its pod starts, so after you change any of those, restart it
  with `kubectl -n <namespace> rollout restart deployment -l app.kubernetes.io/instance=<release>,app.kubernetes.io/name=akeyless-modern-pam`,
  which finds it under any `modernPam.fullnameOverride`. Set `modernPam.gateway.url`
  or `modernPam.gateway.configUrl` only to reach the gateway another way, and each one you set wins over its derived
  address. With the gateway's TLS on, Modern PAM checks the gateway certificate against that Service name, so the
  certificate must cover it and its CA goes in `modernPam.gateway.caBundle.existingSecret`, or set both URLs to an
  address the certificate does cover.
- **Three values decide whether anything works.** `modernPam.broker.allowInProcessNonProduction: true` accepts that
  this build is for evaluation, and without it the pod refuses to start. `modernPam.ssh.knownHosts.entries` lists the
  host key of every target (`ssh-keyscan -p <port> <target>`), and a target that is not listed is refused, unless
  `modernPam.ssh.knownHosts.allowUnverifiedNonProduction` turns checking off. `modernPam.ssh.caPublicKey` is the
  gateway's SSH certificate issuer key when SSH is on.
- **If you restrict what the bastion's identity may do on the gateway,** list its access id under
  `globalConfig.allowedAccessPermissions` with `sra_config` (it registers and reports through that route) and, when
  it serves dynamic secrets (databases, Kubernetes, remote desktop producers), `dynamic_secret` too. With `sra_config`
  alone every dynamic secret session fails with "NotAllowedForThisGateway". Restart the gateway after you change the
  list, it reads it at start. An empty list gives every authorized identity the admin permission, which covers both.
- **Remote desktop certificates** are checked against the gateway's certificate store, which you fill with
  `akeyless gateway update certificate-store`. Modern PAM reads it from the derived configuration address, or from
  `modernPam.gateway.configUrl` when set.
- **Upgrading from an earlier chart changes nothing until you turn Modern PAM on.** `helm upgrade --reuse-values`
  from a release without a `modernPam` key renders no Modern PAM object and does not touch the gateway. Turning it
  on adds two environment variables to the gateway, so its pods restart once, and turning it off restarts them again.
  Turn it on with `--reset-then-reuse-values`. A plain `--reuse-values` from an earlier chart lacks this chart's
  `modernPam.nameOverride`, so the render is refused with a message saying how to proceed.
- **One of `sra.enabled` or `modernPam.enabled`.** A release with both on is refused when it renders. To move a
  release from the current bastion to Modern PAM set `sra.enabled: false` and `modernPam.enabled: true` in the same
  `helm upgrade`, and `helm rollback` returns it to the current bastion. To run both in one estate, use two releases on
  two clusters, each with its own gateway. Upgrade with `--reset-then-reuse-values`: a plain `--reuse-values` from a
  release made with an older chart fails on keys this chart added since. Copy the current bastion's
  `sra.sshConfig.CAPublicKey` to `modernPam.ssh.caPublicKey`, which Modern PAM requires, and set the broker's
  `accessId` and `existingSecret`. After a rollback the release's manifest is identical to the revision it returned to.
- **Moving from the current bastion changes what users connect to.**
  - The SSH Service changes from `ssh-<release>-akeyless-gateway`, a LoadBalancer on port 22 by default, to
    `<release>-akeyless-modern-pam-ssh`, a ClusterIP on port 2222. Nothing outside the cluster can connect until you set
    `modernPam.ssh.service.type` (and `loadBalancerSourceRanges`), and a new load balancer has a new address.
  - Clients dial the Service port, 2222 by default. To keep port 22 for your users, set `modernPam.ssh.service.port: 22`,
    and the Service forwards it to the bastion, which always listens on 2222. A load balancer or proxy of your own in
    front that answers on 22 is the other way.
  - The current bastion's web volumes carry no keep policy by default, so turning `sra.enabled` off deletes them, and a
    rollback recreates them empty. Back up what you need from them first, or keep a volume by setting
    `helm.sh/resource-policy: keep` under its `annotations` in `sra.webConfig.persistence.volumes` before you move.
    A kept claim stays after the move and after an uninstall, so delete it by hand when you no longer need it.
  - Clients see a changed SSH host key once.
  - Rolling back recreates the current bastion's SSH Service, again with a new load balancer address.
- **One web path.** By default the gateway proxies the Modern PAM web console. Turning on `modernPam.ingress.enabled`
  makes the ingress the path and the gateway stops proxying to it, so the two never serve the same console.
- **A gateway release with bastion registration** (5.8.0 and later) lists the Modern PAM bastion for the CLI. Before it,
  name it with `akeyless connect --via-sra <host>:<port>`.

Everything else about Modern PAM itself, such as replicas, host keys, recording and the full list of keys, is in the
bundled chart's [README](charts/akeyless-modern-pam/README.md). Its keys are written there without the `modernPam.` prefix.

## Cluster DNS Domain

Clusters whose DNS search domain is not the default `svc.cluster.local` (for example `svc.custom.local`) must set `clusterDomain` so SRA internal service URLs resolve correctly:

```yaml
clusterDomain: custom.local
```

## Extra Volumes and Volume Mounts

To add custom Kubernetes volumes to the Gateway pod and mount them into the Gateway container, configure `gateway.deployment.extraVolumes` and `gateway.deployment.extraVolumeMounts`:

```yaml
gateway:
  deployment:
    extraVolumes:
      - name: custom-secret
        secret:
          secretName: custom-secret
    extraVolumeMounts:
      - name: custom-secret
        mountPath: /etc/custom-secret
        readOnly: true
```

## Claude Workload Identity Federation

A Claude target that uses Gateway Cloud Identity presents a Kubernetes service account token to Anthropic. The default token at `/var/run/secrets/kubernetes.io/serviceaccount/token` cannot be sent: its audience is the Kubernetes API server. Pick one of two Token Sources on the target, then set up the Claude Console.

Run the Gateway as a dedicated service account (`globalConfig.serviceAccount.create: true` or `globalConfig.serviceAccount.serviceAccountName`). On `default`, every pod in the namespace that runs as `default` can get the same Anthropic-audience token and pass the rule.

In the Claude Console (Settings → Workload identity), for both sources:

- Register the cluster's service account issuer (`kubectl get --raw /.well-known/openid-configuration` prints it). Anthropic must reach its discovery document and JWKS; on AKS, enable the OIDC issuer first. A cluster whose issuer is not public can use inline keys instead, which must be updated after every signing key rotation.
- Create a federation rule with subject `system:serviceaccount:<namespace>:<service account>`, audience `https://api.anthropic.com`, and `token_lifetime_seconds` of 1200 or more.
  The service account comes from `globalConfig.serviceAccount`: `serviceAccountName` when set, otherwise `<release>-akeyless-gateway` with `create: true`, or `default` with `create: false`. Read it from the Deployment, named `<gateway.namePrefix>-<fullname>`: `unified-<release>-akeyless-gateway` by default, or `unified-<release>` when the release name already contains `akeyless-gateway`. Use the actual name if you set `gateway.namePrefix`, `nameOverride` or `fullnameOverride`:
  `kubectl -n <namespace> get deploy unified-<release>-akeyless-gateway -o jsonpath='{.spec.template.spec.serviceAccountName}'`

### Token Source = Kubernetes (no volume)

With Token Source **Kubernetes** (`wif_identity_token_source: kubernetes`), the Gateway requests a 10-minute token for its own service account, with audience `https://api.anthropic.com`, from the Kubernetes API before every exchange. No volume is mounted. Enable the Role that allows it:

```yaml
globalConfig:
  serviceAccount:
    create: true   # service account <release>-akeyless-gateway
gateway:
  anthropicWorkloadIdentity:
    tokenRequest:
      enabled: true
```

See the [3.14.0 upgrade note](#3140-claude-workload-identity-federation) for the permission the `helm upgrade` user needs. Requires the first Gateway release after 5.7.1 that lists the Kubernetes token source for the Claude target in its release notes. Without the Role, saving the target fails with "may not request tokens".

### Token Source = File (mounted token)

The Gateway reads its identity token from `/var/run/secrets/anthropic.com/token`. Enable `gateway.anthropicWorkloadIdentity` to mount a token for Anthropic. This also works on Gateways released before the Kubernetes source:

```yaml
gateway:
  anthropicWorkloadIdentity:
    enabled: true
    # audience: https://api.anthropic.com
    # expirationSeconds: 600
```

Requires Gateway 5.7.0 or later (Claude target with Gateway Cloud Identity). Scanning Anthropic with an `org:admin` rule needs the first Gateway release after 5.7.1. On an older Gateway the value only adds an unused file.

If you already mount a token at `/var/run/secrets/anthropic.com` through `gateway.deployment.extraVolumes` and `extraVolumeMounts`, remove that volume and mount before you enable the value. The chart fails the render otherwise, because the API server rejects two mounts at one path.

Keep `expirationSeconds` at 600. Anthropic accepts each token (`jti`) once, and Kubernetes rotates the token after 80% of its lifetime, so a longer lifetime makes refreshes fail until the token rotates. One Gateway token serves one set of Claude federation IDs. After the Gateway process restarts inside the same pod (for example an auto-update), the token in the file was already exchanged, so Anthropic refuses it (`jti_reused`) until the kubelet rotates the file, about 8 minutes with 600 s. A new pod gets a new token and is not affected.

## Custom CA

Environments that re-sign outbound TLS with an internal CA (a TLS-intercepting proxy), or that reach internal services signed by a private CA, must trust that CA from the first outbound connection. The Gateway uses `gateway.customCA`. The SRA web and SSH deployments use `sra.customCA`. The two are independent: set both when both components need the CA.

```yaml
gateway:
  customCA:
    enabled: true
    mode: "extend"            # or "replace"
    volumeName: "ca-certificates"
    volumeType: "configMap"   # or "secret"
    volumeSourceName: "<configmap-or-secret-name>"

sra:
  customCA:
    enabled: true
    mode: "extend"
    volumeName: "ca-certificates"
    volumeType: "configMap"
    volumeSourceName: "<configmap-or-secret-name>"
```

| Value | Default | Meaning |
| --- | --- | --- |
| `enabled` | `false` | Off renders nothing for the component. |
| `mode` | `extend` | How the bundle reaches the container trust store. See [Modes](#modes). |
| `resources` | `{}` | Requests and limits for the `custom-ca-trust` init container in `extend` mode. Empty gives it the same resources as the component container (`gateway.resources`, `sra.webConfig.resources`, `sra.sshConfig.resources`, with the `strictSecurityPolicy` defaults), so a namespace quota or limit range admits it as it admits that container. An init container does not add to the pod's scheduled requests. |
| `volumeName` | `ca-certificates` | Name of the pod volume that holds the bundle. |
| `volumeType` | `configMap` | `configMap` or `secret`, case-insensitive. Any other value fails the render. |
| `volumeSourceName` | `""` | Name of the ConfigMap or Secret. Required when `enabled` is true. It must have the key `ca-certificates.crt`, which holds one or more PEM certificates. |

### Modes

| | `extend` (default) | `replace` |
| --- | --- | --- |
| What the bundle holds | Only your CAs: the proxy CA, internal roots, intermediates. | Every CA the container trusts, public roots included. |
| Effect on the image trust store | Your CAs are added. The public roots in the image stay trusted. | The bundle is mounted over `/etc/ssl/certs/ca-certificates.crt` and hides the image's file. |
| Pod changes | An init container, `custom-ca-trust`, runs the same image. It copies `/etc/ssl/certs` and `/usr/local/share/ca-certificates` into `emptyDir` volumes, appends the bundle to `ca-certificates.crt`, and adds it as `custom-ca.crt` for `update-ca-certificates`. The container mounts both volumes. | One `subPath` mount. No init container. |
| Gateway CA Certificate Store | Works. Certificates added at runtime are added beside your CAs. | `update-ca-certificates` cannot replace the mounted file, so certificates added at runtime do not reach the system trust store. |
| With `gateway.deployment.readOnlyRootFilesystem` | Supported. The init container fills the same trust volumes, and the image's startup seed does not overwrite the bundle. | Not recommended. The bundle must hold every CA. |

`extend` accepts a full bundle too: roots that are already in the image are trusted twice, which has no effect.

When the Gateway release already uses `/etc/ssl/certs` or `/usr/local/share/ca-certificates`, `gateway.customCA` renders as `replace`, so the pod spec stays as it was. That is the case for a `gateway.deployment.extraVolumeMounts`, `gateway.persistence.mountPath` or `gateway.secretsStore.mountPath` on either path, or a `gateway.deployment.extraVolumes` entry named `etc-ssl-certs` or `usr-local-ca-certificates` without `readOnlyRootFilesystem`. Remove that mount to get `extend`.

In `extend` the init container parses each certificate in the bundle. When a certificate does not parse, it logs a warning and the pod starts as before: `kubectl logs <pod> -c custom-ca-trust` shows `customCA: warning: ... holds N PEM certificates and M parse`. TLS clients skip a certificate that does not parse, so that CA is not trusted. The usual cause is a bundle written on one line, for example with `kubectl create secret --from-literal`: create it with `--from-file` instead, so each `-----BEGIN CERTIFICATE-----` and `-----END CERTIFICATE-----` marker sits on its own line.

`custom-ca-trust` runs the component's own image, so `extend` needs `/bin/sh`, `cp`, `cat` and `printf` in that image, as the Gateway and SRA images have. The check also uses `awk`, `tr` and `openssl`, and is skipped when the image lacks `awk` or `openssl`. With a custom image that has no shell, the init container fails and the pod does not start: use `mode: replace`.

### Build a bundle for replace mode

Start from the bundle in the image you run, then add your CAs:

```bash
docker run --rm --entrypoint cat akeyless/gateway:<tag> /etc/ssl/certs/ca-certificates.crt > ca-certificates.crt
cat private-root.crt private-intermediate.crt >> ca-certificates.crt
kubectl -n <namespace> create configmap <name> --from-file=ca-certificates.crt
```

Use `akeyless/zero-trust-bastion:<tag>` for the SRA bundle.

### Verify

From a running Gateway pod, check that a public chain and a chain signed by your CA both verify. Pass `-CAfile`: the `openssl` binary in the Gateway image does not read `/etc/ssl` by default, so without it every chain fails to verify.

```bash
kubectl -n <namespace> exec deploy/<gateway-deployment> -- sh -c \
  'echo | openssl s_client -CAfile /etc/ssl/certs/ca-certificates.crt -connect <host>:<port> -servername <host> 2>&1 | grep "Verify return code"'
```

Expect `Verify return code: 0 (ok)` for a public endpoint, for example the message queue on port 5671, and for an internal endpoint signed by your CA.

### Rotate the bundle

The bundle is read when the pod starts. In both modes a changed ConfigMap or Secret does not reach a running pod. Restart the pods after a change:

```bash
kubectl -n <namespace> rollout restart deployment/<deployment>
```

## Extra Objects

`extraObjects` renders additional Kubernetes manifests as part of the release. Each entry is rendered with `tpl`, so it can reference `.Release`, `.Chart` and `.Values`. Custom resources require their CRDs to be installed before the release.

```yaml
extraObjects:
  - apiVersion: v1
    kind: ConfigMap
    metadata:
      name: "{{ .Release.Name }}-extra"
      namespace: "{{ .Release.Namespace }}"
    data:
      chart: "{{ .Chart.Name }}-{{ .Chart.Version }}"
```

An entry is either a map or a string (`- |`). What the chart does to each:

| | String entry | Map entry |
|---|---|---|
| Values and types | exactly as written | numbers are read as 64-bit floats: `1.0` renders as `1`, integers above 2^53 lose precision |
| Templated values | keep their type: `{{ .Values.x }}` renders a number | always strings: `"{{ .Values.x }}"` renders `'3'` |
| Key order, quoting, comments | kept | keys sorted, quoting normalized, comments dropped |
| `{{ }}` anywhere in the object | evaluated as a template | evaluated as a template |

The chart tests cover values and types, templated values and `{{ }}` handling. Key order, quoting and comments follow Helm and are not tested here.

To pass a literal `{{ }}` through, for example a Prometheus alert using `{{ $labels.instance }}`, escape it as `{{ "{{" }}` and `{{ "}}" }}`. Use a string entry when a field needs an exact value or a templated number or boolean:

```yaml
extraMinAvailable: 1
extraObjects:
  - |
    apiVersion: policy/v1
    kind: PodDisruptionBudget
    metadata:
      name: "{{ .Release.Name }}-extra"
      namespace: "{{ .Release.Namespace }}"
    spec:
      minAvailable: {{ .Values.extraMinAvailable }}
```

## Cluster Cache Labels

Admission policies that require a label on every workload (for example a Kyverno policy on Services and Deployments) need it on the standalone cache objects as well. Each key adds labels to one object and defaults to `{}`:

```yaml
globalConfig:
  clusterCache:
    service:
      labels:
        example.com/app-id: "1234"
    deployment:
      labels:
        example.com/app-id: "1234"
    pod:
      labels:
        example.com/app-id: "1234"
```

| Value | Object |
| --- | --- |
| `globalConfig.clusterCache.service.labels` | cache Service (`<fullname>-cache-svc`) |
| `globalConfig.clusterCache.deployment.labels` | cache Deployment (`<fullname>-cache`) |
| `globalConfig.clusterCache.pod.labels` | cache pod template |

The chart's own labels stay on every object, and a key the chart already sets on that object is refused at render time:

| Value | Refused keys |
| --- | --- |
| `pod.labels` | `name`, `component` (the Deployment selector and the cache Service select pods by them) |
| `deployment.labels` | `name`, `component` and the chart labels |
| `service.labels` | the chart labels |

The chart labels are `helm.sh/chart` and `app.kubernetes.io/` `name`, `instance`, `version`, `managed-by` and `part-of`. Any other key, `app.kubernetes.io/component` included, is passed through.

`cacheHA` (Redis HA) does not use these values.

## Strict Security Policy (Kyverno/PSA Compliance)

For environments requiring Kyverno or Pod Security Admission (PSA) `restricted` profile compliance, enable the `strictSecurityPolicy` toggle:

```bash
helm install gateway akeyless/akeyless-gateway \
  --set strictSecurityPolicy.enabled=true \
  --set globalConfig.gatewayAuth.gatewayAccessId=<your-access-id> \
  --set globalConfig.gatewayAuth.gatewayAccessType=access_key \
  --set globalConfig.gatewayAuth.gatewayCredentialsExistingSecret=<your-secret>
```

This enforces:
- **Non-root execution** (`runAsUser: 1001`, `runAsNonRoot: true`)
- **Capability drops** (`drop: [ALL]`)
- **No privilege escalation** (`allowPrivilegeEscalation: false`)
- **Explicit resource limits** (CPU/memory)
- **Seccomp profile** (`RuntimeDefault`)

**Applies to:** Gateway, Cache, SRA Web Bastion

**SRA SSH Bastion:** Phase A interim hardening (narrow capabilities, documented Kyverno exception). See [STRICT_SECURITY_POLICY.md](./STRICT_SECURITY_POLICY.md) for full details, SSH exception requirements, and Phase B roadmap.

For comprehensive documentation, troubleshooting, and validation steps, see **[STRICT_SECURITY_POLICY.md](./STRICT_SECURITY_POLICY.md)**.

## Read-Only Root Filesystem

For environments that require an immutable container root filesystem, enable `gateway.deployment.readOnlyRootFilesystem`:

```yaml
gateway:
  deployment:
    readOnlyRootFilesystem: true
```

The feature is **opt-in and default-off**. When false, the deployment is unchanged. When true, the chart:

- Sets the container `securityContext.readOnlyRootFilesystem: true` (also works alongside `strictSecurityPolicy.enabled`).
- Injects `READ_ONLY_ROOT_FS=true`, which tells the Gateway image to redirect its startup writes to writable volumes.
- Mounts `emptyDir` volumes for the paths the Gateway writes at runtime: `/tmp`, `/run`, `/akeyless/tmp`, `/akeyless/bin`, `/var/run/akeyless`, `/var/log/akeyless`, `/var/log/supervisor`, `/var/akeyless/conf`, `/app`, `/download_center`, `/usr/local/share/ca-certificates`, `/etc/ssl/certs`, and the Gateway config dir.
- On startup, the Gateway image seeds `/usr/local/share/ca-certificates` and `/etc/ssl/certs` from image-baked trust stores so `update-ca-certificates` and the CA Certificate Store work under read-only rootfs.

**Requirements and limitations:**

- **Minimum Gateway image version:** requires a Gateway image that supports `READ_ONLY_ROOT_FS` (image version `5.0.0` or later). CA Certificate Store with full OS trust store support requires an image that includes CA trust-store seed paths (`/opt/akeyless/ca-certificates-seed`, `/opt/akeyless/ssl-certs-seed`). Enabling the flag against an older image sets the env var but the image will attempt to write to the read-only rootfs and fail to start.
- **Logging:** logs go to stdout/stderr (collected by the container runtime). File-based logging to the rootfs is not supported in this mode — including the `LOG_FORWARDING` env that would write `~/.akeyless/logand.conf` (skipped when `READ_ONLY_ROOT_FS=true`).
- **Splunk forwarder / file-based log forwarding:** not supported under a read-only rootfs.
- **FIPS:** supported. Under a read-only rootfs the image activates FIPS via `OPENSSL_CONF` and selects the FIPS binary without mutating the rootfs.

### Cluster cache

`gateway.deployment.readOnlyRootFilesystem` covers the Gateway container only. The standalone cluster cache has its own value, available from chart version `3.18.0`:

```yaml
globalConfig:
  clusterCache:
    readOnlyRootFilesystem: true
```

It is also **opt-in and default-off**. When true, the cache container gets `securityContext.readOnlyRootFilesystem: true`. Without `strictSecurityPolicy.enabled` it is added to the `containerSecurityContext` the cache uses; with it, the fixed strict settings stay and only this field changes. No extra volumes are needed: Redis writes only to `/data`, which is always a mounted volume (the PVC when `globalConfig.clusterCache.persistence.enabled` is true, otherwise an `emptyDir`).

- `globalConfig.clusterCache.extraArgs` that make Redis write outside `/data` (`--dir`, `--logfile`, `--unixsocket`, `--pidfile`) are not supported in this mode.
- `cacheHA` (Redis HA) does not use this value. Set the `redis-ha` subchart value instead, which covers its init, Redis, Sentinel and split-brain containers:

```yaml
cacheHA:
  enabled: true
  containerSecurityContext:
    readOnlyRootFilesystem: true
```

### SRA Web

The SRA Web pod has its own value, available from chart version `3.19.0`:

```yaml
sra:
  webConfig:
    deployment:
      readOnlyRootFilesystem: true
```

It is **opt-in and default-off**, with or without `strictSecurityPolicy.enabled`. When true:

- The SRA Web container runs with `securityContext.readOnlyRootFilesystem: true`.
- An init container, also read-only, runs the same image and copies `/etc/guacamole`, `/home/akeyless`, `/opt/tomcat/webapps`, `/portal/static` and `/var/lib/postgresql/14/portal` to an `emptyDir` volume.
- That volume is mounted over those paths and over the empty paths the container writes: `/opt/tomcat/logs`, `/opt/tomcat/temp`, `/opt/tomcat/work`, `/run/postgresql`, `/shared-folder`, `/tmp`, `/var/lib/php/sessions` and `/var/log/postgresql`.
- Recordings stay on the volume from `sra.webConfig.persistence.volumes`. Without it they are on the `emptyDir` and are lost with the pod, as before.

### SRA SSH

A read-only root filesystem is not supported. The SSH bastion runs as root with `SYS_ADMIN`, creates a system user per session and changes files in `/etc`. A policy that requires a read-only root filesystem needs an exception for the `ssh-*` pods, see [STRICT_SECURITY_POLICY.md](./STRICT_SECURITY_POLICY.md).

## User Namespaces (`hostUsers`) - OpenShift

For OpenShift, or any Kubernetes cluster with user namespaces enabled, you can run the pods in their own Linux user namespace. Container UIDs, including root, then map to an unprivileged range on the node.

```yaml
gateway:
  deployment:
    hostUsers: false
    securityContext:
      enabled: true      # OpenShift restricted-v3: pins the Gateway to UID/GID 1001 (see below)
globalConfig:
  clusterCache:
    hostUsers: false     # the standalone cache pod; restricted-v3 rejects pods that do not set it
sra:
  webConfig:
    deployment:
      hostUsers: false   # only relevant when sra.enabled=true
```

The feature is **opt-in**. When `hostUsers` is unset, the field is not rendered and the manifest is unchanged. A value of `false` is rendered as `hostUsers: false` in the pod spec.

**Gateway UID/GID (`gateway.deployment.securityContext`):** the Gateway image runs as UID 1001. On OpenShift `restricted-v3` assigns UID 1000 to the pod, which cannot write `/home/akeyless` (owned by `1001:0`), so the Gateway fails to start. Set `gateway.deployment.securityContext.enabled: true` to render `runAsUser: 1001`, `fsGroup: 1001` and `fsGroupChangePolicy: OnRootMismatch`. The block is disabled by default, so existing installs are unchanged. SRA Web already runs as UID 1001 and needs no override.

> **Upgrade note:** the defaults of `gateway.deployment.securityContext.runAsUser` and `fsGroup` changed from `0` to `1001`. If you previously set `securityContext.enabled: true` without your own IDs, the Gateway ran as root and now runs as 1001. Set `runAsUser: 0` and `fsGroup: 0` explicitly to keep the previous behavior. Set `fsGroupChangePolicy: ""` to omit that field.

**Requirements and limitations:**

- The cluster needs user-namespace support: the Kubernetes feature, a container runtime that supports it, and a recent kernel.
- Every volume the pod mounts must support idmap mounts. This includes `sra.webConfig.persistence.volumes`, `gateway.persistence` and `globalConfig.clusterCache.persistence` when enabled. NFS volumes do not support idmap mounts, so a pod with `hostUsers: false` that mounts one does not start. Use a storage class backed by a filesystem with idmap support, such as ext4, xfs, btrfs or tmpfs, or leave `hostUsers` unset.
- With `hostUsers: false`, the pod cannot use `hostNetwork`, `hostPID` or `hostIPC`.
- The SRA SSH bastion (`sra.sshConfig`) is not covered. It needs root, extra capabilities and mounts for its chroot sessions.
- **Cache:** the `restricted-v3` SCC rejects any pod that does not set `hostUsers: false`, so set `globalConfig.clusterCache.hostUsers: false` as well when the standalone cache is enabled (the default).
- **Redis HA (`cacheHA.enabled=true`):** the `redis-ha` subchart has no `hostUsers` option, so this chart cannot set it on those pods. They are not admitted by `restricted-v3`. On OpenShift the subchart removes its default `runAsUser`/`fsGroup`, so those pods are expected to run under `restricted-v2`. Verify this on your cluster.
- On OpenShift, you can pin the SCC with the pod annotation `openshift.io/required-scc: restricted-v3`. The chart does not set it. Add it yourself through `gateway.deployment.pod.annotations` (Gateway), `globalConfig.clusterCache.pod.annotations` (cache) or `sra.webConfig.deployment.annotations` (SRA Web).
- To verify, check that `/proc/self/uid_map` in the container shows a non-identity mapping.

## Argo CD Instructions
When deploying the Akeyless Gateway with Argo CD, follow these instructions:
```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
spec:
  project: <argocd project>
  source:  
    chart: akeyless-gateway
    repoURL: https://akeylesslabs.github.io/helm-charts
    targetRevision: <chart version>
  ...
  destination:
    name: <k8s destination cluster name>
    namespace: <k8s destination namespace>
  ...
  syncPolicy:
    # automated:
    #   # prune: true
    #   # selfHeal: true
    syncOptions:
    - RespectIgnoreDifferences=true
    - ApplyOutOfSyncOnly=true # optional
    # - CreateNamespace=true # optional
  ignoreDifferences:
  - kind: Secret
    name: <release-name>-cache-secret
    namespace: <k8s destination namespace>
    jsonPointers:
      - /data/cache-pass
  - kind: Secret
    name: <release-name>-cluster-cache-ha
    namespace: <k8s destination namespace>
    jsonPointers:
      - /data/redis-password
  - kind: Secret
    name: <release-name>-cache-encryption-key
    namespace: <k8s destination namespace>
    jsonPointers:
      - /data/cluster-cache-encryption-key
  - kind: Secret
    name: <release-name>-cluster-cache-ha-tls
    namespace: <k8s destination namespace>
    jsonPointers:
      - /data/ca.crt
      - /data/tls.crt
      - /data/tls.key
```

## Changing the password or TLS certificates for Cache HA
After changing the password or TLS certificates for Cache HA, you need to recreate the pods to apply the changes.
```shell
kubectl -n <namespace> get pods -l app=cache-ha -o name | while read pod; do kubectl -n <namespace> delete pod $pod; done
```
