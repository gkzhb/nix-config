{ ... }:
{
  # Normal system-manager activation uses sops-nix. The targeted deployment's
  # user oneshot decrypts the same file without switching unrelated host services.
  sops.secrets.itsaplan-env = {
    sopsFile = ../../../secrets/devbox-itsaplan.env;
    format = "dotenv";
    key = "";
    owner = "zhanghaibin.zhb";
    group = "zhanghaibin.zhb";
    mode = "0600";
  };
}
