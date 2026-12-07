{ self, util, ... }:
{
  imports = [
    ../common
    ../common/onprem.nix
    # Static cluster addressing from the catalog (see nixos/lib/util.nix).
    (util.mkClusterNetwork self "enp0s18")
  ];

  roles.workstation.enable = true;

  roles.tailscale.enable = true;
  networking.firewall.enable = false;

  fileSystems."/home" = {
    device = "/dev/disk/by-label/home";
    fsType = "ext4";
  };

  roles.upsmon = {
    enable = true;
    wave = 1;
  };
}
