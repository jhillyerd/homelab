{
  config,
  lib,
  pkgs,
  authorizedKeys,
  nixpkgs-unstable,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;
  cfg = config.roles.workstation;
  browserLibs = import ../lib/browser-libs.nix pkgs;
in
{
  options.roles.workstation = {
    enable = mkEnableOption "Base CLI workstation";
  };

  config = mkIf cfg.enable {
    environment.systemPackages =
      let
        system = pkgs.stdenv.hostPlatform.system;
        unstable = nixpkgs-unstable.legacyPackages.${system};
      in
      (with pkgs; [
        bashmount
        bc
        cachix
        chezmoi
        docker-compose
        forgejo-cli
        fzf
        gcc
        gh
        glow # markdown viewer
        gnumake
        gnupg
        grafana-loki
        kitty # always install for terminfo
        lazydocker
        lazygit
        lynx
        nfs-utils
        nixd
        nixfmt
        nixpkgs-review
        nodejs
        nomad
        openssl
        pam_u2f
        patchelf
        postgresql_16
        python3Packages.python-lsp-server
        ripgrep
        sesh
        sshfs
        starship
        steam-run-free
        lua-language-server
        tmux
        tree-sitter
        universal-ctags
        unzip
        usbutils
        uv
        watchexec
        yaml-language-server
        yazi # file manager
        zip
      ])
      ++ (with unstable; [
        devenv
      ]);

    # Programs and services
    programs = {
      _1password.enable = true;
      direnv.enable = true;
      fish.enable = true;
      fzf.keybindings = true;
      mosh.enable = true;
      nix-ld = {
        enable = true; # For non-nix binaries.
        # Downloaded browsers: T3 Code's chrome-headless-shell, Playwright.
        libraries = browserLibs.chromium;
      };
      zoxide.enable = true;
    };

    # NFS mount support
    boot.supportedFilesystems = [ "nfs" ];
    services.rpcbind.enable = true;

    services.udisks2.enable = true;

    # Fonts for headless browser rendering on hosts without a desktop.
    fonts.packages = browserLibs.fonts;

    services.udev.extraRules = ''
      ACTION!="add|change", GOTO="probe_rs_rules_end"
      SUBSYSTEM=="gpio", MODE="0660", GROUP="dialout", TAG+="uaccess"
      SUBSYSTEM!="usb|tty|hidraw", GOTO="probe_rs_rules_end"

      # STMicroelectronics ST-LINK/V2
      ATTRS{idVendor}=="0483", ATTRS{idProduct}=="3748", MODE="660", GROUP="dialout", TAG+="uaccess"
      # DAP42 Bluepill CMSIS-DAP Debug Probe
      ATTRS{idVendor}=="1209", ATTRS{idProduct}=="da42", MODE="660", GROUP="dialout", TAG+="uaccess"
      # Microbit v2 CMSIS-DAP Debug Probe
      ATTRS{idVendor}=="0d28", ATTRS{idProduct}=="0204", MODE="660", GROUP="dialout", TAG+="uaccess"
      # WeACT Blackbill CMSIS-DAP Debug Probe
      ATTRS{idVendor}=="c251", ATTRS{idProduct}=="f001", MODE="660", GROUP="dialout", TAG+="uaccess"

      LABEL="probe_rs_rules_end"
    '';

    virtualisation.docker.enable = true;

    # Environment
    environment.sessionVariables = {
      # Workaround for fish: https://github.com/NixOS/nixpkgs/issues/36146
      TERMINFO_DIRS = "/run/current-system/sw/share/terminfo";
    };

    # Users
    users.mutableUsers = true;

    # Extend common/default.nix user configuration
    users.users.james = {
      uid = 1026;
      isNormalUser = true;
      home = "/home/james";
      description = "James Hillyerd";
      shell = pkgs.fish;
      initialPassword = "hello github";

      extraGroups = [
        "audio"
        "dialout"
        "docker"
        "libvirtd"
        "podman"
        "networkmanager"
        "vboxsf"
        "video"
        "wheel"
      ];

      openssh.authorizedKeys.keys = authorizedKeys;
    };

    security.sudo.wheelNeedsPassword = false;

    # U2F (e.g. YubiKey) as sufficient auth for sudo and polkit only,
    # not for regular logins or screenlocks.
    security.pam.u2f = {
      control = "sufficient";
      settings.cue = true;
    };
    security.pam.services.sudo.u2f.enable = true;
    security.pam.services.polkit-1.u2f.enable = true;

    # polkit's PAM helper is sandboxed.  The upstream NixOS override that
    # exposes FIDO devices and the user's u2f_keys file is conditional on
    # security.pam.u2f.enable, but enabling that globally would add U2F to
    # every PAM service.  We only enable it for sudo and polkit, so apply the
    # required sandbox exceptions directly to polkit's helper.
    systemd.services."polkit-agent-helper@".serviceConfig = {
      # Polkit's PAM helper is a oneshot unit with an infinite default start
      # timeout. Bound U2F touch requests so abandoned clients cannot keep an
      # authenticator waiting indefinitely.
      TimeoutStartSec = "2min";
      PrivateDevices = false;
      DeviceAllow = [
        "/dev/urandom r"
        "char-hidraw rw"
      ];
      ProtectHome = "read-only";
    };

    nix = {
      settings = {
        connect-timeout = 5;
        keep-derivations = true;
        keep-outputs = true;
        log-lines = 25;
        trusted-users = [
          "root"
          "james"
        ];
      };

      # Enable nix flakes, not yet stable.
      extraOptions = ''
        experimental-features = nix-command flakes
      '';
    };
  };
}
