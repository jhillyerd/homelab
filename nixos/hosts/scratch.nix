# A scratch host for building up new service configurations.
{
  config,
  nexus,
  pkgs,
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

    # Test deployment of https://github.com/jhillyerd/nexus; the flake input
    # tracks its default branch.
    nexus.nixosModules.default
  ];

  roles.gateway-online.addr = "192.168.1.1";
  networking.firewall.enable = false;

  ### Temporary configuration below.

  # Gleam/BEAM agent harness. With defaults the module provisions a local
  # PostgreSQL role + database, runs nexus-migrate in ExecStartPre, and
  # sandboxes workspace `bash` with bwrap + an immutable toolchain.
  services.nexus-agent = {
    enable = true;

    # Reachable from the LAN; NEXUS_UI_TOKEN (nexus-env) gates the UI/API.
    bind = "0.0.0.0";
    openFirewall = true;

    # NEXUS_ENCRYPTION_KEY (required) + NEXUS_UI_TOKEN. Both are read by
    # systemd as root, so agenix's 0400 root-owned files need no overrides.
    environmentFile = config.age.secrets."nexus-env".path;
    # Synced onto the local role by a root ExecStartPre, then handed to the
    # unit via LoadCredential.
    database.passwordFile = config.age.secrets."nexus-pg-password".path;
  };

  # Stdio MCP servers are spawned straight from the BEAM, bypassing the
  # bwrap workspace sandbox, and a bare `npx` is resolved against the unit's
  # PATH. Prepend nodejs (npx has an absolute node shebang; npm's script
  # shell is /bin/sh) ahead of the NixOS default service toolchain. npm
  # caches downloads under the service user's HOME (/var/lib/nexus/.npm).
  systemd.services.nexus-agent.path = [ pkgs.nodejs ];

  age.secrets = {
    "nexus-env".file = ../secrets/nexus-env.age;
    "nexus-pg-password".file = ../secrets/nexus-pg-password.age;
  };
}
