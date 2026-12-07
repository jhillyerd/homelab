{
  self,
  util,
  ...
}:
{
  imports = [
    ../common
    ../common/onprem.nix
    # Static cluster addressing from the catalog (see nixos/lib/util.nix).
    (util.mkClusterNetwork self "enp0s18")
  ];

  virtualisation.oci-containers = {
    containers = {
      agent0 = {
        image = "agent0ai/agent-zero:v2.15";
        hostname = "agent0";
        ports = [
          "80:80/tcp"
        ];
        volumes = [ "/data/agent0:/a0/usr" ];
      };
    };
  };

  systemd.tmpfiles.rules = [
    "d /data/agent0 0750 root root - -"
  ];

  roles.gateway-online.addr = "192.168.1.1";
  networking.firewall.enable = true;

  roles.upsmon = {
    enable = true;
    wave = 1;
  };
}
