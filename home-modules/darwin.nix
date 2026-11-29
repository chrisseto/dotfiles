{ config
, pkgs
, ...
}: {
  home.packages = [
    pkgs.reattach-to-user-namespace
    pkgs.smolvm # microVM runtime (Hypervisor.framework).
  ];
}
