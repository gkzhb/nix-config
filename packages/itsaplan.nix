{
  lib,
  stdenv,
  fetchzip,
  bun,
  nodejs_24,
  makeWrapper,
  autoPatchelfHook,
  cacert,
}:
let
  version = "1.15.0";
  src = fetchzip {
    extension = "tar.gz";
    url = "https://codeload.github.com/croffasia/itsaplan/tar.gz/c7914b1783270afa6b229da47df0a69de72d62b3";
    hash = "sha256-9vxzd108fXzYLYtCo+q9bSg3TJrnisDP/g8mEKoN/LE=";
  };
  dependencies = stdenv.mkDerivation {
    pname = "itsaplan-dependencies";
    inherit version src;
    nativeBuildInputs = [
      bun
      cacert
    ];
    dontConfigure = true;
    dontBuild = true;
    dontFixup = true;
    impureEnvVars = lib.fetchers.proxyImpureEnvVars;
    installPhase = ''
      export HOME="$TMPDIR/home"
      mkdir -p "$HOME"
      # Public npm is reachable directly; keep proxy only for GitHub source fetches.
      unset http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY
      bun install --frozen-lockfile --ignore-scripts --network-concurrency 32 --registry https://registry.npmjs.org
      mkdir -p "$out"
      cp -a . "$out/"
    '';
    outputHashMode = "recursive";
    outputHashAlgo = "sha256";
    outputHash = "sha256-h2SgQBxh5rdX4MUXbNnrsOvlnK62ljogGt4uRiUX8mA=";
  };
in
stdenv.mkDerivation {
  pname = "itsaplan";
  inherit version;
  src = dependencies;
  nativeBuildInputs = [
    bun
    nodejs_24
    makeWrapper
    autoPatchelfHook
  ];
  buildInputs = [ stdenv.cc.cc.lib ];
  dontConfigure = true;
  # Native optional dependencies include musl variants which this glibc host never loads.
  autoPatchelfIgnoreMissingDeps = [ "libc.musl-x86_64.so.1" ];
  env = {
    NEXT_TELEMETRY_DISABLED = "1";
    BUN_RUNTIME_TRANSPILER_CACHE_PATH = "0";
    LD_LIBRARY_PATH = lib.makeLibraryPath [ stdenv.cc.cc.lib ];
  };
  postPatch = ''
    substituteInPlace apps/api/src/index.ts \
      --replace-fail 'app.listen(Number(process.env.API_PORT ?? 3000));' \
        'app.listen({ port: Number(process.env.API_PORT ?? 3000), hostname: "127.0.0.1" });'
    substituteInPlace apps/web/next.config.ts \
      --replace-fail "experimental: { agentUpgrade: 'security' }," \
        "experimental: { agentUpgrade: 'security', cpus: 2 },"
  '';
  buildPhase = ''
    runHook preBuild
    export HOME="$TMPDIR/home"
    mkdir -p "$HOME"
    export NODE_OPTIONS=--max-old-space-size=4096
    export SWC_NATIVE_BINDING_CACHE=$(mktemp -d /tmp/itsaplan-swc.XXXXXX)
    chmod 0700 "$SWC_NATIVE_BINDING_CACHE"
    # Nix maps sandbox root to nobody; SWC rejects that owner even on sticky /tmp.
    # This cache is private to the build sandbox, never a runtime/shared cache.
    export SWC_NATIVE_BINDING_CACHE_SKIP_SECURITY_CHECK=1
    find node_modules/.bun -maxdepth 1 -type d -name '*linux*musl*' -exec rm -rf {} +
    patchShebangs node_modules apps packages
    autoPatchelf node_modules apps packages
    (cd apps/web && bun run build)
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    mkdir -p "$out/lib/itsaplan" "$out/lib/itsaplan-web" "$out/bin"
    cp -a apps packages node_modules package.json bun.lock CHANGELOG.md LICENSE "$out/lib/itsaplan/"
    cp -a apps/web/.next/standalone/. "$out/lib/itsaplan-web/"
    cp -a apps/web/.next/static "$out/lib/itsaplan-web/apps/web/.next/"
    cp -a apps/web/public "$out/lib/itsaplan-web/apps/web/"
    rm -rf "$out/lib/itsaplan/apps/web/.next"
    for entry in api worker bot; do
      makeWrapper ${bun}/bin/bun "$out/bin/itsaplan-$entry" \
        --add-flags "run $out/lib/itsaplan/apps/$entry/src/index.ts" \
        --set-default SSL_CERT_FILE ${cacert}/etc/ssl/certs/ca-bundle.crt \
        --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [ stdenv.cc.cc.lib ]}
    done
    makeWrapper ${bun}/bin/bun "$out/bin/itsaplan-migrate" \
      --add-flags "run $out/lib/itsaplan/packages/db/src/migrate.ts"
    makeWrapper ${nodejs_24}/bin/node "$out/bin/itsaplan-web" \
      --add-flags "$out/lib/itsaplan-web/apps/web/server.js" \
      --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [ stdenv.cc.cc.lib ]}
    for tree in "$out/lib/itsaplan" "$out/lib/itsaplan-web"; do
      for addon in "$tree"/node_modules/.bun/@img+sharp-linux-x64@*/node_modules/@img/sharp-linux-x64/lib/*.node; do
        for vips in "$tree"/node_modules/.bun/@img+sharp-libvips-linux-x64@*/node_modules/@img/sharp-libvips-linux-x64/lib; do
          patchelf --set-rpath "$vips:${lib.makeLibraryPath [ stdenv.cc.cc.lib ]}" "$addon"
        done
      done
    done
    find "$out" -xtype l -lname '*musl*' -delete
    runHook postInstall
  '';
  passthru = { inherit dependencies; };
  meta = {
    description = "Self-hosted project tracker with native Bun services and a Next.js frontend";
    homepage = "https://github.com/croffasia/itsaplan";
    license = lib.licenses.agpl3Only;
    platforms = [ "x86_64-linux" ];
    mainProgram = "itsaplan-api";
  };
}
