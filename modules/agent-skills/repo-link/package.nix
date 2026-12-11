# agent-skill-groups — linker driven by AGENTS.md and recognized Cribl origins.
{
  writeShellApplication,
  jq,
  git,
  coreutils,
  findutils,
  gawk,
  gnused,
  gnugrep,
}:
writeShellApplication {
  name = "agent-skill-groups";
  runtimeInputs = [
    jq
    git
    coreutils
    findutils
    gawk
    gnused
    gnugrep
  ];
  text = builtins.readFile ./agent-skill-groups.sh;
}
