{
  config,
  pkgs,
  lib,
  secrets,
  ...
}:

let
  hermesUid = 985;
  hermesSocket = "unix:///run/user/${toString hermesUid}/podman/podman.sock";
  dashboardPort = 9120;
in
{
  # 1. Rootless Podman user service for uid 985 (needed because thooloocraft uses rootful Podman + runsc elsewhere)
  systemd.user.services.podman = {
    enable = true;
    description = "Podman API Service";
    wantedBy = [ "default.target" ];
    path = [
      "/run/wrappers"
      pkgs.podman
      pkgs.fuse-overlayfs
    ];
  };

  # Extend upstream's auto-created `hermes` user with a fixed UID, linger, and subUID/subGID ranges
  users.groups.hermes.gid = hermesUid;
  users.users.hermes = {
    uid = hermesUid;
    linger = true;
    subUidRanges = [
      {
        startUid = 200000;
        count = 65536;
      }
    ];
    subGidRanges = [
      {
        startGid = 200000;
        count = 65536;
      }
    ];
  };

  age.secrets.thooloocraft-hermes-env.file = "${secrets}/thooloocraft-hermes-env.age";
  networking.firewall.allowedTCPPorts = [ dashboardPort ];

  # 2. Upstream Hermes NixOS module handles user/dirs, config.yaml, PATH, and the dashboard service
  services.hermes-agent = {
    enable = true;
    container.enable = false;
    addToSystemPackages = true;
    workingDirectory = "/var/lib/hermes/workspace";
    extraPackages = [ pkgs.podman ];
    environmentFiles = [ config.age.secrets.thooloocraft-hermes-env.path ];

    # Native upstream option: runs the dashboard backend instead of needing a custom unit
    backend = {
      mode = "dashboard";
      host = "0.0.0.0";
      port = dashboardPort;
    };

    settings = {
      model.default = "z-ai/glm-5.3-flash";
      terminal = {
        backend = "docker";
        docker_image = "ubuntu:24.04";
        docker_volumes = [
          "/var/lib/hermes/workspace:/workspace"
          "/var/lib/hermes/workspace:/var/lib/hermes/workspace"
        ];
        docker_mount_cwd_to_workspace = false;
        docker_persist_across_processes = true;
        docker_orphan_reaper = true;
        docker_extra_args = [
          "--cap-drop=ALL"
          "--security-opt=no-new-privileges"
          "--network=none"
        ];
      };
    };
  };

  # 3. Only the two things upstream can't know: your rootless socket path and your sensitive host paths
  systemd.services.hermes-agent = {
    after = [ "user@${toString hermesUid}.service" ];
    wants = [ "user@${toString hermesUid}.service" ];
    environment = {
      XDG_RUNTIME_DIR = "/run/user/${toString hermesUid}";
      DOCKER_HOST = hermesSocket;
      CONTAINER_HOST = hermesSocket;
    };
    serviceConfig = {
      ProtectHome = lib.mkForce true;
      ReadWritePaths = [ "/run/user/${toString hermesUid}/podman" ];
      InaccessiblePaths = [
        "/home"
        "/mnt/data"
      ];
    };
  };
}
