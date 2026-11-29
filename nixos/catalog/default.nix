# Catalog defines the systems & services on my network.
{ system }:
let
  # Nodes running both control planes (consul + nomad).
  serverNodes = [
    "nc-um350-1"
    "nc-um350-2"
    "witness"
  ];
in
rec {
  layout = import ./layout.nix { };
  monitors = import ./monitors.nix { inherit consul nomad; };
  nodes = import ./nodes.nix { inherit system; };
  services = import ./services.nix { inherit consul nomad; };

  # Common config across most machines.
  cf-api.user = "james@hillyerd.com";
  smtp.host = "mail.home.arpa";
  syslog.host = nodes.metrics.ip.priv;
  syslog.port = 1514;
  tailscale.interface = "tailscale0";

  # Kernel WireGuard mesh between infrastructure hosts (see
  # homelab/plans/wireguard-mesh-plan.md). Members: nodes with ip.wg.
  mesh = {
    interface = "wg0";
    port = 51820;
    mtu = 1420;
  };

  # Role/service specifc configuration.
  authelia = {
    host = nodes.web.ip.priv;
    port = 9091;
  };

  consul = {
    # Serf/RPC bind the LAN address, so agents join over the LAN.
    servers = map (name: nodes.${name}.ip.priv) serverNodes;

    # The HTTP API binds client_addr (0.0.0.0) and so answers on wg0 too;
    # Prometheus scrapes it here so the bearer token never crosses the LAN
    # in the clear (wireguard-mesh-plan phase 5).
    serversMesh = map (name: nodes.${name}.ip.wg) serverNodes;
  };

  dns = with nodes; {
    ns1 = witness.ip.priv;
    ns2 = nc-um350-1.ip.priv;
    ns3 = nc-um350-2.ip.priv;
  };

  influxdb = rec {
    host = nodes.metrics.ip.priv;
    port = 8086;
    telegraf.user = "telegraf";
    telegraf.database = "telegraf-hosts";
    urls = [ "http://${host}:${toString port}" ];
  };

  nomad = {
    # The control plane rides wg0 (wireguard-mesh-plan phase 2/5): agents
    # advertise mesh addresses, so joins, Traefik's backends and Prometheus
    # all dial them there. LAN 4646 on the servers stays open as the
    # break-glass path (roles/nomad.nix).
    servers = map (name: nodes.${name}.ip.wg) serverNodes;
  };

  ntp = with nodes; {
    servers = [
      nc-um350-1.ip.priv
      nc-um350-2.ip.priv
    ];
  };

  # Named TCP/UDP load balancer entry points.
  traefik.entrypoints = {
    factorygame = ":7777/udp";
    factorybeacon = ":15000/udp";
    factoryquery = ":15777/udp";

    smtp = ":25/tcp";
    ssh = ":222/tcp";
    websecure = ":443/tcp";
    extweb = ":8443/tcp";
  };
}
