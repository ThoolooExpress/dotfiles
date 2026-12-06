{
  pkgs,
  modules,
  config,
  ...
}:
{
  imports = [
    "${modules}/common-desktop-nixos/home"
    "${modules}/workflows/personal-development"

  ];
  home.username = "thoolooexpress";
  home.homeDirectory = "/home/thoolooexpress";
  home.stateVersion = "26.05";

  programs.jujutsu.settings.signing = {
    behavior = "drop";
    backend = "ssh";
  };

  services.ssh-agent.enable = true;

  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    settings."*" = {
      AddKeysToAgent = "yes";
    };
  };
}
