# NixOS Configuration Guidelines

## Commands
- Test that a host builds: `nixos-rebuild --flake .#<host> build`

## Constraints
- Do not run nixos-rebuild with the `switch` or `boot` options, we are not
  always logged into the host we are configuring.
- Do not rebuild multiple hosts just to check the config, this can take a
  long time.

## Hermes host (`nixos/hosts/hermes.nix`)
The `hermes-agent` flake input is pinned to a release tag. When bumping it,
update **both** places or the agent reports a bogus version:
1. `flake.nix`: the pinned `url = "github:NousResearch/hermes-agent/<tag>"`.
2. `nixos/hosts/hermes.nix`: the `services.hermes-agent.package ... override {` version string.

Upstream's nix packaging never passes `version` (flake tag refs are not
exposed to builds), so without the override the install stamp defaults to
`0.0.0`, which the banner and plugin `requires_hermes` checks read.

The `hermes-webui` input is pinned to an **experimental-channel** tag
(`exp-*`). The stable line stopped in July 2026 and imports agent names that
v0.21.6 removed in its Sep 2026 decomposition (silently degraded: MCP tools,
approval session keys). When bumping `hermes-agent`, pick a webui `exp-*` tag
from on/after the agent tag's release date — the webui is only tested against
the agent release current at its own release time.

The agent's Docker sandbox image is pinned in `nixos/hosts/hermes.nix` as
`terminal.docker_image = "nousresearch/hermes-sandbox:v<version>-desktop"` —
keep it version-matched to the hermes-agent pin (a third sync item).

# Service Catalog, DNS & Dashboard

Web-facing services (DNS names, reverse proxy, dashboard entries) are driven
by a central catalog rather than per-host config. A typical new service touches
three places: `nixos/catalog/services.nix` (definition), `nixos/catalog/layout.nix`
(dashboard placement), and DNS generation via `nix build .#confgen`.

## `nixos/catalog/services.nix`
The key of each block is the DNS hostname: `<key>.bytemonkey.org`, plus
`<key>.x.bytemonkey.org` when exposed externally.
```nix
bifrost = {
  title = "Bifrost";           # friendly name for the dashboard

  dns.intCname = true;         # internal CNAME <key>.bytemonkey.org -> web proxy
  # dns.extCname = true;       # external <key>.x.bytemonkey.org (Authelia-gated)

  # Icon path in https://github.com/homarr-labs/dashboard-icons
  # (formerly walkxcode/dashboard-icons — same repo, moved owner),
  # e.g. "svg/forgejo.svg" or "png/unifi.png".
  # Required if the service appears in the layout.
  dash.icon = "svg/openai.svg";

  # Traefik file-provider backend; omit when routing is handled by
  # traefik tags in a Nomad job (the usual case).
  # lb.backendUrls = [ "http://some-host:8000" ];
};
```
- Omit `lb` for Nomad services: routing is assumed to come from Traefik tags
  on the Nomad service registration (see Nomad guidelines below).
- `lb` is used for non-Nomad backends (e.g. proxmox, consul) and supports
  `backendUrls`, `checkHost`, `sticky`, and `auth` (Authelia) options.
- Other `dash` overrides: `host`, `port`, `path`, `proto` for the dashboard link.
- `external = true` exposes a service through the external Traefik entrypoint;
  Authelia denies by default, so it must also be configured there.

## DNS generation (`nixos/confgen/octodns/`)
- `bytemonkey-{int,ext}.nix` derive zone records from the catalog:
  `dns.intCname` services get `<key>` CNAMEs (internal zone -> `web.home.arpa.`,
  external zone -> `web.bytemonkey.org.`); `dns.extCname` adds `<key>.x` records.
- Validate and generate zone YAML: `nix build .#confgen` (output in `result/octodns/`)
- Apply with octodns from the devshell: internal zones push via RFC2136 to BIND
  on the `witness` host, external zones push to Cloudflare.

## Dashboard layout (`nixos/catalog/layout.nix`)
- Defines homesite dashboard sections and which service keys appear in each.
- Every name in the layout must exist in `nixos/catalog/services.nix` (the web
  host build aborts otherwise) and must set `dash.icon`.
