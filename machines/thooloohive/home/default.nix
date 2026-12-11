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

  # Set up podman user socket for tools that are made to work with Docker
  systemd.user.sockets.podman = {
    Unit.Description = "Podman API Socket";
    Socket = {
      ListenStream = "%t/podman/podman.sock";
      SocketMode = "0660";
    };
    Install.WantedBy = [ "sockets.target" ];
  };
  home.sessionVariables = {
    DOCKER_HOST = "unix://\${XDG_RUNTIME_DIR}/podman/podman.sock";
  };
}
