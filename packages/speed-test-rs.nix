{
  lib,
  stdenvNoCC,
  fetchurl,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "speed-test-rs";
  version = "0.2.0";

  # Upstream's static release includes the complete WebAssembly UI.
  src = fetchurl {
    url = "https://github.com/puttyman/speed-test-rs/releases/download/v${finalAttrs.version}/speed-test-rs-${finalAttrs.version}-x86_64-unknown-linux-musl.tar.gz";
    hash = "sha256-o+/nKttkk314EQydlO4DyYlrExwwzFa9Hi6fZoDIrUY=";
  };

  dontBuild = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 speed-test-rs "$out/bin/speed-test-rs"
    install -Dm644 -t "$out/share/doc/speed-test-rs" README.md LICENSE-MIT LICENSE-APACHE
    runHook postInstall
  '';

  meta = {
    description = "Self-hosted browser-based LAN speed test";
    homepage = "https://github.com/puttyman/speed-test-rs";
    license = with lib.licenses; [
      mit
      asl20
    ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "speed-test-rs";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
