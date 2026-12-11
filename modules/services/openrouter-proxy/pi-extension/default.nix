{
  config,
  lib,
  options,
  ...
}:
{
  config = lib.mkIf (options.programs ? pi-coding-agent && config.programs.pi-coding-agent.enable) {
    home.file =  {
        "${config.programs.pi-coding-agent.configDir}/extensions/openrouter-unix.ts".source = ./openrouter-unix.ts;
      };
    programs.pi-coding-agent.settings = {
      extensions = [
        "extensions/openrouter-unix.ts"
      ];
    };
  };
}
