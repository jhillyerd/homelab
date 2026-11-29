{
  self,
  util,
  ...
}:
{
  imports = [
    ../common
    ../common/onprem.nix
  ];

  # Static addressing from the catalog, on the network defined by
  # hw/minis-um350.nix (same pattern as the other cluster hosts).
  systemd.network.networks = util.mkClusterNetworks self;

  roles.dns.bind.enable = true;
  roles.dns.bind.serveLocalZones = false;

  services.chrony = {
    enable = true;
    servers = [
      "0.nixos.pool.ntp.org"
      "1.nixos.pool.ntp.org"
      "2.nixos.pool.ntp.org"
      "3.nixos.pool.ntp.org"
    ];
    extraConfig = ''
      allow
    '';
  };

  roles.consul = {
    enableServer = true;

    client = {
      enable = true;
      connect = true;
    };
  };

  roles.nomad = {
    enableClient = true;
    enableServer = true;
    client.allocDir = "/data/nomad-alloc";
  };

  # Host metrics for NFS path monitoring (see nfs-path-monitoring-plan):
  # the mountstats collector exposes per-mount NFS RPC stats, and being a
  # host service it keeps reporting during a nomad outage. Prometheus
  # scrapes 9100 over the mesh (wg0 is trusted), so no LAN rule.
  services.prometheus.exporters.node = {
    enable = true;
    enabledCollectors = [ "mountstats" ];
    openFirewall = false;
  };

  roles.telegraf.nomad = true;

  roles.gateway-online.addr = "192.168.1.1";

  virtualisation.docker.daemon.settings = {
    data-root = "/data/docker";
  };

  networking.firewall.enable = false;

  roles.upsmon = {
    enable = true;
    wave = 1;
  };
}
