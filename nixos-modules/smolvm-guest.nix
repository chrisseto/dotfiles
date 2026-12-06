# Run a NixOS system as a smolvm machine, managed by `smolctl`
# (packages/smolctl):
#
#   nix run .#smolctl -- up <name> [--flake <flake>#<nixosConfiguration>]
#
# smolvm boots its own kernel and runs an OCI image's command in a container;
# a command named `init` is run as PID 1, which is how this boots NixOS's
# stage 2 and then systemd.
#
# With `smolvm.shareHostStore` (the default) the image carries no store paths:
# the host's /nix/store is mounted read-only, and an overlayfs on top of it
# (upper layer on the machine's disk, /storage) takes anything the guest builds
# or substitutes, through a nix `local-overlay` store. Without it, the system's
# closure is copied into the image and the guest has its own store.
#
# This module only describes the machine: `system.build.smolctl` is a
# directory holding its smolfile and a config.json of the settings smolctl
# applies around smolvm (who `exec` runs as, credentials, SSH agent
# forwarding). smolctl keeps a link to it per machine, which is the GC root
# for everything the machine runs from the host store.
{ config, lib, pkgs, ... }:
let
  cfg = config.smolvm;
  inherit (config.networking) hostName;

  # The lower store is a `local` store rooted at lowerRoot: its store dir is a
  # bind of the host store, its state a per-boot copy of the host's database.
  lowerRoot = "/nix/.host";
  hostDb = "/nix/.host-db";
  # On the machine's ext4 disk: overlayfs refuses the image's root (itself an
  # overlay) and tmpfs-backed paths as an upper layer.
  upperRoot = "/storage/nix";
  overlayStore = "local-overlay://?lower-store=${lowerRoot}&upper-layer=${upperRoot}/upper&state=${upperRoot}/state";

  toplevel = config.system.build.toplevel;

  image = pkgs.dockerTools.buildLayeredImage {
    name = hostName;
    tag = "latest";
    contents = lib.optionals (!cfg.shareHostStore) [ toplevel ];
    includeStorePaths = !cfg.shareHostStore;
    # A store of its own needs its database, so nix knows what it holds.
    includeNixDB = !cfg.shareHostStore;
    # stage 2 expects these to exist; everything else comes from activation.
    fakeRootCommands = ''
      mkdir -p bin etc nix/var/nix root tmp usr var
      chmod 1777 tmp
      chmod 0700 root
    '';
    config = {
      Cmd = [ "${toplevel}/init" ];
      # For `smolvm machine exec`, which enters the container directly rather
      # than through a login. An interactive exec first looks its command up
      # in the image's files, outside the booted system, where /run is empty:
      # the system's own store path is there for that check to find.
      Env = [ "PATH=/run/wrappers/bin:/run/current-system/sw/bin:${config.system.path}/bin" ];
    };
  };

  volumes = lib.optionals cfg.shareHostStore [
    "/nix/store:/nix/store:ro"
    "/nix/var/nix/db:${hostDb}:ro"
  ] ++ cfg.volumes;

  # Host variable smolvm reads a credential's header value from, at start.
  credentialVar = name: "SMOLVM_CREDENTIAL_${lib.toUpper name}";

  smolfile = pkgs.writeText "${hostName}.smolfile" (''
    image = "${image}"
    net = true
    cpus = ${toString cfg.cpus}
    memory = ${toString cfg.memory}
    storage = ${toString cfg.storage}
    volumes = ${builtins.toJSON volumes}
    ports = ${builtins.toJSON cfg.ports}
    ${cfg.extraSmolfile}
  '' + lib.optionalString cfg.sshAgent ''
    # Last: a TOML table runs to the next one.
    [auth]
    ssh_agent = true
  '' + lib.concatStrings (lib.mapAttrsToList
    (name: c: ''
      [[network.credentials]]
      name = ${builtins.toJSON name}
      environment_variable = ${builtins.toJSON (credentialVar name)}
      allowed_hosts = ${builtins.toJSON c.hosts}
      set_header = ${builtins.toJSON c.header}
    '')
    cfg.credentials));

  # What smolctl does around smolvm for this machine.
  smolctlConfig = pkgs.writeText "${hostName}-smolctl.json" (builtins.toJSON {
    inherit (cfg) execUser sshAgent;
    # A store path, not /run/current-system: see the image's PATH.
    shell = "${pkgs.bashInteractive}/bin/bash";
    credentials = lib.mapAttrs
      (name: c: {
        variable = credentialVar name;
        inherit (c) tokenFile prefix;
      })
      cfg.credentials;
  });

  bundle = pkgs.linkFarm "${hostName}-smolctl" {
    "smolfile" = smolfile;
    "config.json" = smolctlConfig;
  };
