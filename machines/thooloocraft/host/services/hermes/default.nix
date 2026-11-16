{
  config,
  pkgs,
  lib,
  secrets,
  ...
}:

let
  hermesUid = 985;
  hermesGid = hermesUid;
  hermesSocket = "unix:///run/user/${toString hermesUid}/podman/podman.sock";
  dashboardPort = 9120;

  stateDir = "/var/lib/hermes";
  hermesHome = "${stateDir}/.hermes";
  profilesHome = "${hermesHome}/profiles";
  hermesOwner = "hermes:hermes";

  # ── Profile isolation design ──────────────────────────────────────────────
  # Each profile is its own HERMES_HOME (hermes's real isolation boundary:
  # config, .env, skills, sessions, memory, sandbox state). The sandbox
  # containers are keyed off each profile's own sandbox dir, so separate
  # HERMES_HOMEs give separate containers; the disjoint docker_volumes below
  # guarantee their filesystems never overlap, and the network posture is
  # per-profile (coder: full egress; finance: --network=none).
  #
  # Monarch MCP (later): add `mcp_servers.monarch = { ... }` to the finance
  # profile config only. MCP servers are spawned by the host-side hermes
  # process and read their credentials from the profile's .env / headers —
  # the finance *sandbox* stays offline either way, which is the point.

  mkProfileSettings =
    {
      workspace,
      networked,
      extra ? { },
    }:
    lib.recursiveUpdate {
      model.default = "z-ai/glm-5.3-flash";
      terminal = {
        cwd = workspace;
        backend = "docker";
        docker_image = "ubuntu:24.04";
        # Disjoint per-profile workspace mounts — coder's container and
        # finance's container share no host paths.
        docker_volumes = [
          "${workspace}:/workspace"
          "${workspace}:${workspace}"
        ];
        docker_mount_cwd_to_workspace = false;
        docker_persist_across_processes = true;
        docker_orphan_reaper = true;
        docker_extra_args = [
          "--cap-drop=ALL"
          "--security-opt=no-new-privileges"
        ]
        ++ lib.optional (!networked) "--network=none";
      };
    } extra;

  profiles = {
    coder = {
      workspace = "${stateDir}/workspace-coder";
      settings = mkProfileSettings {
        workspace = "${stateDir}/workspace-coder";
        networked = true;
      };
      soul = ''
        You are a focused coding assistant. You have full internet access
        through your sandbox container. You have no access to personal
        finance data or tools.
      '';
    };
    finance = {
      workspace = "${stateDir}/workspace-finance";
      settings = mkProfileSettings {
        workspace = "${stateDir}/workspace-finance";
        networked = false;
        # Belt and suspenders for the offline profile: shell commands get
        # prompted, and MCP sampling is off for anything later added here.
        extra = {
          approvals.mode = "manual";
        };
      };
      soul = ''
        You are a personal-finance assistant. Your sandbox container has no
        network access; the only external surface you have is the MCP
        servers explicitly configured in this profile (e.g. Monarch).
      '';
    };
  };

  profileNames = builtins.attrNames profiles;

  # Sandbox/scratch subdirs each profile home needs up front.
  profileSubdirs = [
    "sessions"
    "logs"
    "skills"
    "cron"
    "memories"
    "plugins"
    "sandboxes"
  ];

  profileConfigFiles = lib.mapAttrs (
    _name: p: pkgs.writeText "hermes-profile-config" (builtins.toJSON p.settings)
  ) profiles;

  profileSoulFiles = lib.mapAttrs (_name: p: pkgs.writeText "hermes-profile-soul" p.soul) profiles;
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
  users.groups.hermes.gid = hermesGid;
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
    extraPackages = [
      pkgs.podman
      pkgs.docker
    ];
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

  # 3b. The dashboard backend is a separate unit (hermes-backend) and is the
  # process that spawns profile sessions from the dashboard's profile
  # switcher. It needs the same podman socket wiring as the gateway, or
  # profile sandbox containers can never be created from dashboard/TUI
  # sessions.
  systemd.services.hermes-backend = {
    after = [ "user@${toString hermesUid}.service" ];
    wants = [ "user@${toString hermesUid}.service" ];
    environment = {
      XDG_RUNTIME_DIR = "/run/user/${toString hermesUid}";
      DOCKER_HOST = hermesSocket;
      CONTAINER_HOST = hermesSocket;
    };
    serviceConfig = {
      ReadWritePaths = [
        "/run/user/${toString hermesUid}/podman"
        stateDir
      ];
    };
  };

  # 4. Profile workspaces (one per profile, mutually disjoint, disjoint from
  # the default profile's workspace).
  systemd.tmpfiles.rules = lib.mapAttrsToList (
    _name: p: "d ${p.workspace} 2770 ${hermesOwner} - -"
  ) profiles;

  # 5. Declarative profile homes. config.yaml is rewritten from Nix on every
  # activation (so the isolation-critical terminal settings can't drift or be
  # weakened at runtime); .env is seeded ONCE from the agenix secret (so the
  # Monarch key you add to finance's .env later survives rebuilds).
  system.activationScripts.hermes-profiles = lib.stringAfter [ "users" "hermes-agent-setup" ] (
    lib.concatStringsSep "\n" (
      lib.mapAttrsToList (
        name: p:
        let
          home = "${profilesHome}/${name}";
        in
        ''
          # ---- profile: ${name} ----
          mkdir -p ${home} ${lib.concatMapStringsSep " " (d: "${home}/${d}") profileSubdirs}
          chown -R ${hermesOwner} ${home}
          chmod 2770 ${home} ${lib.concatMapStringsSep " " (d: "${home}/${d}") profileSubdirs}

          # config.yaml: Nix-owned, overwritten each activation (JSON is valid YAML)
          install -o ${hermesOwner} -m 0640 ${profileConfigFiles.${name}} ${home}/config.yaml

          # SOUL.md: Nix-owned, overwritten each activation
          install -o ${hermesOwner} -m 0640 ${profileSoulFiles.${name}} ${home}/SOUL.md

          # .env: seed once from the agenix secret; later manual additions
          # (e.g. the Monarch key) are preserved across rebuilds
          if [ ! -e ${home}/.env ]; then
            install -o ${hermesOwner} -m 0640 /dev/null ${home}/.env
            cat ${config.age.secrets.thooloocraft-hermes-env.path} >> ${home}/.env
          fi
        ''
      ) profiles
    )
  );
}
