{
  lib,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  gcc,
  zlib,
}:
let
  release = builtins.fromJSON (builtins.readFile ./pi-roam-release.json);
  system = "linux-x64";
  fetchPiece =
    piece:
    fetchurl {
      url = "https://dl.earendil.com/pi-roam/stable/files/${piece.file}";
      sha256 = piece.sha256;
    };
  roam = fetchPiece release.pieces.pi-roam;
  node = fetchPiece release.pieces.node.${system};
  daemons = lib.mapAttrs (_: fetchPiece) release.pieces.piEnv;
in
stdenvNoCC.mkDerivation {
  pname = "pi-roam";
  version = "1.10.0-build.${release.build}";
  dontUnpack = true;
  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [
    gcc.cc.lib
    zlib
  ];

  installPhase = ''
    runHook preInstall
    build="$out/lib/pi-roam"
    mkdir -p "$build/node" "$build/pi-env" "$out/bin"
    tar -xzf ${roam} -C "$build"
    tar -xzf ${node} -C "$build/node"
    ${lib.concatStringsSep "\n" (
      lib.mapAttrsToList (_: src: ''
        tar -xzf ${src} -C "$build/pi-env"
      '') daemons
    )}
    # Keep the release's relative node/esbuild/pi-env links. Do not wrap foreign
    # daemons: Roam can copy them to SSH machines of their respective platforms.
    ln -s "$build/bin/pi-roam" "$out/bin/pi-roam"
    runHook postInstall
  '';

  # Foreign ELF daemons must remain usable on the remote system, not rewritten
  # with this host's Nix loader. Patch only binaries executed on this machine.
  dontAutoPatchelf = true;
  postFixup = ''
    autoPatchelf "$out/lib/pi-roam/node/bin" \
      "$out/lib/pi-roam/pi-env/pi-env-${system}"
  '';

  passthru = { inherit release; };
  meta = {
    description = "Pi Roam agentic workspace server (official pinned release)";
    homepage = "https://pi.dev/roam";
    platforms = [ "x86_64-linux" ];
    mainProgram = "pi-roam";
    sourceProvenance = with lib.sourceTypes; [
      binaryNativeCode
      binaryBytecode
    ];
  };
}