- Icons are **not** fetched from GitHub at runtime: homesite serves a vendored
  copy of dashboard-icons from the `homesite/icons` flake input, locked in
  `flake.lock`. A missing icon usually means the pinned snapshot predates it,
  not that upstream lacks it — check
  `https://raw.githubusercontent.com/homarr-labs/dashboard-icons/<rev>/{svg,png}/<name>.{svg,png}`.
  Bump with `nix flake lock --override-input homesite/icons
  'github:homarr-labs/dashboard-icons/main'` (data-only, no code changes).
  Some icons are PNG/WebP only, so prefer `png/...` when no SVG exists.

## homesite (`nixos/roles/homesite.nix`)
- Static dashboard served by nginx on port 12701 on the `web` host.
- `roles/websvc.nix` glues everything together: it feeds Traefik from `lb`
  stanzas and serializes catalog + layout into homesite's `data.json`.

## Checklist: adding a new web-facing service
1. Nomad job with Traefik tags (usual), or `lb.backendUrls` for non-Nomad backends.
2. Add an entry to `nixos/catalog/services.nix` with `dns.intCname = true`.
3. Optionally add the key to `nixos/catalog/layout.nix` (requires `dash.icon`).
4. Validate: `nix build .#confgen` and `cd nixos; nixos-rebuild --flake .#web build`.
5. Apply: push DNS from the devshell (octodns), deploy the `web` host, then run
   the Nomad job.


# Nomad Job Authoring Guidelines

## Basic Job Structure
- Use `job "job-name" { }` with descriptive names
- Specify datacenters (e.g., `datacenters = ["skynet"]`)
- Define job type (`service` or `system`)

## Constraints
- Always include kernel name constraint: `attribute = "${attr.kernel.name}", value = "linux"`
- Include architecture constraint for x86_64 systems: `attribute = "${attr.kernel.arch}", value = "x86_64"`

## Group Configuration
- Use descriptive group names (e.g., `group "grafana" { }`)
- For single instance services, set `count = 1`
- Define network configuration:
  - `mode = "host"` for services that need direct network access
  - `mode = "bridge"` for containerized applications with isolated networking
  - Define port mappings with `port "name" { to = port }`

## Service Definitions
- Include service blocks with appropriate names and ports
- Add `provider = "nomad"` to every service block: the default provider is
  Consul, which is being removed (consul-removal plan) — Traefik routing comes
  from the Nomad-native service registration
- For services that must be reachable on the mesh, add `host_network = "mesh"`
  to the port block: host-mode ports otherwise publish on the node's default
  host network (the LAN IP), so mesh-addressed clients (Prometheus scrapes,
  Traefik backends) are refused
- Add service tags for integration with Traefik or other reverse proxies
- Implement health checks for services:
  - HTTP checks with appropriate paths, intervals, and timeouts
  - Specify check types (`http`, `tcp`, etc.)

## Task Configuration
- Use Docker driver for containerized applications
- Configure container images and ports
- Set appropriate resource limits (CPU and memory)
- Use environment variables for configuration:
  - Use `${NOMAD_PORT_*}` for dynamic port binding
  - Include secrets through templates using Nomad Variables

## Resource Management
- Specify CPU in MHz (e.g., `cpu = 1000 # MHz`)
- Specify memory in MB (e.g., `memory = 512 # MB`)
- Set reasonable limits based on application requirements

## Volume Management

### Persistent data: Docker bind mounts (preferred)
Use `mount` blocks inside `task -> config` to bind-mount host paths into containers:
```hcl
# Inside task -> config block
mount {
  type     = "bind"
  source   = "/mnt/nomad-volumes/<service>/<subpath>"
  target   = "/container/path"
  readonly = false
}
```
- All persistent data lives under `/mnt/nomad-volumes/<service>/`, which is an NFS mount
  (see `nixos/roles/nomad.nix`), not host-local storage
- Single-volume services mount from `/mnt/nomad-volumes/<service>` directly
- Multi-volume services use subdirectories (e.g., `homeassistant/data`, `homeassistant/piper`)

### Config injection via bind mounts
For containers that expect config at a specific path managed by their entrypoint,
template into `secrets/` then bind-mount over the expected path:
```hcl
# Template into Nomad's secrets directory
# Inside template block
destination = "secrets/settings.yml"

# Mount it where the container expects it
mount {
  type     = "bind"
  source   = "secrets/settings.yml"
  target   = "/etc/someapp/config.yml"
  readonly = false
}
```
This avoids needing persistent storage just for config files.

