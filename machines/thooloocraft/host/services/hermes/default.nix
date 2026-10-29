{
  config,
  pkgs,
  lib,
  secrets,
  ...
}:

let
  # Pin a static UID so DOCKER_HOST can reference /run/user/<uid>/podman/podman.sock cleanly
  hermesUid = 985;
in
{
  # Ensure the user-level podman.socket is installed for lingered users
  systemd.user.sockets.podman.wantedBy = [ "sockets.target" ];

  users.groups.hermes.gid = hermesUid;
  users.users.hermes = {
    isSystemUser = true;
    uid = hermesUid;
    group = "hermes";
    home = "/var/lib/hermes";
    createHome = true;

    # Keep user-manager running at boot for rootless podman.socket + hermes cron
    linger = true;

    # Required for rootless Podman user namespaces (65,536 subordinate IDs)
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
  services.hermes-agent = {
    enable = true;
    container.enable = false;
    addToSystemPackages = true;

    # Point Hermes's docker CLI strictly at its own unprivileged Podman socket
    environment = {
      DOCKER_HOST = "unix:///run/user/${toString hermesUid}/podman/podman.sock";
    };
    environmentFiles = [ config.age.secrets.thooloocraft-hermes-env.path ];

    settings = {
      model.default = "z-ai/glm-5.3-flash";
      terminal = {
        backend = "docker";
        docker_image = "ubuntu:24.04";
        docker_volumes = [
          "/var/lib/hermes/workspace:/workspace"
        ];
        docker_mount_cwd_to_workspace = false;
        docker_persist_across_processes = true;
        docker_orphan_reaper = true;
        # Lock down sandbox container capabilities & network egress
        docker_extra_args = [
          "--cap-drop=ALL"
          "--security-opt=no-new-privileges"
          "--network=none"
        ];
      };
    };
  };

  # Belt-and-suspenders: isolate the native Hermes Python harness itself on the host
  systemd.services.hermes-agent = {
    path = [ pkgs.podman ];
    after = [ "user@${toString hermesUid}.service" ];
    wants = [ "user@${toString hermesUid}.service" ];
    serviceConfig = {
      ProtectSystem = "strict";
      ProtectHome = lib.mkForce true;
      PrivateTmp = true;
      NoNewPrivileges = true;
      ReadWritePaths = [
        "/var/lib/hermes"
        "/run/user/${toString hermesUid}/podman"
      ];
      # Explicitly hide sensitive host mounts (adjust paths to match thooloocraft)
      InaccessiblePaths = [
        "/home"
        "/mnt/data"
      ];
    };
  };
}