in
{
  options.smolvm = {
    shareHostStore = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Mount the host's /nix/store read-only and overlay a writable layer on
        it, instead of shipping the system's closure in the image. The image is
        then tiny and nothing is copied, but the guest depends on the host
        keeping those paths (smolctl's link to the build is their GC root).
      '';
    };
    cpus = lib.mkOption { type = lib.types.int; default = 4; };
    memory = lib.mkOption { type = lib.types.int; default = 4096; description = "MiB"; };
    storage = lib.mkOption { type = lib.types.int; default = 64; description = "GiB; holds the guest's store additions"; };
    ports = lib.mkOption { type = lib.types.listOf lib.types.str; default = [ ]; example = [ "2222:22" ]; };
    volumes = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "/home/me/src:/src" ];
      description = "Extra smolfile volumes.";
    };
    execUser = lib.mkOption {
      type = lib.types.str;
      default = "root";
      description = "User `smolctl exec` runs as.";
    };
    sshAgent = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Forward the machine's own SSH agent into it (as $SSH_AUTH_SOCK, for
        every user). smolctl gives each machine name its own key and an
        agent holding only that key, so the guest can list and sign with that
        key while it runs (smolvm refuses every other agent request), but
        never read it. Changing this needs the machine recreated.
      '';
    };
    credentials = lib.mkOption {
      default = { };
      description = ''
        Credentials the machine can use but never read. On HTTPS requests to
        `hosts`, smolvm on the host sets the `header` request header to
        `prefix` + the token in `tokenFile`, replacing whatever the guest
        sent; the guest only ever sees an unused placeholder (in
        $SMOLVM_CREDENTIAL_<NAME>). The token is read when the machine
        starts, so a new token needs a restart. Adding, removing or changing
        one needs the machine recreated.

        Anything in the machine can still use the credential at those hosts
        while it runs; it just can't take it elsewhere.
      '';
      example = lib.literalExpression ''
        {
          anthropic = {
            tokenFile = "~/.config/smolvm/anthropic-token";
            hosts = [ "api.anthropic.com" ];
          };
        }
      '';
      type = lib.types.attrsOf (lib.types.submodule {
        options = {
          tokenFile = lib.mkOption {
            type = lib.types.str;
            description = "Host file holding the token. A leading `~` is the host user's home.";
          };
          hosts = lib.mkOption {
            type = lib.types.nonEmptyListOf lib.types.str;
            description = "Lowercase host names (or `*.example.com`) the header is set for.";
          };
          header = lib.mkOption {
            type = lib.types.str;
            default = "authorization";
            description = "Lowercase header to set.";
          };
          prefix = lib.mkOption {
            type = lib.types.str;
            default = "Bearer ";
            description = "Prepended to the token to make the header's value.";
          };
        };
      });
    };
    extraSmolfile = lib.mkOption { type = lib.types.lines; default = ""; };
  };

  config = lib.mkMerge [
    {
      boot.isContainer = true;
      # Machines are entered with `smolctl exec`, which runs commands as any
      # user through smolvm: no password or login key is needed.
      users.allowNoPasswordLogin = lib.mkDefault true;
      # The store needs no remount: shared, it's a read-only mount already;
      # otherwise it's part of the root, written by nix as usual.
      boot.nixStoreMountOpts = [ ];

      # smolvm's default network carries TCP/UDP with no interface in the
      # guest; DNS is answered by smolvm.
      networking.useDHCP = false;
      networking.useHostResolvConf = false;
      networking.firewall.enable = false;
      services.resolved.enable = false;
      networking.resolvconf.enable = false;
      environment.etc."resolv.conf".text = lib.mkDefault "nameserver 10.0.2.3\n";

      system.build.smolvmImage = image;
      system.build.smolfile = smolfile;
      system.build.smolctl = bundle;

      assertions = lib.mapAttrsToList
        (name: _: {
          assertion = builtins.match "[a-z0-9_]+" name != null;
          message = "smolvm.credentials.${name}: names are lowercase letters, digits and _.";
        })
        cfg.credentials;
    }

    (lib.mkIf cfg.sshAgent {
      # smolvm sets this for `machine exec` only; ssh logins and services
      # need it too. The socket is smolvm's bridge to the host agent.
      environment.variables.SSH_AUTH_SOCK = "/tmp/ssh-agent.sock";
    })

    (lib.mkIf cfg.shareHostStore {
      systemd.services.nix-store-overlay = {
        description = "Overlay a writable layer on the host's /nix/store";
        wantedBy = [ "local-fs.target" ];
        before = [ "local-fs.target" "nix-daemon.service" "nix-daemon.socket" ];
        unitConfig.DefaultDependencies = false;
        serviceConfig = { Type = "oneshot"; RemainAfterExit = true; };
        path = [ pkgs.util-linux pkgs.coreutils ];
        script = ''
          if [ "$(findmnt -n -o FSTYPE /nix/store | tail -1)" = overlay ]; then exit 0; fi

          install -d -m 0755 ${upperRoot} ${upperRoot}/state ${lowerRoot}/nix/store
          install -d -m 0700 ${upperRoot}/work
          install -d -m 1775 -g nixbld ${upperRoot}/upper

          rm -rf ${lowerRoot}/nix/var
          install -d -m 0755 ${lowerRoot}/nix/var/nix/db
          for f in schema db.sqlite db.sqlite-wal; do
            if [ -e ${hostDb}/$f ]; then cp ${hostDb}/$f ${lowerRoot}/nix/var/nix/db/; fi
          done

          mount --bind /nix/store ${lowerRoot}/nix/store
          mount -t overlay overlay \
            -o lowerdir=${lowerRoot}/nix/store,upperdir=${upperRoot}/upper,workdir=${upperRoot}/work \
            /nix/store
        '';
      };

      nix.settings.experimental-features = [ "local-overlay-store" ];
      # Only the daemon opens the overlay store; clients reach it through the
      # daemon (the default for anyone who can't write /nix/var/nix, and set
      # explicitly for root). Setting `store` in nix.conf would apply to clients.
      systemd.services.nix-daemon = {
        requires = [ "nix-store-overlay.service" ];
        after = [ "nix-store-overlay.service" ];
        environment.NIX_CONFIG = "store = ${overlayStore}";
      };
      environment.variables.NIX_REMOTE = "daemon";
    })
  ];
}
