# Packages owned by this repo, as a set built against an imported pkgs.
{ pkgs }:

{
  octodns-cloudflare = pkgs.python3Packages.callPackage ./octodns-cloudflare.nix { };
}
