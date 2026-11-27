{
  lib,
  stdenvNoCC,
  fetchurl,
}:

let
  version = "0.3.1";
in
stdenvNoCC.mkDerivation {
  pname = "picoclaw";
  inherit version;

  # Sipeed's Linux ARM64 release uses CGO_ENABLED=0 and the goolm build tag.
  src = fetchurl {
    url = "https://github.com/sipeed/picoclaw/releases/download/v${version}/picoclaw_Linux_arm64.tar.gz";
    hash = "sha256-54qw3gXQAGmP+LMkWOccsxNOUunq9UDjMjpy6ZFN4GA=";
  };

  sourceRoot = ".";
  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 picoclaw "$out/bin/picoclaw"
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    export HOME="$TMPDIR/picoclaw-home"
    mkdir -p "$HOME"
    "$out/bin/picoclaw" version | grep -F '${version}'
    "$out/bin/picoclaw" gateway --help | grep -F -- '--host'
    runHook postInstallCheck
  '';

  meta = {
    description = "Lightweight personal AI assistant";
    homepage = "https://github.com/sipeed/picoclaw";
    license = lib.licenses.mit;
    platforms = [ "aarch64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "picoclaw";
  };
}
