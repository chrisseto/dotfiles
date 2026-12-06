# Home of the `agent` user: pi and its configuration, nothing else from the
# workstation home modules.
{ ... }: {
  imports = [
    ../../home-modules/links
    ../../home-modules/pi
  ];

  home.stateVersion = "26.05";

  # The VM has no ~/.nixpkgs checkout to link into; ship store copies instead.
  links.mode = "store";
}
