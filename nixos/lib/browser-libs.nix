# Libraries and fonts for prebuilt (non-Nix) browsers: Playwright downloads,
# T3 Code's chrome-headless-shell, etc. These are upstream FHS ELFs run
# through nix-ld, so they need the libraries they link/dlopen on the loader
# path. The sets mirror what nixpkgs patches into the identical upstream
# binaries in pkgs/development/web/playwright/{chromium,firefox}.nix.
#
# Usage: `browserLibs = import ../lib/browser-libs.nix pkgs;`
pkgs: {
  # Chromium, Chrome, and chrome-headless-shell. The headless shell needs
  # only a subset; cups/cairo/pango are linked by full Chrome builds.
  chromium = with pkgs; [
    alsa-lib
    at-spi2-atk
    atk
    cairo
    cups
    dbus
    expat
    fontconfig.lib
    freetype
    glib
    libGL
    libgbm
    libxkbcommon
    nspr
    nss
    pango
    pciutils
    systemdMinimal # libudev (dlopened)
    vulkan-loader
    libx11
    libxcb
    libxcomposite
    libxcursor
    libxdamage
    libxext
    libxfixes
    libxi
    libxrandr
    libxrender
    libxscrnsaver
  ];

  # Firefox additions on top of `chromium` (adds the GTK subtree).
  firefox = with pkgs; [
    dbus-glib
    gdk-pixbuf
    gtk3
    libepoxy
    libva
    libxt
    libxtst
  ];

  # Baseline fonts for headless rendering (screenshots, PDFs) on hosts
  # without a desktop font set.
  fonts = with pkgs; [
    dejavu_fonts
    liberation_ttf_v2
    noto-fonts-color-emoji
  ];
}
