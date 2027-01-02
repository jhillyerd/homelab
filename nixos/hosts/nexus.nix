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

    # https://github.com/jhillyerd/nexus; the flake input tracks its
    # default branch.
    nexus.nixosModules.default
  ];

  roles.gateway-online.addr = "192.168.1.1";

  # sshd opens itself; the nexus port is opened by
  # services.nexus-agent.openFirewall below.
  networking.firewall.enable = true;

  # Gleam/BEAM agent harness. With defaults the module provisions a local
  # PostgreSQL role + database, runs nexus-migrate in ExecStartPre, and
  # sandboxes workspace `bash` with bwrap + an immutable toolchain.
  services.nexus-agent = {
    enable = true;

    # Skips checks for faster iteration.
    package = nexus.packages.${pkgs.system}.nexus.overrideAttrs { doCheck = false; };

    # Reachable from the LAN; NEXUS_UI_TOKEN (nexus-env) gates the UI/API.
    bind = "0.0.0.0";
    openFirewall = true;
    publicUrl = "https://nexus.bytemonkey.org/";

    # NEXUS_ENCRYPTION_KEY (required) + NEXUS_UI_TOKEN. Both are read by
    # systemd as root, so agenix's 0400 root-owned files need no overrides.
    environmentFile = config.age.secrets."nexus-env".path;
    # Synced onto the local role by a root ExecStartPre, then handed to the
    # unit via LoadCredential.
    database.passwordFile = config.age.secrets."nexus-pg-password".path;

    # Prepended to the service PATH so stdio MCP servers can be launched by
    # bare name (e.g. `npx`).
    mcpPackages = [ pkgs.nodejs ];

    workspace = {
      toolchains = [ "rust" "go" "python" ];
    };
  };

  age.secrets = {
    "nexus-env".file = ../secrets/nexus-env.age;
    "nexus-pg-password".file = ../secrets/nexus-pg-password.age;
  };

  roles.upsmon = {
    enable = true;
    wave = 1;
  };
}
