# A scratch host for building up new service configurations.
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
  networking.firewall.enable = false;

  ### Temporary configuration below.
}
