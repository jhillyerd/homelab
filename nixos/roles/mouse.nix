{
  config,
  lib,
  pkgs,
  pkgs-unstable,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;
  cfg = config.roles.mouse;
in
{
  options.roles.mouse = {
    enable = mkEnableOption ''
      Mouse button remapping: ratbagd/Piper for the device's onboard
      profiles plus input-remapper for button->key/macro bindings.
    '';
  };

  config = mkIf cfg.enable {
    # libratbag reads/writes the mouse's onboard profile slots -- the same
    # memory G HUB's "On-Board Memory Mode" uses on Windows. The module
    # also puts ratbagctl on PATH, which is what per-game switching
    # scripts should call (ratbagctl <device> profile active set N).
    # Note G HUB in host mode deactivates onboard profiles on the Windows
    # side; libratbag switches the device back on connection.
    services.ratbagd.enable = true;

    environment.systemPackages = [
      # GUI front-end for ratbagd: edits the onboard slots (button roles,
      # DPI stages). It cannot store keys/macros -- a firmware limitation
      # of the onboard slots, not a missing feature. Use input-remapper
      # below for those.
      pkgs.piper
    ];

    # input-remapper: button -> key/macro bindings via evdev->uinput, so
    # it works under sway/Wayland. Presets are per-user
    # (~/.config/input-remapper) and can be applied from the CLI with
    # input-remapper-control --device <name> --preset <name>, which is
    # the hook point for scripted per-game switching. The udev rules
    # re-apply autoloaded presets on hotplug; nixpkgs ships them off by
    # default (see sezanzeb/input-remapper#140).
    services.input-remapper.enable = true;
    services.input-remapper.enableUdevRules = true;
    # Pinned to unstable for 2.2.1 (stable has 2.2.0): while a preset is
    # applied, events are forwarded through a uinput clone, and 2.2.0's
    # clone loses the hwdb MOUSE_DPI property (suffixed name, no ID_BUS).
    # libinput then assumes 1000 DPI, so the G502 at 2400 DPI gets ~2.4x
    # pointer speed and a different adaptive-accel curve. 2.2.1 keeps the
    # source name and ships 69-input-remapper-forwarded.rules to restore
    # ID_BUS (sezanzeb/input-remapper#1290). Drop once stable has 2.2.1.
    services.input-remapper.package = pkgs-unstable.input-remapper;

    # input-remapper-gtk needs read access to /dev/input to list devices
    # and record keys. Add membership on the stock input group rather
    # than reaching into users.users (same pattern as roles/gaming.nix).
    users.groups.input.members = [ "james" ];
  };
}
