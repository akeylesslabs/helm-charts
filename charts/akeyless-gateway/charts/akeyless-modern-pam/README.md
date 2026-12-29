# Akeyless Modern PAM chart

Installs the Modern PAM bastion and its remote-desktop engine (guacd). Usable standalone, and consumable as a
dependency by the unified `akeyless-gateway` chart. Every value is documented in `values.yaml` and checked by
`values.schema.json`, which rejects unknown keys so a mistyped value fails at install naming the key. The shape
of the chart is [ADR-0011](https://github.com/akeylesslabs/modern-pam/blob/main/docs/adr/0011-helm-chart-shape.md).

## Install a release

Each release publishes this chart as a private OCI package. The package needs read access, so log in to the
registry with an account that holds it, using a GitHub personal access token with the `read:packages` scope as the
password. Create the broker Secret next, then install. `<version>` is the release version you are testing,
for example `0.10.0`:

```bash
printf '%s' "$GITHUB_TOKEN" | helm registry login ghcr.io --username <github user> --password-stdin

read -rs KEY
printf '%s' "$KEY" | kubectl create secret generic pam-broker --namespace <namespace> --from-file=accessKey=/dev/stdin
unset KEY

helm install pam oci://ghcr.io/akeylesslabs/modern-pam/charts/akeyless-modern-pam \
  --version <version> --namespace <namespace> \
  --set gateway.url=https://akeyless-gateway.akeyless.svc.cluster.local:8000/api/v2 \
  --set broker.accessId=p-xxxxxxxxxxxx \
  --set broker.existingSecret=pam-broker \
  --set broker.allowInProcessNonProduction=true
```

From a checkout of this repository, install `./deploy/helm/akeyless-modern-pam` in place of the `oci://` reference
and drop `--version`. Customers do not pull this package, see
[Installing a released chart](#installing-a-released-chart).

The first three `--set` values are required, and the schema refuses an install without them. Nothing they name has
to exist for `helm template` or `--dry-run`, so a clean cluster can render the chart first. The fourth is required
too: until the broker runs as its own process, the privileged broker token shares the bastion's address space, and
the bastion refuses to start unless `broker.allowInProcessNonProduction` accepts that. Accepting it makes the
release fit for evaluation only, not for production.

**The broker Secret.** `broker.existingSecret` names a Secret in the release's namespace that holds the broker
identity's access key under the key `accessKey` (`broker.accessKeyKey` renames it). A Secret in another namespace,
or one without that key, keeps the pod from starting. The identity is an API key identity, and registering
this bastion with the platform needs the gateway's `sra_config` grant for it, which its admin permission covers.
See [Registration with the platform](https://github.com/akeylesslabs/modern-pam/blob/main/docs/migration/v1-to-v2.md#registration-with-the-platform).
The identity's role also needs read on every target a database dynamic secret is linked to (a target rule with
read), because the bastion takes that secret's TLS from its target. Without it such a session is refused with
`AKL-CNFG-004-01`.

**The gateway scheme.** The example URL is `https` because the scheme follows the gateway's TLS setting, and plain
HTTP to a TLS gateway fails the first check and the pod crash-loops, see
[A pod that will not stay up](#a-pod-that-will-not-stay-up). When the gateway's certificate is not publicly trusted, put its CA in
a Secret and name it in `gateway.caBundle.existingSecret`, see [The gateway URL](#the-gateway-url).

## First session, non-production

The quick install leaves the SSH gate off, so it serves no session. This install turns the gate on, trusts any
target host key, and opens one SSH session through a port-forward. Use it for evaluation only: while
`ssh.knownHosts.allowUnverifiedNonProduction` is on, nothing checks a target's host key, see
[Target host keys](#target-host-keys).

The gate trusts the session certificates the gateway signs, so it needs the public half of the key that signs the
SSH certificate issuer. Read it from the platform with the issuer's signer key item, which is the item the issuer
was created with in `--signer-key-name`:

```bash
CA_PUB="$(akeyless get-rsa-public --name <signer key item> | awk -F'- SSH: ' '/- SSH:/{print $2}')"

helm upgrade --install pam oci://ghcr.io/akeylesslabs/modern-pam/charts/akeyless-modern-pam \
  --version <version> --namespace <namespace> \
  --set gateway.url=https://akeyless-gateway.akeyless.svc.cluster.local:8000/api/v2 \
  --set broker.accessId=p-xxxxxxxxxxxx \
  --set broker.existingSecret=pam-broker \
  --set broker.allowInProcessNonProduction=true \
  --set ssh.enabled=true \
  --set "ssh.caPublicKey=${CA_PUB}" \
  --set ssh.knownHosts.allowUnverifiedNonProduction=true
```

Without `ssh.caPublicKey` the bastion serves no CLI connects (SSH, database and Kubernetes through `akeyless connect`), and Portal browser sessions work when `web.enabled` is true. Set it to your gateway's SSH certificate issuer public key to turn CLI connects on. Until then `akeyless connect` is refused with `AKL-CNFG-004-13`, which names this setting. With `ssh.enabled=true` and no key the chart publishes no SSH port, Service or host key, and the `ssh.service` settings take effect only once the key is set.

A key that is set must start with a key type, such as `ssh-rsa `, or the schema refuses it.
The SSH Service is `ClusterIP`, so forward its port to your machine and leave the command running:

```bash
kubectl port-forward --namespace <namespace> svc/pam-akeyless-modern-pam-ssh 2222:2222
```

The gateway has to reach the control API for the session to start, at the address under
[Ports and who reaches them](#ports-and-who-reaches-them). A gateway that runs on its own takes that address in its
`REMOTE_ACCESS_SSH_SERVICE_INTERNAL_URL` setting. Then connect, in a second terminal. `--via-sra` names the SSH
gate directly, so the session does not wait for the bastion to register:

```bash
akeyless connect -g <gateway url> --via-sra 127.0.0.1:2222 -c <ssh cert issuer> -n <ssh item> -t <user>@<target host>:22
```

To reach the gate without a port-forward, publish it as described under "Letting clients reach the SSH gate" in
[Ports and who reaches them](#ports-and-who-reaches-them).

## The gateway URL

The gateway serves API v2 on two ports under different prefixes, and both work. There is no permissions
difference, so choosing is routing.

| Base | Notes |
|---|---|
| `https://<gateway>.<ns>.svc.cluster.local:8000/api/v2` | The main service. **The scheme follows the gateway's TLS setting**, and plain HTTP to a TLS gateway returns 400. Needs `gateway.caBundle` unless the certificate is publicly trusted. |
| `http://<gateway>-internal.<ns>.svc.cluster.local:8080/v2` | Direct and **always plain HTTP**. The service exists only when the previous-generation bastion subtree is enabled. |

**The trap is mixing them up.** `:8000/v2` and `:8080/api/v2` are both wrong and both end in `/v2`, so the schema
cannot tell them apart. On port 8000 a wrong base fails quietly: the reachability probe passes and the first
session fails. A bare origin with no `/v2` is refused for the same reason. Run `modern-pam doctor` or `modern-pam
preflight` in the container after changing the URL.

**Bundled in the gateway chart, both addresses are found for you.** The akeyless-gateway chart sets
`gateway.fromGatewayChart` and publishes its own Service's address in the ConfigMap `<release>-pam-gateway`, with
its `fullnameOverride`, `nameOverride`, cluster domain, Service port and TLS setting applied, which a subchart
cannot see. An empty `gateway.url` or `gateway.configUrl` is then read from that ConfigMap when the pod starts,
and each one you set wins over it. The pod reads it only at start, so after a change to the gateway's name,
namespace, cluster domain, Service port or TLS setting, restart this Deployment. A standalone install still needs `gateway.url`. With the gateway's TLS off both
addresses are `http`, so the broker's token and the certificate store cross the cluster network unencrypted, as
they do with an `http` address you set by hand. With TLS on, the gateway certificate must cover the Service name,
and `gateway.caBundle` must carry its authority unless that authority is publicly trusted. Trusting the authority
does not make a certificate valid for a name it does not list.

Set `gateway.configUrl` to the gateway's configuration origin (for example
`https://<gateway>.<ns>.svc.cluster.local:8000`) so the gateway's certificate store reaches guacd, which a
browser desktop with a TLS certificate needs, and so browser desktops open on the keyboard layout set with
`akeyless gateway update remote-access --keyboard-layout`. The broker's access id needs the gateway's
`sra_config` grant for both, which its admin permission also covers. The same URL is where this bastion
registers with the platform every 60 seconds, so the console lists it and the Portal offers it. That needs a
gateway release carrying the registration route. Without the URL, the bastion is not registered and desktops use
the US layout.

`gateway.refusalReport: true` sends one red Failed row to the console's session list for a start refused for want
of an approved access request (`AKL-IDN-002-17`) or a justification (`AKL-IDN-002-02`), with the reason under View
Error, through the same URL. It is off by default because a platform that stores no end time on the first report
of a row turns it into a terminated session once the bastion stops. Turn it on once that platform release is live.
Rows are limited to one per user and item every 10 minutes, 6 a minute per user across items, and 1 a second
for the whole pod.

## What the schema refuses

Besides the three required values (`gateway.url` only for a standalone install) and unknown keys, the schema
refuses a port outside the valid range, an unknown log level, a malformed duration, a gateway URL that does not
end in the API path, a CA public key that does not start with a key type, and any block the templates read set
to `null` (a values file deletes a key rather than emptying it). It also refuses combinations that would render
something other than what the values say:

- A routable `control.service.type`, or any `control.service.annotations`, without
  `control.publishToUntrustedNetworks`. An annotation counts because it asks a platform controller to act on the
  Service, and several attach a load balancer to a `ClusterIP`. The chart gates on the act rather than listing
  annotations. The acknowledgement is checked again where the Service renders, so
  `--skip-schema-validation` cannot publish the control API unacknowledged. The three acknowledgements,
  `control.publishToUntrustedNetworks`, `broker.allowInProcessNonProduction` and
  `ssh.knownHosts.allowUnverifiedNonProduction`, count only as a boolean `true`: any other value, a quoted `"false"`
  included, is refused by name, with or without the schema.
- A routable type or any annotations on `ssh.service` while the gate is disabled, since no Service is rendered.
- Anything but the defaults on `web.service`. The console shares the internal Service with the control API, so
  publishing it on its own would publish the control API too. It leaves the cluster through the `ingress` block.
- `NodePort` on either Service without its `nodePort`, and on the internal Service with the console on without
  `control.service.webNodePort` as well, because a port Kubernetes allocates at install
  is not recorded anywhere a caller could read it, and the SSH gate would advertise a port it cannot know.
- `loadBalancerSourceRanges` or `externalTrafficPolicy` on a type they do not apply to, which would read as a
  firewall that is not there.
- An Ingress rule that names a Service or a port, an enabled Ingress with no rule, and an Ingress while
  `web.enabled` is false. The last is checked again where the Ingress renders, so `--skip-schema-validation`
  cannot route one to a Service that does not exist. So are a rule with no host name, a snippet annotation and
  a wildcard host with `tls` and no `existingSecret`.
- An Ingress path other than `/`, `pathType: Exact`, and a host name over 249 characters, which would make the
  derived Secret name too long.
- `ingress.existingSecret` or `ingress.certManager` without `ingress.tls`, which would read as TLS that is not
  there.
- Anything in `livenessProbe` or `readinessProbe` other than a timing.

To limit which RD Gateways an administrator login may be sent to, set `MODERN_PAM_RD_GATEWAY_ALLOWED_HOSTS` through
`extraEnv` to comma separated hosts, CIDR ranges and `*.suffix` entries. Unset limits nothing, and any other
gateway refuses the session with `AKL-PRT-006-05`. The port is ignored, a trailing dot is not stripped, a non-ASCII host
never matches, and an item that signs in to its gateway with the session's own login is not limited.

Two checks run during rendering. `extraEnv` may not carry a setting that switches off a guarantee (anonymous
authorization, an unverified target host key, an unvalidated remote-desktop certificate, an inline trust root,
the in-process broker), and it may not repeat a name the chart already sets, because `extraEnv` renders last
and a container takes the last duplicate. The service block is per port: a values file still carrying the old
single `service` key fails with `additional properties 'service' not allowed`, so move its type and
annotations under `ssh`, `web` and `control`.

Rendering also refuses two listeners on one port (`control.port`, and `ssh.port`, `web.port` and
`guacd.port` for whichever are on), because the second bind fails and the process exits.

## Starting the pod

One setting is a startup requirement, and the binary exits without it.

`broker.allowInProcessNonProduction` accepts that the privileged broker shares an address space with every
protocol engine. Until the broker runs as its own process there is no other posture, so **a deployment meant to
serve traffic sets this**, and it must never be true for production. It is the only route, and the same
setting is refused through `extraEnv`.

## Target host keys

`ssh.knownHosts` is the list of target host keys that both the SSH gate and the web console verify against. It is
optional. The chart mounts it whenever either is on, unless `ssh.knownHosts.allowUnverifiedNonProduction` turns
checking off. It is generated empty by default, and the pod starts either way. Empty is a strict policy, not a
missing one: every SSH target is refused until its key, or an authority that signed its host certificate, is listed.
A file with a line that does not parse is refused whole: the bastion stops at start with `AKL-CNFG-004-12` and names the line, never the key.

| Setting | What happens on connect |
|---|---|
| Keys listed in `ssh.knownHosts.entries` or `ssh.knownHosts.existingSecret` | A listed key connects. An unlisted one is refused with `AKL-NET-001-10`, and a key other than the listed one, or a revoked one, with `AKL-NET-001-11`. |
| Nothing listed, the default | Every SSH target is refused with `AKL-NET-001-10`, which tells the user an administrator has to trust the key. |
| `ssh.knownHosts.allowUnverifiedNonProduction: true` | Host keys are not checked at all. Not for production. |

Collect a key with `ssh-keyscan -p <port> <target>`, then check it before you list it. Whatever answered the scan,
or intercepted it, chose that key, so the scan alone proves nothing. Run `ssh-keygen -lf` on the scanned lines and
compare each fingerprint with one read on the target itself, from its console or your configuration management,
over a path other than the scan's. A listed key is the trust decision: the bastion sends the brokered login to
whatever host holds it. Only then add the lines to `ssh.knownHosts.entries`, or point
`ssh.knownHosts.existingSecret` at a Secret you manage. The list is matched by key type: the bastion asks each
target for a type the list holds for it first, so one line per target is enough, and a target covered by an
`@cert-authority` line connects with its host certificate. A command-line user reads one line, prefixed `Akeyless:` and ending
with the code, and their command exits with status 255, as ssh does for a connection it could not make. A browser user sees it as the reason the session ended.

`ssh.knownHosts.allowUnverifiedNonProduction` is for an evaluation where nobody has collected keys yet. While it
is on, anything answering on a target's address, or intercepting the connection, receives the brokered login and
sees the session. Any user allowed to connect can also send a static or rotated item's secret to a host they
control. It must never be true for production. The value is its own acknowledgement and the install
notes print a warning. It is refused beside listed keys, because a listed key wins over it and checking would stay
on, and the variables behind it are refused through `extraEnv`.

## SSH agent forwarding

`ssh.allowAgentForwarding: true` lets a session that asks with `akeyless connect --ssh-extra-args=-A` hop on from
the target with the brokered key, as the previous bastion did. A client's own `ssh -A` is answered false. The bastion serves the target an agent
holding the key, and the key never leaves the bastion. A password login is not forwarded, and neither is a
certificate whose issuer left out `permit-agent-forwarding`. The target's sshd must allow forwarding too. While the
session is open, root on the target, and on any host further along the chain, can sign with the key, which is why
it is off by default. Left unset, the variable is not rendered. `MODERN_PAM_SSH_ALLOW_AGENT_FORWARDING` is refused through `extraEnv`, so the value is the only way in.
It applies to browser SSH too, so the value renders whenever the SSH gate or the web console is on.

## SSH port forwarding

`ssh.allowPortForwarding` turns on `ssh -L`, `ssh -D`, `ssh -W` and `ssh -J` through the SSH gate. Each forward is
a channel on the session's own SSH connection to its target, so the target connects to the destination and the
bastion never does: a forward reaches what the target reaches with the item's login. That is the target's network
reach, not a fence: if the target can reach the bastion's cluster or a cloud metadata address, so can a forward, and
the target's own network policy is what keeps them apart. The target's sshd must allow forwarding too
(`AllowTcpForwarding`, `PermitOpen`). Remote forwards (`ssh -R`), Unix socket forwards, X11 and tunnels stay refused.

A forward is served only when the item allows both Upload Files and Download Files, because a forward carries any
bytes and would move files past either refusal. A certificate login whose issuer left out `permit-port-forwarding`
is refused too. Every forward writes `forward.opened` and `forward.closed`, with the bytes each way, and every
refusal writes `forward.refused` with its reason, a few a second per session and one record counting the rest
when the session ends. The recording holds one line per forward, never what it carried.

Left unset (null), the variable is not rendered and the gateway's `allow_port_forwarding` decides, off until the
gateway is read and says on. Set, the value wins over the gateway either way, `true` included, so a deployment
value of `true` keeps forwarding on even when an administrator turns it off on the gateway. The setting is read when
a session starts, so turning it off ends no forward that is already open. `MODERN_PAM_SSH_ALLOW_PORT_FORWARDING` is
refused through `extraEnv`, so the value is the only way in. Browser SSH has no forwards, so the value renders only
with the SSH gate on.

Turning it off governs only the bastion's own forward path: a user with a shell on the target can still run a
tunnel of their own there, as the shell's recording shows.

## SSH extra arguments and keepalive

`ssh.extraArgs` is the previous bastion's `SSH_EXTRA_ARGS`: SSH options for every session whose launch passes none,
`akeyless connect` without `--ssh-extra-args` and browser SSH alike. A launch's own arguments replace it whole. The
bastion applies the options it can map to its own target connection, a command, the terminal, algorithms,
ServerAlive, SetEnv and agent forwarding among them, and names the rest once in a startup warning and to each user.
Options that reach another host, run on the bastion, change the host key policy or forward ports are refused. It is a
default, not a floor: any arguments a user passes replace all of it, so it cannot enforce hardening. An `-A`
here still needs `ssh.allowAgentForwarding`. Arguments ssh would reject stop the pod from starting. Empty renders
nothing, and `MODERN_PAM_SSH_EXTRA_ARGS` is refused through `extraEnv`.

Both legs keep the previous bastion's keepalive: a probe every 120 seconds and a count of 2. A peer that stops
answering gets its probe and then 2 more intervals, so its connection closes about interval times (count + 1) after
its last answer, 360 seconds at the defaults. `ssh.keepalive.clientAliveInterval` and `ssh.keepalive.clientAliveCountMax` set the leg to the user's SSH
client, and render only while the SSH gate is served. `ssh.keepalive.serverAliveInterval` and
`ssh.keepalive.serverAliveCountMax` set the leg to the target, and render while the SSH gate or browser SSH is on. An
interval is a duration such as `"120s"` or `"1m30s"`, where the previous bastion took whole seconds, and the process
refuses to start on one above zero and under 1 second. A zero interval sends no probes, and a zero count never closes the connection. Left null, a value renders nothing and the default applies.
The four variables behind them are refused through `extraEnv`.

## Ports and who reaches them

Two Services. The internal one carries the control API and the web console as two named ports, closed to the
cluster by default. The SSH gate has its own, because it is the port users outside the cluster reach.

| Service | Port | Purpose | Reachable from |
|---|---|---|---|
| `<release>-akeyless-modern-pam` | `control` 9900 | Control API: `POST /v1/connect`, `POST /v1/prepare`, `/healthz`, `/readyz` | Inside the cluster. The gateway calls it |
| `<release>-akeyless-modern-pam` | `web` 8888 | Web console, when enabled | The gateway in cluster, or browsers through the `ingress` block |
| `<release>-akeyless-modern-pam-ssh` | `ssh.service.port`, 2222 by default, to the container's 2222 | SSH gate, when enabled with a CA key | Wherever clients are, usually outside |
| none | 4822 | Remote-desktop engine | This Pod only |

The gateway reaches the control API at `http://<release>-akeyless-modern-pam.<namespace>.svc.cluster.local:9900`
and the console at the same host on 8888.

A Service name is at most 63 characters, so the release name is at most 39: the chart refuses a longer one
rather than render a name the cluster rejects at install.

guacd speaks an unauthenticated protocol, so its confinement is two controls. The container binds
`127.0.0.1` inside the Pod's shared network namespace, which holds in any cluster, and `networkPolicy.enabled`
(on by default) admits only the three published ports, which holds where the CNI enforces policy.

The bind is passed as `args`, not `command`: the image's entrypoint runs `guacd -f -b 0.0.0.0 -L <level> "$@"`,
so the appended `-b 127.0.0.1 -l <guacd.port>` are the ones that take effect and the entrypoint's log-level handling
stays. The listener follows `guacd.port`, which is also the port in `MODERN_PAM_GUACD_ADDR`.

**Secrets as files.** Every secret setting `NAME` also accepts `NAME_FILE`, and setting both is refused. Give the
trust bundle as `MODERN_PAM_CA_BUNDLE_FILE` here, because the unified chart's plaintext-secret guard does not match that name.

`control.service` and `ssh.service` also take `nodePort`, `loadBalancerSourceRanges` and `externalTrafficPolicy`.
`web.service` stays at its defaults: the internal Service follows `control.service`.

**Letting clients reach the SSH gate.** It is the only port that answers clients outside the cluster:

```bash
--set ssh.service.type=LoadBalancer \
--set ssh.service.externalTrafficPolicy=Local \
--set 'ssh.service.loadBalancerSourceRanges[0]=203.0.113.0/24'
```

`Local` keeps the client's source address, which source-based policy and an investigator both read. The gate
tells clients which port to dial. That is the node port for a NodePort, otherwise `ssh.service.port`, and
`ssh.externalPort` overrides it only when something in front answers elsewhere.

**Port 22.** The container listens on `ssh.port`, 2222, because the bastion runs as non-root and cannot bind a
port below 1024. The Service publishes whatever `ssh.service.port` says, and forwards it to the container's
2222. Left empty, it publishes `ssh.port`, so 2222 by default. Set `ssh.service.port=22` to give clients the standard SSH port. The NetworkPolicy admits
the container's port, 2222, because it filters traffic at the pod.

**Publishing the control API** is the one thing you probably should not do. `control.service.type` stays
`ClusterIP` until `control.publishToUntrustedNetworks` is `true`, which only a deployment whose gateway runs
outside this cluster needs, and even then behind something that authenticates before the port answers. The
web console shares that Service, so it is published with the control API. On a `NodePort`,
`control.service.nodePort` pins the control port and `control.service.webNodePort` the console's. `ssh.service.annotations`
take whatever the platform needs.

## An Ingress for the web console

`ingress` puts an Ingress in front of the web console. It follows the gateway chart's `gateway.ingress` block,
with one difference: a rule takes a host name and no field that names a backend, so every rule routes to the
internal Service by its `web` port name and never to its `control` port. A free-form backend could put an
Ingress in front of the control API,
which leaves the cluster only behind `control.publishToUntrustedNetworks`. Annotations and `extraObjects` still
pass through as written and are the operator's own routing decision. Snippet annotations (a key ending in
`-snippet`) are refused, because one can route this Ingress to any Service.

The internal Service stays `ClusterIP`, so the Ingress controller has to reach the console without a node port:
one that targets pods or a `ClusterIP` Service, such as ingress-nginx, the AWS Load Balancer Controller with
`alb.ingress.kubernetes.io/target-type: ip`, or GKE with container-native load balancing. A controller that needs
a `NodePort` Service would need the internal Service published, and that publishes the control API too, so it
takes `control.publishToUntrustedNetworks`.

The console's routes are anchored at the root of its host, so the path is `/` and nothing else, and `pathType`
is `ImplementationSpecific` or `Prefix`. Give the console its own host name rather than a prefix on a shared one.
A wildcard host such as `*.example.com` with `tls` needs `existingSecret`, because `*.example.com-tls` is not a
valid Secret name.

```yaml
ingress:
  enabled: true
  ingressClassName: nginx
  rules:
    - hostname: pam.example.com
  tls: true            # Secret pam.example.com-tls, or ingress.existingSecret for every host
  certManager: true    # adds kubernetes.io/tls-acme, so cert-manager issues that Secret
```

**cert-manager.** `kubernetes.io/tls-acme` is acted on only when cert-manager has a default issuer configured
(its `ingressShim.defaultIssuerName` and kind). Without one no certificate is issued, the Secret never appears
and the controller serves its fallback certificate. Name the issuer instead, leaving `certManager` off:

```yaml
ingress:
  tls: true
  annotations:
    cert-manager.io/cluster-issuer: letsencrypt
```

**WebSocket timeouts.** A browser session is a WebSocket, and the console pings each one every 30 seconds, so an
idle session survives any controller whose idle timeout is longer than that, including ingress-nginx's
60-second default. A controller or load balancer whose timeout caps a connection's whole life, idle or not,
ends every session at that limit, so raise it to at least `defaultSessionTTL` wherever that controller is
configured. To raise ingress-nginx's idle limit, for example to an hour, set its two timeouts. Annotation values
are strings, so quote them or use `--set-string`:

```yaml
ingress:
  annotations:
    nginx.ingress.kubernetes.io/proxy-read-timeout: "3600"
    nginx.ingress.kubernetes.io/proxy-send-timeout: "3600"
```

**Which origin to list.** Both Portals, the one on your gateway and the SaaS Portal (`zerotrust.akeyless.io` or
your region's host), reach the web console through the gateway at `https://<gateway-host>:8000/sra/web-client`.
The console page then runs on the gateway's origin, and the gateway forwards it under an internal host name, so
list the gateway's public origin as the browser shows it, for example `https://gateway.example.com:8000`. That one
entry serves both Portals. Do not list the SaaS Portal host: the gateway already answers its version check, and a
second answer from the console makes the browser refuse it, so web desktop sessions do not open. If the console is
reached on its own host instead, through the chart's Ingress, list each Portal origin the browser opens it from.

**`web.allowedOrigins`.** List each origin as the browser sends it, `scheme://host[:port]`, for example
`https://gateway.example.com:8000` or `http://portal.example.com:3001`. That full form is the recommended one. A bare
`host[:port]`, such as `portal.example.com:3001`, is accepted too and matches any scheme the browser sends, plain
`http` included, which is why the full form is safer. Scheme and host are
compared without regard to case, a default port (80 for `http`, 443 for `https`) may be written or left out, and a
bare host with no port matches only a default port. The host matches only itself. A wildcard is never accepted,
whether `"*"` or a `*` or `?` inside a host such as `https://*.example.com`: the chart refuses it at render, and the
binary, run under Compose, drops it with a warning like any other malformed entry, so a Portal that reaches the console
directly, on another origin, launches only from a listed one.

A malformed entry never stops the bastion. The schema refuses an entry with a path or a scheme other than `http`
or `https` at render, and an entry that still reaches the binary malformed, such as one with a port that is not a
number, is dropped. The bastion logs one warning naming the entry and why, with the code `AKL-CNFG-004-17`,
preflight reports `WEB-ORIGINS` as WARN, and the other entries still apply, except as below. A browser on the dropped origin is
refused, as if the entry were not listed, and a list of nothing but malformed entries means same-origin only.
An entry carrying a user name or password (an `@`) is dropped, and so is every entry before it, because the
list is split on commas and a comma inside a password would leave pieces of it behind as entries. The warning says
so for each, and none of them is logged as written.

One list decides two checks. The Portal reads the console's `/info` cross-origin to pick its launch flow, and
`/info` answers with a CORS header only for an allowed origin, apart from the gateway's own answer described
above. Without it the Portal falls back to a flow that
opens web SSH only, so a web desktop does not launch. Every console WebSocket refuses any other origin with a 403.

Both checks also accept an `Origin` that matches the request's `Host` header with nothing listed.
ingress-nginx passes the client's `Host` through, so a console opened on the Ingress host needs no entry for its
own sockets. List the Ingress origin, for example `https://pam.example.com`, when the controller rewrites `Host`
(ingress-nginx's `upstream-vhost` annotation does), and list any other origin whose pages open a socket to the
console.

**`networkPolicy.ingressFrom`.** Empty admits every source, the controller included. Narrowed, it must also
admit the ingress controller's pods, or the Ingress answers with a gateway error where the CNI enforces the policy. The
policy is one rule over every published port, so the controller can then reach the control port on the
network too, though the Ingress routes only to the web console.

```yaml
networkPolicy:
  ingressFrom:
    - namespaceSelector:
        matchLabels:
          kubernetes.io/metadata.name: ingress-nginx
```

## Probe timings

`livenessProbe` and `readinessProbe` take `initialDelaySeconds`, `periodSeconds`, `timeoutSeconds` and
`failureThreshold`, and the readiness probe also `successThreshold`. What they check is fixed: `/healthz` and
`/readyz` on the control port. The defaults are 5 and 15 seconds for liveness, and 5 and 10 for readiness.

## Extra objects

`extraObjects` installs more manifests with the release, as in the gateway chart. Each entry is a map or a
string, rendered through `tpl`, so either form can use `.Release` and `.Values`:

```yaml
extraObjects:
  - apiVersion: v1
    kind: ConfigMap
    metadata:
      name: "{{ .Release.Name }}-extra"
    data:
      namespace: "{{ .Release.Namespace }}"
```

A map entry goes through `tpl` too, so a `{{` meant literally, as in a Prometheus rule, is written
`{{ "{{" }}`. They are installed as written. The checks this chart applies to its own Services and Ingress do not apply to
them, so an extra object can expose what the chart's values would refuse to.

The Ingress, extra objects and probe timings have no Docker Compose counterpart: the Compose stack has no
Ingress, no extra objects and no health checks, so it needs no matching change.

## The SSH host key

The gate needs a key that survives restarts and stays the same for every pod, or clients report a changed host
identity and refuse to connect. Left unset, the chart generates one at install into a Secret that is retained
when the release is deleted. **Back it up**, because losing it changes the identity every client has recorded.
To adopt a key you manage, set `ssh.hostKey.existingSecret`. Reinstalling into a namespace that still holds the
retained Secret reuses it. `--dry-run`, `--dry-run=client` and `helm template` cannot see cluster state, so a
preview always shows a fresh key even when the real install reuses the existing one. `--dry-run=server` can, and
on the one upgrade that copies a key from an earlier name, described below, it prints that live private key in the
hook manifest, so keep its output out of shared or CI logs.

The Secret is named `<fullname>-hostkey`, and the fullname carries the chart's name, which was `sra` for a
standalone release and `modern-pam` inside the `akeyless-gateway` chart before it became `akeyless-modern-pam`.
When no Secret under the current name exists, the chart looks for one the earlier name made for the same release,
labelled with that release and holding the key, and copies it once to the current name instead of generating a
new key. The pod mounts the copy in the same upgrade, and later upgrades read only the current name, so a Secret
that appears under an earlier name afterwards is never read. A plain upgrade or a reinstall under the same release
name therefore keeps the server's identity, and the install notes name the Secret it was copied from. Keep that
Secret while a rollback to the earlier chart is possible, because the earlier chart reads it. Set
`ssh.hostKey.existingSecret` for a Secret under any other name, such as one from a release with a different name.
Tools that render without a cluster, such as `helm template` piped to `kubectl apply` and GitOps controllers that
do the same, cannot look the Secret up and generate a new key, so name the earlier Secret in
`ssh.hostKey.existingSecret` there.

## Session recording

Off by default. What a recording holds, the masking rules, the bucket permissions and the retention rule for
`segments/` are the same however the binary runs, and are in the
[compose README](https://github.com/akeylesslabs/modern-pam/blob/main/deploy/compose/README.md#session-recording).
The writer needs `s3:PutObject`, plus `s3:DeleteObject` on the `segments/` folder alone.

```yaml
recording:
  enabled: true
  s3:
    bucket: my-recordings
    region: eu-west-1
    existingSecret: pam-recording   # keys accessKeyId and secretAccessKey
```

- The schema refuses `enabled` without the bucket, the region and the Secret. A bucket that refuses the write
  stops the pod at start with `AKL-NET-001-08` (`RECORDING-REACH`).
- Each recorded session gets a `session.recording_finished` audit record saying whether its recording reached
  the bucket whole, with what was lost. Alert on a final record whose `verdict` is `incomplete`, or on none an
  hour past `session.ended`, never on an interim one. A final record the audit writer refuses or does not take
  before shutdown is not retried, so that alert is what catches it. The fields and the timing are in the
  [compose README](https://github.com/akeylesslabs/modern-pam/blob/main/deploy/compose/README.md#session-recording).
- The Secret is mounted read-only as files, and the credential variables are refused in `extraEnv`, so a
  credential never sits in a values file or the pod spec. Name its keys in `s3.accessKeyIdKey`,
  `s3.secretAccessKeyKey` and, for a temporary credential set only, `s3.sessionTokenKey`. A key rotated in the
  Secret is used without a restart, because the process rereads the mounted files once what it read is five
  minutes old.
- `captureKeystrokes`, `captureOutput`, `masking`, `maskPatterns` and `hideNotification` can also be set on the gateway, in its
  remote access settings, and sessions launched after a change there follow it with no restart. Left unset (null), and for
  `maskPatterns` empty, a value renders nothing and the setting follows the gateway, or the default when the
  gateway holds none. Set here, an explicit `false` included, it keeps this value whatever the gateway holds, and
  the bastion reports it to the gateway so the console shows it read only. The console does not yet do so for
  `hideNotification`: a change there has no effect and the bastion logs a warning.
- Keystrokes are off by default, and keys include what a terminal hid, so turn them on only under a reviewed
  policy. Output off keeps commands and markers and records no browser desktop. Masking off turns the built-in
  rules off.
- `maskPatterns` adds RE2 patterns, one per entry. A pattern that does not compile stops the pod with
  `AKL-CNFG-004-10`, and so does one that compiles to more than 4096 instructions or a list over 32768 in all. The schema refuses an entry that starts with `#` or has whitespace at either end, because
  the process reads entries as lines and would drop or trim it silently.
- `s3.proxy.url` sends the upload through an outbound proxy, for a network that reaches S3 only through one:
  `http://host:port` or `https://host:port`, refused by the schema with credentials, a path or a query in it.
  For a proxy that asks for credentials, name a Secret in `s3.proxy.existingSecret` with keys `username` and
  `password` (or set `s3.proxy.usernameKey` and `s3.proxy.passwordKey`). It is mounted read-only and read at
  start, so a changed password needs a restart, and the two credential variables are refused in `extraEnv`.
  The upload tunnels through the proxy and verifies the bucket inside, and a proxy that is down, refuses the
  credentials or intercepts TLS fails `RECORDING-REACH` at start. Over an `http://` proxy the credentials cross
  to the proxy in the clear. An `https://` proxy must present a certificate the system roots or the gateway
  certificate store trust, because the upload verifies it as it verifies the destination.
- **Azure Blob Storage** in place of S3: set `destination: azure-blob` and the `azure` block. No Azure
  credential goes in values or a Secret. The bastion writes as the app `azure.clientId` names, and the broker
  has the Akeyless Azure AD dynamic secret `azure.credentialItem` mint it a short-lived client secret. The
  schema refuses the destination without the account, container, client id and item. The app needs a role on
  the container that writes and deletes blobs, and the container must exist: it is never created.
  `azure.proxy` works as `s3.proxy` does and carries the token requests too. The setup, including the
  producer's Graph permission, is in the
  [migration guide](https://github.com/akeylesslabs/modern-pam/blob/main/docs/migration/v1-to-v2.md#recordings-to-azure-blob-storage).

  ```yaml
  recording:
    enabled: true
    destination: azure-blob
    azure:
      account: myrecordings
      container: pam-recordings
      clientId: 00000000-0000-0000-0000-000000000000
      credentialItem: /recordings/azure-writer
  ```
- `consolidationBudgetMiB` (96) and `queuedOutputMiB` (64) bound recording memory. Raise them only with
  `resources.limits.memory`. The render refuses a budget that, with `queuedOutputMiB` and 100 MiB for the rest
  of the process, does not fit under the `GOMEMLIMIT` the chart sets. A `GOMEMLIMIT` in `extraEnv` is yours to
  size.

## Sizing

The default requests fit inside one vCPU at rest across both containers, and a test asserts that at render
time. It proves the authored profile, not measured consumption.

`resources.limits.memory` also sets `GOMEMLIMIT` to nine tenths of it, in bytes, so the Go collector works
harder near the limit instead of the pod being killed with every session on it. The chart reads a limit in
bytes, with a `Ki`, `Mi`, `Gi`, `Ti`, `k`, `M`, `G` or `T` suffix, or with an exponent such as `5e8`. Any other
form Kubernetes accepts, such as millibytes, and a limit too small to leave one byte, such as `0Mi`, render with
no `GOMEMLIMIT`, and the install notes name the limit and say so. That is a warning rather than a refusal so it
cannot stop an upgrade. To choose another value, set `GOMEMLIMIT` in `extraEnv`, which replaces the chart's.
Without any `GOMEMLIMIT`, a pod recording sessions needs a limit of at least 2.2 times
`recording.consolidationBudgetMiB` and `recording.queuedOutputMiB` together plus 100 MiB, which the notes work
out for your values.

## Upgrading

- **Settings are named `MODERN_PAM_*`.** Every setting the bastion reads was named `SRA_*` before, with the
  rest of the name unchanged. The chart emits the new names itself, so a values file without `extraEnv` needs
  no change. An `extraEnv` entry with an `SRA_` name is refused at render, before any pod changes, naming the
  new name, and the chart value to use when the chart sets that setting itself. An old name of a protection
  the values cannot switch off is refused as that protection, under either name. Rename the rest
  (`extraEnv: SRA_RD_GATEWAY_ALLOWED_HOSTS is under the old SRA_ prefix, which this chart refuses. If it names a
  setting, that setting is now MODERN_PAM_RD_GATEWAY_ALLOWED_HOSTS.`).
  The image still reads the old names, with one warning per name at start, until the release declared
  generally available. A pod given an old and a new name for one setting refuses to start and names both.
- **Going back to an earlier chart with a values file.** `helm rollback` re-applies the stored revision and
  needs nothing. A downgrade with `helm upgrade --version <earlier> -f values.yaml` renders the earlier
  chart against your current values, and that chart and its image ignore `MODERN_PAM_*` names silently. Rename
  every `extraEnv` name back to `SRA_` first. `MODERN_PAM_RD_GATEWAY_ALLOWED_HOSTS` is the one that matters
  most: dropped, the RD Gateway allow-list is gone and an administrator login may be sent to any gateway an
  item names.
- **Recording settings.** The chart sets the `MODERN_PAM_RECORDING_*` variables itself, so `extraEnv` cannot name them.
  A duplicate would win rather than merge, so the render refuses it by name (`extraEnv: MODERN_PAM_RECORDING_ENABLED
  is already set by this chart.`, first entry only). Move every one to the `recording` block: `enabled`,
  `captureKeystrokes`, `s3.bucket`, `s3.region`, `s3.keyPrefix`. Credentials move too, as a Secret named in
  `recording.s3.existingSecret` and never as values. The three credential variables are refused in `extraEnv`
  inline or through `valueFrom`.
- **Wildcard allowed origins.** An entry in `web.allowedOrigins` holding `*` or `?`, whether `"*"` or a glob such
  as `https://*.example.com`, is refused at render, naming `/web/allowedOrigins`, so `helm upgrade` with a values
  file holding one fails before any pod changes. Earlier charts rendered it, and the bastion honoured it for the
  console WebSockets. List the gateway's public origin instead, for example `https://gateway.example.com:8000`, or each
  Portal origin when the Portal reaches the console directly through the Ingress.
- **`GOMEMLIMIT`.** See Sizing. One already set in `extraEnv` still applies.
- **Use your values file, not `--reuse-values`.** Pass the file, or use `--reset-then-reuse-values`.
  `--reuse-values` renders new templates against the previous chart's defaults, so a block added since is
  missing and the schema refuses the upgrade, naming it: `missing property 'recording'`, or from a release made
  before the Ingress and the probe timings, `missing properties 'ingress', 'livenessProbe', 'readinessProbe'`.

## Security posture

Both containers run non-root with all capabilities dropped, no privilege escalation and the default seccomp
profile. The bastion container also runs on a read-only root filesystem. The guacd image declares a named user,
which Kubernetes cannot verify against a non-root requirement, so `guacd.runAsUser` pins the numeric id. Change
it only if that image changes its user. guacd keeps a writable root filesystem and its image's user, uid 1000, because a remote-desktop
session has not been proven under a read-only root or another uid. The render suite asserts which ports each Service carries under every
combination of exposure the values allow, and guacd is on no Service in any of them.

Two things are not tested here. Admission under a restricted pod-security policy was proven once by hand, and no
test repeats it. No test runs a real client session against a chart-installed deployment, so exposure is proven
at render time, not by an `akeyless connect` that completed.

## Outbound proxies

The proxy values are `recording.s3.proxy` for an S3 recording upload and `recording.azure.proxy` for an Azure Blob
upload and its token requests. A proxy variable set through `extraEnv` does not act as it does on the gateway. Modern PAM decides per destination:

| Traffic | An ambient `HTTPS_PROXY` |
|---|---|
| Calls to the gateway, which carry the broker credential | Ignored, and boot says so |
| Session recording uploads to S3 or Azure Blob | Ignored, and boot says so. `recording.s3.proxy` or `recording.azure.proxy` is used instead |
| The Kubernetes engine's API server hop | Ignored |
| The AWS console engine | Followed |

So the gateway has to be reachable without a proxy, and the recording destination directly or through
`recording.s3.proxy` or `recording.azure.proxy`. The reasoning is in ADR-0010 and ADR-0017. How this differs from the current bastion is in
[the migration guide](https://github.com/akeylesslabs/modern-pam/blob/main/docs/migration/v1-to-v2.md#outbound-http-proxy).

## Verifying the image

Every published image is signed with cosign keyless, and the signature is bound to the digest, which cannot
move the way a tag can. Verify before you install. For every release after 0.9.1:

```bash
cosign verify \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github\.com/akeylesslabs/modern-pam/\.github/workflows/release\.yml@refs/tags/modern-pam/v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$' \
  docker.io/akeyless/modern-pam@sha256:<digest>
```

For release 0.9.1 and earlier, which were tagged `sra/v` and a version:

```bash
cosign verify \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github\.com/akeylesslabs/modern-pam/\.github/workflows/release\.yml@refs/tags/sra/v0\.(1\.[012]|[234678]\.0|5\.[01]|9\.[01])$' \
  docker.io/akeyless/modern-pam@sha256:<digest>
```

Customers pull `docker.io/akeyless/modern-pam`. The release builds the image first at
`ghcr.io/akeylesslabs/modern-pam/sra`, an internal path only the team can pull, which carries the same digest and
signature.
Both flags matter, and so does the narrow identity: it says the signature came from this repository's release
workflow on one of this chart's release tags, `modern-pam/v` and a version for every release after 0.9.1, `sra/v` and one of
the versions 0.1.0 to 0.9.1 before it. Each identity accepts only its own range, so pick the command by the version you install. A ruleset
reserves such tags for the release path and repository admins. The release run verifies its own signature with
the first command before it reports success. Install pinned to the verified digest:

```bash
helm upgrade --install pam ./deploy/helm/akeyless-modern-pam \
  --set image.digest=sha256:<digest> \
  --set gateway.url=... --set broker.accessId=... --set broker.existingSecret=... \
  --set broker.allowInProcessNonProduction=true
```

The last flag makes this example an evaluation install only. It runs the broker in the bastion process, which a
production install does not do.

`image.digest` takes precedence over `image.tag`, and the deployment then references `repository@digest`.
A released chart already carries the digest its release signed, so it installs that image even if the tag is
moved later, and `image.tag` is ignored while the digest is set: the install notes say so. To run another
version from a released chart, set `image.tag` and empty `image.digest` together. A registry mirror must copy the
image index unchanged, because a mirror that pushes the image again gets a new digest and the pinned reference no
longer resolves. The software bill of materials is attached to the same digest on the internal path, for the
team:

```bash
oras discover ghcr.io/akeylesslabs/modern-pam/sra@sha256:<digest>
```

## Installing a released chart

Each release publishes the chart next to its image, at the release version, signed the same way. The package
is private, so a customer does not pull it. Customers get this chart through the `akeyless-gateway` chart in
the public chart repository, which bundles it at an exact version under `modernPam.enabled`. Someone with
read access to the package installs it as described in [Install a release](#install-a-release), or pulls it
to verify it first:

```bash
helm pull oci://ghcr.io/akeylesslabs/modern-pam/charts/akeyless-modern-pam --version <release version>
```

`helm pull` prints the chart's digest. Verify it with the same identity as the image of that version, naming
the chart reference. For every release after 0.9.1:

```bash
cosign verify \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github\.com/akeylesslabs/modern-pam/\.github/workflows/release\.yml@refs/tags/modern-pam/v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$' \
  ghcr.io/akeylesslabs/modern-pam/charts/akeyless-modern-pam@sha256:<chart digest>
```

For release 0.9.1 and earlier, published under the chart's former name `sra`:

```bash
cosign verify \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github\.com/akeylesslabs/modern-pam/\.github/workflows/release\.yml@refs/tags/sra/v0\.(1\.[012]|[234678]\.0|5\.[01]|9\.[01])$' \
  ghcr.io/akeylesslabs/modern-pam/charts/sra@sha256:<chart digest>
```

The chart version is the release version and its `appVersion` is the same, so the chart installs the image
that release published. Install it with the required values above.

## A pod that will not stay up

Do not look for a 503 on `/readyz`. The readiness probe covers only the startup window before the first
preflight run. A failing gateway, a wrong gateway URL or a bad broker credential fail preflight, and a failed
preflight is **fatal**, so the process exits and the pod crash-loops rather than sitting unready. Read the
container's last log lines: the boot failure names the reason and preflight prints a coded result per check.
`modern-pam preflight` reruns the V2 checks with remediation, but a crash-looping pod cannot be exec'd into, so the
logs are usually the only route. `modern-pam doctor` is a different tool: it checks a V1 bastion deployment before a move to V2.

A pod that stays up can still have stopped following the gateway certificate store. `GET /healthz` on the control
port, the liveness probe, answers 200 in every state, so a gateway outage never restarts the pod. Its body gives `gateway_trust.state` beside `"status": "ok"`: `current` when the store's change counter or a read confirmed the
trust within the last 2 minutes, `stale` when reads now fail or nothing confirmed it for longer, as when reads keep
answering a different set so a removal never gets its confirming read, `held` when a removal from the store is held
because it would cut a gateway origin off, `never_read` when the store is followed but no read has succeeded since
start, and `off` when the store is not followed. A held removal reads `stale` instead while reads fail or nothing
confirms the trust for over 2 minutes, so alert on `stale` as well as `held`. A `stale` or `held` bastion keeps
serving on the last trust it applied, and the body gives `confirmed_at`, `age_seconds`, `failing_since` and `last_error` as a code and a
kind (`forbidden`, `timeout`, `unreadable` or `refused`), never the error text. A failing read logs the coded
Error `AKL-CNFG-004-20` about every 30 minutes while it lasts, including while the gateway's change counters
cannot be read. A refused grant is probed every 10 minutes, so the gap can reach 40 minutes then.
Alert on `gateway_trust.state` from `/healthz` rather than on log level alone: the state turns `stale` within
2 minutes, while the logs give one uncoded warning when reads start failing and the first coded Error only
about 30 minutes later. Those log lines carry the gateway's own error text, which can name the deployment's
account and access ids, the same text the bastion already logs when the change counters cannot be read.

The pod names the bastion container `akeyless-modern-pam` as its default, so `kubectl logs` and `kubectl exec`
reach it without `-c`. guacd's logs need `-c guacd`.

## Upgrading a standalone release from the chart's previous name

Do not `helm upgrade` a standalone release installed under the chart's previous name. Every resource name carries
the chart name, so an upgrade creates new objects beside the old ones: two bastion pods run for a moment, a fixed
NodePort is still held by the old Service and the upgrade fails on it (a rollback fails the same way), a
LoadBalancer Service gets a new external address, and the PodDisruptionBudget, the Ingress and the host key move
to new names. Replace the release instead. The server's SSH identity is kept, because uninstall leaves the host
key Secret in place and the new chart copies it (see The SSH host key above). SSH is down from the uninstall
until the new pod is ready, so schedule it as a short outage:

1. Check the host key Secret, which uninstall keeps: `kubectl get secret -n <namespace> -l app.kubernetes.io/instance=<release>`.
   A release installed as the earlier README showed it is named `sra-hostkey`.
2. `helm uninstall <release> -n <namespace>`.
3. Install this chart under the same release name and in the same namespace. Its notes name the Secret it copied.
   Under a different release name, add `--set ssh.hostKey.existingSecret=<the Secret from step 1>`. A release that
   already set `ssh.hostKey.existingSecret` keeps that value as it is.
4. Point the gateway's two internal URLs, and any DNS or firewall entry for a LoadBalancer, at the new Services.

A release installed through the `akeyless-gateway` chart follows the names that chart sets, and a plain upgrade
of it keeps the host key the same way.

## Tests

```bash
make helm-lint        # chart lint and a minimal render
make helm-test        # schema refusals and the rendered pod's posture
make helm-boot-test   # runs the binary against the environment this chart renders
```

The first two describe the manifest and cannot tell a working deployment from one that crash-loops. The install
notes render only through `helm install --dry-run=client`, which needs a reachable cluster, so without one
`make helm-test` prints SKIP for the notes checks and passes. Point `KUBECONFIG` at a throwaway cluster to run them. The boot
test runs the process, and it requires the chart's default values to be refused, so a passing case means the
settings it adds are what made it boot.
