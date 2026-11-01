{ pkgs
, inputs
, ezModules
, ...
}:
let
  llm-agents = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system};
in
{

  imports = [
    ezModules.nvim
    ezModules.claude
  ];

  home.packages = [
    llm-agents.claude-code
  ];
}
