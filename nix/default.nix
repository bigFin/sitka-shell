{
  rev,
  lib,
  stdenv,
  makeWrapper,
  makeFontsConf,
  fish,
  ddcutil,
  brightnessctl,
  app2unit,
  networkmanager,
  lm_sensors,
  swappy,
  wl-clipboard,
  libqalculate,
  fftw,
  bash,
  coreutils,
  python3,
  util-linux,
  hyprland ? null,
  material-symbols,
  rubik,
  nerd-fonts,
  qt6,
  quickshell,
  aubio,
  libcava,
  pipewire,
  xkeyboard-config,
  cmake,
  ninja,
  pkg-config,
  debug ? false,
  extraRuntimeDeps ? [],
}: let
  quickshellWithImageFormats = quickshell.withModules [qt6.qtimageformats];
  version = "1.1.1";
  sourceRoot = ./..;
  cleanSource = lib.cleanSourceWith {
    src = sourceRoot;
    filter = path: type: let
      rel = lib.removePrefix "${toString sourceRoot}/" (toString path);
      excluded = [
        ".direnv"
        ".git"
        ".stfolder"
        "build"
        "result"
      ];
    in
      !(builtins.elem rel excluded || lib.any (name: lib.hasPrefix "${name}/" rel) excluded);
  };

  runtimeDeps =
    [
      fish
      ddcutil
      brightnessctl
      app2unit
      networkmanager
      lm_sensors
      swappy
      wl-clipboard
      libqalculate
      bash
      coreutils
      util-linux
      qt6.qtshadertools
    ]
    ++ lib.optional (hyprland != null) hyprland
    ++ extraRuntimeDeps;

  fontconfig = makeFontsConf {
    fontDirectories = [material-symbols rubik nerd-fonts.caskaydia-cove];
  };

  cmakeVersionFlags = [
    (lib.cmakeFeature "VERSION" version)
    (lib.cmakeFeature "GIT_REVISION" rev)
    (lib.cmakeFeature "DISTRIBUTOR" "nix-flake")
  ];

  extras = stdenv.mkDerivation {
    name = "sitka-extras${lib.optionalString debug "-debug"}";
    src = lib.fileset.toSource {
      root = ./..;
      fileset = lib.fileset.union ./../CMakeLists.txt ./../extras;
    };

    nativeBuildInputs = [cmake ninja];

    cmakeFlags =
      [
        (lib.cmakeFeature "ENABLE_MODULES" "extras")
        (lib.cmakeFeature "INSTALL_LIBDIR" "${placeholder "out"}/lib")
      ]
      ++ cmakeVersionFlags;
  };

  plugin = stdenv.mkDerivation {
    name = "sitka-qml-plugin${lib.optionalString debug "-debug"}";
    src = lib.fileset.toSource {
      root = ./..;
      fileset = lib.fileset.union ./../CMakeLists.txt ./../plugin;
    };

    nativeBuildInputs = [cmake ninja pkg-config qt6.qtshadertools];
    buildInputs = [qt6.qtbase qt6.qtdeclarative qt6.qtshadertools fftw qt6.qtmultimedia libqalculate pipewire aubio libcava];

    dontWrapQtApps = true;
    cmakeFlags =
      [
        (lib.cmakeFeature "ENABLE_MODULES" "plugin")
        (lib.cmakeFeature "INSTALL_QMLDIR" qt6.qtbase.qtQmlPrefix)
      ]
      ++ cmakeVersionFlags;
  };
in
  stdenv.mkDerivation {
    inherit version;
    pname = "sitka-shell${lib.optionalString debug "-debug"}";
    src = cleanSource;

    nativeBuildInputs = [cmake ninja makeWrapper qt6.wrapQtAppsHook];
    buildInputs = [quickshellWithImageFormats extras plugin xkeyboard-config qt6.qtbase];
    propagatedBuildInputs = runtimeDeps;

    cmakeBuildType =
      if debug
      then "Debug"
      else "RelWithDebInfo";
    cmakeFlags =
      [
        (lib.cmakeFeature "ENABLE_MODULES" "shell")
        (lib.cmakeFeature "INSTALL_QSCONFDIR" "${placeholder "out"}/share/sitka-shell")
      ]
      ++ cmakeVersionFlags;

    dontStrip = debug;

    prePatch = ''
      substituteInPlace scripts/sitka-antigravity-statusline \
        --replace-fail '/usr/bin/env -S python3 -IS' '${python3}/bin/python3 -IS'
      # Only patch PAM path if we are on a NixOS-like system or it exists
      if grep -q "pam_fprintd.so" assets/pam.d/fprint; then
        if [ -f /run/current-system/sw/lib/security/pam_fprintd.so ]; then
          substituteInPlace assets/pam.d/fprint \
            --replace-fail pam_fprintd.so /run/current-system/sw/lib/security/pam_fprintd.so
        fi
      fi

      substituteInPlace shell.qml \
        --replace-fail 'ShellRoot {' 'ShellRoot {  settings.watchFiles: false'
    '';

    postInstall = ''
      makeWrapper ${quickshellWithImageFormats}/bin/qs $out/bin/sitka-shell \
      	--prefix PATH : "${lib.makeBinPath runtimeDeps}" \
      	--set FONTCONFIG_FILE "${fontconfig}" \
      	--set SITKA_LIB_DIR ${extras}/lib \
        --set SITKA_XKB_RULES_PATH ${xkeyboard-config}/share/xkeyboard-config-2/rules/base.lst \
      	--add-flags "-p $out/share/sitka-shell"

      # Create sitka-ipc wrapper for IPC commands
      # This provides a stable command that always matches the running sitka-shell instance
      makeWrapper ${quickshellWithImageFormats}/bin/qs $out/bin/sitka-ipc \
        --add-flags "-p $out/share/sitka-shell" \
        --add-flags "ipc"

      mkdir -p $out/lib
      ln -s "$out/share/sitka-shell/scripts/sitka-antigravity-statusline" "$out/bin/sitka-antigravity-statusline"
      ln -s ${extras}/lib/* $out/lib/
    '';

    passthru = {
      inherit plugin extras;
    };

    meta = {
      description = "Niri-first desktop shell built with Quickshell";
      homepage = "https://github.com/bigFin/sitka-shell";
      license = lib.licenses.gpl3Only;
      mainProgram = "sitka-shell";
    };
  }