### Nomad native volumes (for special cases)
Use group-level `volume` blocks with task-level `volume_mount` for host volumes registered
in the Nomad client config (e.g., Docker socket access):
```hcl
# At group level
volume "docker-sock" {
  type      = "host"
  source    = "docker-sock-ro"  # references a host_volume in Nomad client config
  read_only = true
}

# Inside task block
volume_mount {
  volume      = "docker-sock"
  destination = "/var/run/docker.sock"
  read_only   = true
}
```

### Ephemeral disk
Use `ephemeral_disk` for data that should survive task restarts but doesn't need a
persistent bind mount:
```hcl
ephemeral_disk {
  sticky  = true
  migrate = true   # optional, set to false if not needed
  size    = 150    # MB
}
```
- **Note**: Canary updates (`canary = 1`) are incompatible with `sticky = true`; set
  `canary = 0` when using sticky ephemeral disk

## Security and Templates
- Use templates for configuration files:
  - Use `template { data = <<EOT> ... EOT }` blocks
  - Include proper template destinations
- **Template destinations**:
  - Use `secrets/` for templates containing secrets (restricted permissions, not exposed via API)
  - Use `local/` for non-sensitive config
- **Secrets management** — two options:
  - **Nomad Variables** (preferred for new jobs): `{{ with nomadVar "nomad/jobs/<job>" }}{{ .key }}{{ end }}`
    - Store via: `nomad var put nomad/jobs/<job> key=value`
    - Job-scoped, supports ACL restrictions per path
  - **Consul KV**: `{{key "secrets/path"}}` (legacy, still used in existing jobs;
    Consul is slated for removal — prefer Nomad Variables for new jobs)

### Nomad Variables: Job-scoped secrets
By default, each job can only read variables at its own path (`nomad/jobs/<job-name>`).
No additional ACL configuration is needed for this case.
```hcl
# In the template block:
{{ with nomadVar "nomad/jobs/myjob" }}{{ .api_key }}{{ end }}
```
```bash
# Store the secret:
nomad var put nomad/jobs/myjob api_key=xxx
```

### Nomad Variables: Shared secrets across jobs
When multiple jobs need access to the same secret, use a shared variable path
(e.g., `influxdb/telegraf`) and create an ACL policy to grant read access.

**1. Define the ACL policy** (`nomad/acl/<name>-policy.hcl`):
```hcl
namespace "default" {
  variables {
    path "influxdb/*" {
      capabilities = ["read"]
    }
  }
}
```
Note: variable paths never start with a leading `/`.

**2. Apply the policy, scoped to the job(s) that need access:**
```bash
# Scope to a specific job (uses Nomad workload identities — no manual tokens needed)
nomad acl policy apply \
  -namespace default -job speedflux \
  shared-influxdb-read nomad/acl/shared-variables-policy.hcl

# Scope to all tasks in a group:
nomad acl policy apply -namespace default -job <job> -group <group> <name> <file>

# Scope to a specific task:
nomad acl policy apply -namespace default -job <job> -group <group> -task <task> <name> <file>
```

**3. Store the shared variable:**
```bash
nomad var put influxdb/telegraf password=xxx
```

**4. Reference in templates:**
```hcl
{{ with nomadVar "influxdb/telegraf" }}{{ .password }}{{ end }}
```

**Backup:** ACL policy source files live in `nomad/acl/` (in git). Nomad Variables
are only in Nomad's Raft store — use `nomad operator snapshot save` for disaster recovery.

## Logging
- Add log configuration for long-running services:
  - `logs { max_files = 10, max_file_size = 15 }`

## Advanced Features
- Use multi-group deployments for complex applications
- Implement update strategies for critical services

## Key Patterns from Your Setup
1. **Service Discovery**: Nomad-native service discovery (`provider = "nomad"`);
   Consul is being removed, do not add new Consul dependencies
2. **Reverse Proxy Integration**: Traefik tags for routing
3. **Persistent Data**: Docker bind mounts from NFS-backed `/mnt/nomad-volumes/<service>/`
4. **Security**: Secrets via Nomad Variables
5. **Health Monitoring**: Comprehensive health checks for services
