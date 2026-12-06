# smolctl: run NixOS configurations that import nixos-modules/smolvm-guest.nix
# as smolvm machines. The one supported way to manage them; see `smolctl help`.
#
# Per machine, under $XDG_DATA_HOME/smolctl/<name>:
#   build        link to the machine's build (smolfile + config.json); the GC
#                root for everything it runs from the host store
#   config       the nixosConfiguration it's built from
#   flake        the flake it's built from, when given with --flake
#   id_ed25519   its SSH key, forwarded into it through an agent of its own
#                (socket in $XDG_RUNTIME_DIR/smolctl) holding only that key
{ lib
, writeShellApplication
, coreutils
, gnugrep
, jq
, openssh
, flake
}:
writeShellApplication {
  name = "smolctl";
  runtimeInputs = [ coreutils gnugrep jq openssh ];
  # smolvm, nix and systemd-run come from PATH: they must be the host's own.
  text = ''
    # smolvm otherwise watches every directory mounted from the host, which
    # for the whole store means walking it at every start: the boot then
    # times out. Read by the process that starts the machine.
    export SMOL_NO_HOT_RELOAD=1

    default_flake=${flake}
    data=''${XDG_DATA_HOME:-$HOME/.local/share}/smolctl
    runtime=''${XDG_RUNTIME_DIR:-$data/.run}/smolctl

    usage() {
      cat <<EOF
    Usage: smolctl <command> [options] <name> [args...]

    Machines are NixOS configurations importing smolvm-guest.nix, run with
    smolvm. Each machine name has its own SSH key, kept across recreate and
    rm, and forwarded into the machine through an agent holding only that key.
    Start them only through smolctl: plain smolvm would forward your own SSH
    agent and none of the machine's credentials. A machine's disk lasts until
    recreate or rm; keep anything else on a host mount (smolvm.volumes).

      up [--flake FLAKE[#CONFIG]] <name>
                    Start the machine, creating it first if needed from
                    FLAKE's nixosConfigurations.CONFIG. Without #CONFIG: the
                    configuration it was last built from, or the one named
                    <name>, or the flake's only one. An existing machine starts
                    from the build it was created with: recreate applies changes.
      down <name>   Stop the machine and its agent.
      exec [-u USER] [-i] <name> [command [args...]]
                    Run a command in the machine as USER (default: the
                    machine's smolvm.execUser), in a login shell. Without a
                    command, an interactive login shell. -i passes stdin
                    through when it isn't a terminal.
      recreate [--flake FLAKE[#CONFIG]] <name>
                    Rebuild the machine and replace it, deleting its disk. Its
                    key is kept.
      rm <name>     Delete the machine and its disk. Its key is kept, for the
                    next up.
      destroy [-f] <name>
                    rm, then delete its key and everything else smolctl
                    keeps for it. Asks first unless -f.
      ls            List machines, with their state and key fingerprint.
      pubkey <name> Print the machine's SSH public key, to register it.

    FLAKE defaults to the flake smolctl was built from:
      $default_flake
    or \$SMOLCTL_FLAKE, so \`--flake '#CONFIG'\` picks only the configuration.
    Both parts are remembered for recreate.
    State: $data
    EOF
    }

    die() {
      echo "smolctl: $*" >&2
      exit 1
    }

    dir() { echo "$data/$1"; }
    sock() { echo "$runtime/$1.sock"; }
    unit() { echo "smolctl-ssh-$1"; }

    state() {
      smolvm machine status --name "$1" --json 2>/dev/null | jq -r .state || echo missing
    }

    managed() { [ -L "$(dir "$1")/build" ]; }

    # Setting $2 (a jq path) from the build at $1.
    setting() { jq -r "$2" "$1/config.json"; }

    flake_of() {
      if [ -n "$opt_flake" ]; then
        echo "$opt_flake"
      elif [ -f "$(dir "$1")/flake" ]; then
        cat "$(dir "$1")/flake"
      else
        echo "''${SMOLCTL_FLAKE:-$default_flake}"
      fi
    }

    guests() {
      # The single-quoted $ is Nix's, not the shell's.
      # shellcheck disable=SC2016
      nix eval --json "$1#nixosConfigurations" \
        --apply 'cs: builtins.filter (n: cs.''${n}.options ? smolvm) (builtins.attrNames cs)' |
        jq -r '.[]'
    }

    # The nixosConfiguration machine $1 is built from (see usage).
    config_of() {
      local name=$1 flake=$2 all
      if [ -n "$opt_config" ]; then
        echo "$opt_config"
        return
      fi
      if [ -f "$(dir "$name")/config" ]; then
        cat "$(dir "$name")/config"
        return
      fi
      all=$(guests "$flake")
      if grep -qxF "$name" <<<"$all"; then
        echo "$name"
      elif [ "$(grep -c . <<<"$all")" -eq 1 ]; then
        echo "$all"
      else
        die "name a configuration with --flake '$flake#CONFIG'; it has: $(paste -sd ' ' <<<"$all")"
      fi
    }

    have_systemd() {
      [ "$(uname)" = Linux ] && systemctl --user show-environment >/dev/null 2>&1
    }

    stop_agent() {
      local d
      d=$(dir "$1")
      if have_systemd; then
        systemctl --user stop "$(unit "$1")" 2>/dev/null || true
      fi
      if [ -f "$d/agent.pid" ]; then
        kill "$(cat "$d/agent.pid")" 2>/dev/null || true
        rm -f "$d/agent.pid"
      fi
      rm -f "$(sock "$1")"
    }

    # Make sure machine $1's agent is up with its key. Supervised by a
    # transient user unit where there's a systemd user manager, else a plain
    # background ssh-agent. Neither outlives a reboot; nothing needs to,
    # since a machine is only started through here.
    ensure_agent() {
      local name=$1 d s rc=0
      d=$(dir "$name")
      s=$(sock "$name")
      SSH_AUTH_SOCK=$s ssh-add -l >/dev/null 2>&1 || rc=$?
      if [ "$rc" -eq 2 ]; then
        stop_agent "$name"
        mkdir -p "$runtime"
        chmod 700 "$runtime"
        if have_systemd; then
          systemd-run --user --quiet --collect --unit "$(unit "$name")" \
            "$(command -v ssh-agent)" -D -a "$s"
        else
          ssh-agent -a "$s" | grep -o 'SSH_AGENT_PID=[0-9]*' | cut -d= -f2 >"$d/agent.pid"
        fi
        for _ in $(seq 50); do
          [ -S "$s" ] && break
          sleep 0.1
        done
        [ -S "$s" ] || die "$name's SSH agent didn't start ($s)"
      fi
      SSH_AUTH_SOCK=$s ssh-add -q "$d/id_ed25519"
    }

    ensure_key() {
      local name=$1 d
      d=$(dir "$name")
      [ -f "$d/id_ed25519" ] && return
      ssh-keygen -q -t ed25519 -N "" -C "smolctl-$name@$(uname -n)" -f "$d/id_ed25519"
      echo "New SSH key for $name; register it where the machine needs access:" >&2
      cat "$d/id_ed25519.pub" >&2
    }

    # Start machine $1 from its build at $2.
    start() {
      local name=$1 build=$2 var file prefix
      if [ "$(setting "$build" .sshAgent)" = true ]; then
        ensure_key "$name"
        ensure_agent "$name"
      fi
      [ "$(state "$name")" != running ] || return 0
      (
        # smolvm forwards the agent at $SSH_AUTH_SOCK, and reads credentials
        # from these variables, when the machine starts; they stay in the
        # host process.
        if [ "$(setting "$build" .sshAgent)" = true ]; then
          SSH_AUTH_SOCK=$(sock "$name")
          export SSH_AUTH_SOCK
        fi
        while IFS=$'\t' read -r var file prefix; do
          file=''${file/#\~/$HOME}
          [ -r "$file" ] || die "no token at $file (a credential of $name)"
          export "$var=$prefix$(tr -d '\r\n' <"$file")"
        done < <(jq -r '.credentials | to_entries[] | [.value.variable, .value.tokenFile, .value.prefix] | @tsv' "$build/config.json")
        smolvm machine start --name "$name"
      )
      wait_booted "$name" "$build"
    }

    # smolvm reports a machine running once its VM is up, before NixOS has
    # activated (no /run/current-system yet): wait for systemd to finish
    # starting, so a command run right after up finds the system.
    wait_booted() {
      local name=$1 shell s
      shell=$(setting "$2" .shell)
      for _ in $(seq 120); do
        s=$(smolvm machine exec --name "$name" --user root -- "$shell" -c \
          '[ -x /run/current-system/sw/bin/systemctl ] && /run/current-system/sw/bin/systemctl is-system-running' \
          2>/dev/null || true)
        case $s in
          running) return 0 ;;
          degraded)
            echo "smolctl: $name booted with failed units (smolctl exec -u root $name systemctl --failed)" >&2
            return 0
            ;;
        esac
        sleep 0.5
      done
      die "$name didn't finish booting within a minute"
    }

    # Build machine $1 into $dir/build.new, create it from that and start
    # it; the link only replaces $dir/build once that worked.
    build_create_start() {
      local name=$1 d flake config
      d=$(dir "$name")
      flake=$(flake_of "$name")
      config=$(config_of "$name" "$flake")
      # Globals: the EXIT trap runs after this function's locals are gone.
      # A first build that fails leaves no directory behind.
      new="$d/build.new" newdir=$d
      mkdir -p "$d"
      rm -f "$new"
      trap 'rm -f "$new"; rmdir "$newdir" 2>/dev/null || true' EXIT
      nix build --out-link "$new" \
        "$flake#nixosConfigurations.\"$config\".config.system.build.smolctl"
      if [ "$(state "$name")" != missing ]; then
        stop_agent "$name"
        smolvm machine delete --name "$name" -f
      fi
      smolvm machine create --name "$name" -s "$new/smolfile" --label smolctl=1
      echo "$config" >"$d/config"
      [ -z "$opt_flake" ] || echo "$opt_flake" >"$d/flake"
      mv -T "$new" "$d/build"
      trap - EXIT
      start "$name" "$d/build"
    }

    need_managed() {
      managed "$1" || die "$1 isn't a smolctl machine (see smolctl ls)"
    }

    cmd=''${1:-help}
    [ $# -gt 0 ] && shift
    opt_flake="" opt_config="" opt_user="" opt_stdin="" opt_force=""
    while [ $# -gt 0 ]; do
      case $1 in
        --flake)
          # FLAKE[#CONFIG], as nixos-rebuild takes it. Either part may be
          # empty, leaving it to its default.
          opt_flake=''${2%%#*}
          [[ $2 != *#* ]] || opt_config=''${2#*#}
          [[ -n $opt_flake$opt_config ]] || die "--flake needs FLAKE, #CONFIG or both"
          shift 2
          ;;
        -u) opt_user=$2; shift 2 ;;
        -i) opt_stdin=1; shift ;;
        -f) opt_force=1; shift ;;
        -h | --help) usage; exit 0 ;;
        -*) die "unknown option $1" ;;
        *) break ;;
      esac
    done
    name=''${1:-}
    [ $# -gt 0 ] && shift
    [ "''${1:-}" != -- ] || shift
    case $cmd in
      ls | help | -h | --help) ;;
      *)
        [ -n "$name" ] || die "$cmd needs a machine name"
        [[ $name =~ ^[a-z0-9][a-z0-9-]{0,39}$ ]] ||
          die "machine names are lowercase letters, digits and -"
        ;;
    esac
    [ "$cmd" = exec ] || [ $# -eq 0 ] || die "unexpected arguments: $*"

    case $cmd in
      up)
        if managed "$name"; then
          [ -z "$opt_config$opt_flake" ] ||
            die "$name already exists; recreate applies --flake"
          if [ "$(state "$name")" = missing ]; then
            smolvm machine create --name "$name" -s "$(dir "$name")/build/smolfile" --label smolctl=1
          fi
          start "$name" "$(dir "$name")/build"
        elif [ "$(state "$name")" != missing ]; then
          die "a machine named $name exists but isn't smolctl's; \`smolctl recreate $name\` replaces it (its disk is lost)"
        else
          build_create_start "$name"
        fi
        ;;
      down)
        need_managed "$name"
        [ "$(state "$name")" != running ] || smolvm machine stop --name "$name"
        stop_agent "$name"
        ;;
      exec)
        need_managed "$name"
        build=$(dir "$name")/build
        [ "$(state "$name")" = running ] || die "$name isn't running (smolctl up $name)"
        # Repairs the agent if it died; smolvm reconnects per connection.
        [ "$(setting "$build" .sshAgent)" != true ] || ensure_agent "$name"
        user=''${opt_user:-$(setting "$build" .execUser)}
        home=/home/$user
        [ "$user" != root ] || home=/root
        shell=$(setting "$build" .shell)
        # exec sets none of these, and NixOS's profile builds PATH from $USER
        # (/etc/profiles/per-user/$USER, home-manager's packages).
        args=(--name "$name" --user "$user" -w "$home"
          -e "USER=$user" -e "LOGNAME=$user" -e "HOME=$home")
        if [ -t 0 ] && [ -t 1 ]; then
          args+=(-it)
        elif [ -n "$opt_stdin" ]; then
          args+=(-i)
        elif [ $# -eq 0 ]; then
          die "no command, and no terminal for a shell"
        fi
        if [ $# -eq 0 ]; then
          exec smolvm machine exec "''${args[@]}" -- "$shell" -l
        fi
        # The single-quoted $@ is the login shell's, not this one's.
        # shellcheck disable=SC2016
        exec smolvm machine exec "''${args[@]}" -- "$shell" -lc 'exec "$@"' smolctl "$@"
        ;;
      recreate)
        build_create_start "$name"
        ;;
      rm)
        stop_agent "$name"
        [ "$(state "$name")" = missing ] || smolvm machine delete --name "$name" -f
        rm -f "$(dir "$name")/build"
        ;;
      destroy)
        [ -d "$(dir "$name")" ] || [ "$(state "$name")" != missing ] || die "no machine named $name"
        if [ -z "$opt_force" ]; then
          [ -t 0 ] || die "destroy deletes $name's SSH key; pass -f to confirm"
          read -rp "Delete $name, its disk and its SSH key? [y/N] " answer
          [ "$answer" = y ] || [ "$answer" = Y ] || exit 1
        fi
        stop_agent "$name"
        [ "$(state "$name")" = missing ] || smolvm machine delete --name "$name" -f
        rm -rf "$(dir "$name")"
        ;;
      ls)
        printf '%-20s %-16s %-9s %s\n' NAME CONFIG MACHINE KEY
        [ -d "$data" ] || exit 0
        for d in "$data"/*/; do
          [ -d "$d" ] || continue
          name=$(basename "$d")
          config=$(cat "$d/config" 2>/dev/null || echo -)
          key=-
          [ ! -f "$d/id_ed25519.pub" ] || key=$(ssh-keygen -lf "$d/id_ed25519.pub" | cut -d' ' -f2)
          printf '%-20s %-16s %-9s %s\n' "$name" "$config" "$(state "$name")" "$key"
        done
        ;;
      pubkey)
        [ -f "$(dir "$name")/id_ed25519.pub" ] || die "$name has no key yet (it's made at the first up)"
        cat "$(dir "$name")/id_ed25519.pub"
        ;;
      help | -h | --help) usage ;;
      *)
        usage >&2
        exit 1
        ;;
    esac
  '';
  meta = {
    description = "Run NixOS smolvm machines, each with its own SSH key";
    platforms = lib.platforms.unix;
  };
}
