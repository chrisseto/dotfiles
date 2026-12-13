{ pkgs
, inputs
, ...
}:
let
  llm-agents = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system};
in
{

  home.packages = [
    pkgs.jq
    llm-agents.claude-code
  ];

  links.home = {
    ".claude/CLAUDE.md" = ./CLAUDE.md;
    ".claude/settings.json" = ./settings.json;
    # Hooks and skills have individual entries linked so home-manager doesn't
    # clobber anything that was installed by claude.
    ".claude/skills" = { source = ./skills; expand = 1; };
    ".claude/hooks" = { source = ./hooks; expand = 1; };
  };
}
