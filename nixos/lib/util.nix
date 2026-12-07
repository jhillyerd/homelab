{ catalog, ... }:
{
  # Static cluster addressing for a host, as a module to be imported:
  #
  #   imports = [ (util.mkClusterNetwork self "enp0s18") ];
  #
  # The interface name is a required argument so the [Match] section can
  # never be left to a hardware module that happens not to declare it: a
  # `systemd.network.networks` entry with no match is silently ignored by
  # networkd, which is how the cluster config went unnoticed on fractal.
  mkClusterNetwork = self: interface: {
    config = {
      systemd.network.enable = true;
      networking.useDHCP = false;

      systemd.network.networks."10-cluster" = {
        matchConfig.Name = interface;
        networkConfig = {
          DHCP = "no";
          LinkLocalAddressing = "no";
          IPv6AcceptRA = "no";
        };
        address = [ (self.ip.priv + "/18") ];
        gateway = [ "192.168.128.1" ];
        dns = [
          catalog.dns.ns2
          catalog.dns.ns3
          catalog.dns.ns1
        ];
        domains = [
          "home.arpa"
          "dyn.home.arpa"
        ];
      };
    };
  };
}
