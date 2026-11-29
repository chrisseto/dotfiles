# jjc: non-interactive hunk-level pick/drop/fold for jj
# (https://tangled.org/akashina.tngl.sh/jjc). Used by the jj-vcs pi skill.
# Upstream has no tags; bump `rev` + `hash` from
#   nix flake prefetch --json git+https://tangled.org/akashina.tngl.sh/jjc
# then rebuild and update the jj outputHash if jjc moves to a new jj tag.
{ lib
, rustPlatform
, fetchgit
}:
rustPlatform.buildRustPackage rec {
  pname = "jjc";
  version = "0.1.0-unstable-2026-06-01";

  src = fetchgit {
    url = "https://tangled.org/akashina.tngl.sh/jjc";
    rev = "bb71fdcd704e8bf4ddfac9ac0e3a036cab441b2c";
    hash = "sha256-1ak6NCyjtQBipgCtHjhGZduu3tqyzS4vbdprj2UJ9/g=";
  };

  cargoLock = {
    lockFile = "${src}/Cargo.lock";
    # jj-cli, jj-lib and jj-lib-proc-macros come from one git checkout.
    outputHashes."jj-cli-0.41.0" = "sha256-id35e2kzyHyXCRy0aomkd1l0K7qzD0RnzdAzxKUGiso=";
  };

  # Tests need a jj repository on disk.
  doCheck = false;

  meta = {
    description = "Non-interactive hunk-level operations for Jujutsu (jj)";
    homepage = "https://tangled.org/akashina.tngl.sh/jjc";
    # Upstream declares no license, so meta.license is left unset.
    mainProgram = "jjc";
  };
}
