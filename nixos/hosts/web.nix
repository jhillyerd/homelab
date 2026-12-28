{
  config,
  pkgs,
  catalog,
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

  # Web services accessed via tailnet.
  roles.tailscale = {
    enable = true;
    exitNode = true;
  };

  roles.nfs-bind = {
    nfsPath = "mininas.home.arpa:/mnt/red-ssd/cluster/binds";

    binds = {
      "authelia" = {
        user = "0";
        group = "0";
        mode = "0770";
      };
    };

    before = [ "podman-authelia.service" ];
  };

  # Configures traefik and homesite roles from service catalog.
  roles.websvc = {
    enable = true;

    internalDomain = "bytemonkey.org";
    externalDomain = "x.bytemonkey.org";

    cloudflareDnsApiTokenFile = config.age.secrets.cloudflare-dns-api.path;

    services = catalog.services;
    layout = catalog.layout;
  };

  virtualisation.oci-containers.containers = {
    authelia = {
      image = "authelia/authelia:4.37.5";
      ports = [ "${toString catalog.authelia.port}:9091" ];
      volumes = [ "/data/authelia:/config" ];
    };
  };

  services.cloudflare-ddns = {
    enable = true;
    domains = [ "home.bytemonkey.org" ];
    provider.ipv6 = "none"; # IPv4 only, matching the previous cfdyndns setup.

    # The agenix secret is a raw token (shared with Traefik), while this
    # option wants an env file. Point the tool at a systemd credential instead,
    # so the unprivileged service user never needs to read the root-owned secret.
    credentialsFile = pkgs.writeText "cloudflare-ddns.env" ''
      CLOUDFLARE_API_TOKEN_FILE=/run/credentials/cloudflare-ddns.service/token
    '';
  };

  systemd.services.cloudflare-ddns.serviceConfig.LoadCredential = [
    "token:${config.age.secrets.cloudflare-dns-api.path}"
  ];

  age.secrets = {
    cloudflare-dns-api.file = ../secrets/cloudflare-dns-api.age;
  };

  roles.upsmon = {
    enable = true;
    wave = 1;
  };
}
