{ pkgs, ... }:

let
  # Static Tailscale IPv4 address of gkzhb-vps.
  tailnetAddress = "100.64.0.10";
  zone = "h.gkzhb.top";
  # The file plugin gives wildcard records DNS semantics; hosts only matches literal names.
  zoneFile = pkgs.writeText "db.${zone}" ''
    $ORIGIN ${zone}.
    $TTL 300
    @ IN SOA dns.${zone}. hostmaster.${zone}. (1 3600 600 604800 300)
    @ IN NS dns.${zone}.
    dns IN A ${tailnetAddress}

    home   IN A 100.64.0.13
    *.home IN A 100.64.0.13
    mido   IN A 100.64.0.15
    *.mido IN A 100.64.0.15
    zhb    IN A 100.64.0.16
    *.zhb  IN A 100.64.0.16
  '';
  corefile = pkgs.writeText "Corefile" ''
    ${zone}:53 {
        bind 127.0.0.1 ${tailnetAddress}
        file ${zoneFile} ${zone}
        errors
    }
  '';
in
{
  systemd.services.coredns = {
    description = "CoreDNS authoritative server for ${zone}";
    wantedBy = [ "system-manager.target" ];
    wants = [ "tailscaled.service" ];
    after = [ "tailscaled.service" ];
    serviceConfig = {
      ExecStart = "${pkgs.coredns}/bin/coredns -conf ${corefile}";
      DynamicUser = true;
      AmbientCapabilities = "CAP_NET_BIND_SERVICE";
      CapabilityBoundingSet = "CAP_NET_BIND_SERVICE";
      NoNewPrivileges = true;
      Restart = "on-failure";
      # tailscaled can be active before it has assigned the IP address.
      RestartSec = "10s";
    };
  };
}
