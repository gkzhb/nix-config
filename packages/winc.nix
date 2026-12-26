{
  lib,
  stdenvNoCC,
  fetchurl,
  dpkg,
  autoPatchelfHook,
  makeWrapper,
  stdenv,
  fontconfig,
  libx11,
  libxcb,
  libxcursor,
  libxi,
  libxkbcommon,
  libxrandr,
  wayland,
  poppler-utils,
  xdg-utils,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "winc";
  version = "0.3.1030";

  src = fetchurl {
    url = "https://github.com/DEEIX-AI/Winc/releases/download/v${finalAttrs.version}/Winc-${finalAttrs.version}-linux-x64.deb";
    hash = "sha256-071xUvAqCVmR6C9MLl006e6ah+T3Leqix1vZLuk+bv0=";
  };

  nativeBuildInputs = [
    autoPatchelfHook
    dpkg
    makeWrapper
  ];
  buildInputs = [ (lib.getLib stdenv.cc.cc) ];

  # The editor dynamically loads these libraries rather than linking them.
  runtimeDependencies = map lib.getLib [
    fontconfig
    libx11
    libxcb
    libxcursor
    libxi
    libxkbcommon
    libxrandr
    wayland
  ];

  unpackPhase = ''
    runHook preUnpack
    dpkg-deb -x "$src" .
    runHook postUnpack
  '';
  dontBuild = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    mkdir -p "$out"
    cp -a usr/bin usr/share "$out/"
    wrapProgram "$out/bin/winc" \
      --prefix PATH : ${
        lib.makeBinPath [
          poppler-utils
          xdg-utils
        ]
      }
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    "$out/bin/winc" --version | grep -F "${finalAttrs.version}"
    runHook postInstallCheck
  '';

  meta = {
    description = "Native desktop code editor with Git and an integrated terminal";
    homepage = "https://github.com/DEEIX-AI/Winc";
    license = lib.licenses.gpl3Plus;
    platforms = [ "x86_64-linux" ];
    mainProgram = "winc";
  };
})
