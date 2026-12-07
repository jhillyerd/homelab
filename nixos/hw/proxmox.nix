# Proxmox VE Guest Hardware
{ lib, modulesPath, ... }:
{
  boot.loader.grub.enable = true;
  boot.loader.grub.device = "/dev/sda";

  # Hardware configuration
  imports = [ (modulesPath + "/profiles/qemu-guest.nix") ];

  boot = {
    initrd.availableKernelModules = [ "uas" ];
    initrd.kernelModules = [ ];

    kernelModules = [ ];
    extraModulePackages = [ ];

    kernelParams = [ "console=ttyS0" ];
  };

  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
  };

  swapDevices = [ ];

  networking.useDHCP = false;

  # The cluster network itself (address, gateway, DNS, [Match]) comes from the
  # host module via util.mkClusterNetwork; this only has to keep networkd
  # running so that entry is actually applied.
  systemd.network.enable = true;

  nix.settings.max-jobs = lib.mkOverride 500 2;

  services.qemuGuest.enable = true;
}
