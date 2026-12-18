{ pkgs, ... }:

let
  # Certificate material is renewed on the host. Managed vhosts do not depend
  # on the mutable /etc/nginx/cert.conf used by manually managed sites.
  tls = pkgs.writeText "vps-nginx-tls.conf" ''
    listen 443 ssl;
    listen [::]:443 ssl;
    http2 on;
    ssl_certificate /etc/letsencrypt/live/gkzhb.top/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/gkzhb.top/privkey.pem;
    include /etc/letsencrypt/options-ssl-nginx.conf;
  '';
  modelLocations = builtins.concatStringsSep "\n    " (
    map (path: "location = /v1/${path} { proxy_pass http://127.0.0.1:3425/v1/${path}; }") [
      "models"
      "chat/completions"
      "responses"
      "messages"
      "embeddings"
    ]
  );
  render =
    name:
    pkgs.replaceVars ../nginx/${name}.conf (
      { inherit tls; } // pkgs.lib.optionalAttrs (name == "magpie") { inherit modelLocations; }
    );
  managedSites = pkgs.linkFarm "vps-nginx-sites" [
    {
      name = "new-api.conf";
      path = render "new-api";
    }
    {
      name = "ntfy.conf";
      path = render "ntfy";
    }
    {
      name = "magpie.conf";
      path = render "magpie";
    }
  ];
in
{
  services.nginx = {
    enable = true;
    recommendedProxySettings = true;
    recommendedTlsSettings = true;
    recommendedGzipSettings = true;

    appendHttpConfig = ''
      # Only the migrated, hand-managed sites live here. The old conf.d is
      # deliberately not included, so it can be kept for rollback.
      include /etc/nginx/legacy.d/*.conf;

      map $http_upgrade $vps_connection_upgrade {
          default upgrade;
          ""      "";
      }
      include ${managedSites}/*.conf;
    '';
  };
}
