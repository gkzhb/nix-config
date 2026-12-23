{ pkgs, ... }:
{
  # Roam verifies every config-path ancestor. /data00 belongs to another user,
  # so keep only its configuration on a trusted, root-managed path.
  systemd.services.pi-roam-config = {
    description = "Prepare private Pi Roam configuration directory";
    wantedBy = [ "system-manager.target" ];
    before = [ "home-manager-zhanghaibin.zhb.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.coreutils}/bin/install -d -o zhanghaibin.zhb -g zhanghaibin.zhb -m 0700 /var/lib/pi-roam-zhanghaibin.zhb /var/lib/pi-roam-zhanghaibin.zhb/config";
    };
  };
}
