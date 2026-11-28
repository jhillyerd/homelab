{ }:
[
  # Layout of services on the dashboard.
  {
    section = "Services";
    services = [
      "agent-zero"
      "fluidd"
      "forgejo"
      "hermes"
      "homeassistant"
      "inbucket"
      "jellyfin"
      "kandev"
      "nexus"
      "nodered"
      "radarr"
      "search"
      "sonarr"
    ];
  }
  {
    section = "Cluster";
    services = [
      "consul"
      "grafana"
      "nomad"
      "proxmox"
      "traefik"
    ];
  }
  {
    section = "Infrastructure";
    services = [
      "bifrost"
      "hindsight"
      "llm"
      "mininas"
      "syncthing"
      "unifi"
      "zwavejs"
    ];
  }
]
