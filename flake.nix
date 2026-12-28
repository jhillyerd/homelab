{
  description = "home lab: nixos hosts, nomad jobs & ops tooling";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.05";
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixpkgs-unstable";

    agenix = {
      url = "github:ryantm/agenix/main";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    agenix-template.url = "github:jhillyerd/agenix-template/main";

    homesite = {
      url = "github:jhillyerd/homesite/main";
      inputs.flake-utils.follows = "flake-utils";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    hw-gauge = {
      url = "github:jhillyerd/hw-gauge";
      inputs.flake-utils.follows = "flake-utils";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    llm-agents = {
      url = "github:numtide/llm-agents.nix";
      # Pinned to their own nixpkgs-unstable: packages are CI-tested against
      # it daily, and we have no numtide cache configured to make a local
      # rebuild against ours worthwhile.
    };

    nexus = {
      url = "github:jhillyerd/nexus";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    flake-utils.url = "github:numtide/flake-utils";

    flake-parts.url = "github:hercules-ci/flake-parts";
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [ "x86_64-linux" ];

      imports = [
        ./flake-modules/nixos.nix
        ./flake-modules/packages.nix
        ./flake-modules/devshell.nix
      ];
    };
}
