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

  roles.gateway-online.addr = "192.168.1.1";

  roles.dns.bind = {
    enable = true;
    serveLocalZones = true;
  };

  roles.consul.enableServer = true;
  roles.nomad.enableServer = true;

  services.nginx = {
    enable = true;

    # Foward NUT (UPS) traffic to NAS.
    streamConfig = ''
      server {
        listen *:3493;
        proxy_pass mininas.home.arpa:3493;
      }
    '';
  };

  networking.firewall.enable = false;

  roles.upsmon = {
    enable = true;
    wave = 3;
  };
}
