{
  config,
  pkgs,
  lib,
  ...
}:
with lib;
let
  cfg = config.roles.gateway-online;
in
{
  options.roles.gateway-online = {
    addr = mkOption {
      type = types.nullOr types.str;
      description = "Name or address of gateway to ping";
      default = null;
    };
  };

  config = mkIf (cfg.addr != null) {
    # Delay network-online.target until gateway address is pingable.
    #
    # Type=oneshot is what makes before=/wantedBy= hold the target: with
    # the default Type=simple the start job completes as soon as the shell
    # forks and the ping loop just runs in the background, so the target was
    # reached immediately on every host (seen on nc-um350-2, 2026-11-28).
    systemd.services."gateway-online" = {
      enable = true;
      before = [ "network-online.target" ];
      after = [ "nss-lookup.target" ];
      wantedBy = [ "network-online.target" ];

      unitConfig = {
        DefaultDependencies = "no";
      };

      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;

        # Give up eventually. The target only Wants this unit, so a gateway
        # that never answers degrades to starting without the wait rather
        # than a wedged boot.
        TimeoutStartSec = "5min";

        ExecStart = ''
          /bin/sh -c "while ! ${pkgs.iputils}/bin/ping -c 1 \
            ${escapeShellArg cfg.addr}; do sleep 1; done"
        '';
      };
    };
  };
}
