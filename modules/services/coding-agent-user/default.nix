{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.coding-agent-user;

  # Wrapper script placed on the system PATH
  agent-run = pkgs.writeShellApplication {
    name = "agent-run";
    runtimeInputs = with pkgs; [
      coreutils
      systemd
      acl
    ];
   text = ''
      set -euo pipefail

      if [[ $# -lt 1 ]]; then
        echo "Usage: agent-run <repo-path> [command [args...]]" >&2
        echo "Example: agent-run . pi" >&2
        exit 1
      fi

      repo="$(realpath "$1")"
      shift

      if [[ ! -d "$repo" ]]; then
        echo "Error: '$repo' is not a directory." >&2
        exit 1
      fi

      # Default to an interactive shell if no command is passed
      if [[ $# -eq 0 ]]; then
        set -- "${pkgs.bashInteractive}/bin/bash"
      fi

      # Grant the agent user rwX ACL access to the target repo if owned by the caller
      if [[ -O "$repo" ]]; then
        setfacl -R -m "u:${cfg.agentUser}:rwX,d:u:${cfg.agentUser}:rwX" "$repo"
      fi

      # 1. Start with /run/wrappers/bin so rootless Podman's setuid newuidmap/newgidmap come first
      resolved_path="/run/wrappers/bin"

      # 2. Inject the sandbox user's exclusive profile (keeps agent binaries off human PATHs)
      agent_profile="/etc/profiles/per-user/${cfg.agentUser}/bin"
      if [[ -d "$agent_profile" ]]; then
        resolved_path+=":"$(realpath "$agent_profile")
      fi

      # 3. Resolve symlinks in caller's current PATH (Home Manager, nix develop, system packages)
      #    directly to /nix/store paths so they remain reachable under ProtectHome=tmpfs
      IFS=':' read -ra path_entries <<< "''${PATH:-}"
      for dir in "''${path_entries[@]}"; do
        if [[ -d "$dir" ]]; then
          resolved_path+=":"$(realpath "$dir")
        fi
      done

      # 4. Resolve the command against resolved_path (which includes /etc/profiles/per-user/ai-agent/bin)
      # so systemd-run receives an absolute /nix/store/... path rather than searching caller's PATH
      cmd="$1"
      shift
      resolved_cmd="$(PATH="$resolved_path" command -v "$cmd")" || {
        echo "Error: executable '$cmd' not found in sandbox PATH." >&2
        exit 1
      }

      agent_uid="$(id -u "${cfg.agentUser}")"

      sudo systemd-run \
        --pty \
        --wait \
        --collect \
        --uid="${cfg.agentUser}" \
        --gid="${cfg.agentGroup}" \
        --working-directory="$repo" \
        --setenv=HOME="${cfg.homeDir}" \
        --setenv=XDG_RUNTIME_DIR="/run/user/''${agent_uid}" \
        --setenv=PATH="$resolved_path" \
        --setenv=GIT_CONFIG_COUNT=1 \
        --setenv=GIT_CONFIG_KEY_0="safe.directory" \
        --setenv=GIT_CONFIG_VALUE_0="$repo" \
        -p Delegate=yes \
        -p ProtectSystem=strict \
        -p ProtectHome=tmpfs \
        -p BindPaths="$repo ${cfg.homeDir} /run/user/''${agent_uid}" \
        -p BindReadOnlyPaths="/nix/store /run/wrappers" \
        -p PrivateTmp=yes \
        -p ProtectKernelTunables=yes \
        -p ProtectKernelModules=yes \
        "$resolved_cmd" "$@"
    '';
  };
in
{
  options.services.coding-agent-user = {
    enable = lib.mkEnableOption "Sandboxed system user and runner for AI coding agents";

    allowedUsers = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      description = "List of human users allowed to invoke the sandboxed coding agent.";
      example = [ "your-username" ];
    };

    agentPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      description = ''
        Packages installed exclusively into the sandboxed agent user's profile
        (/etc/profiles/per-user/<agentUser>/bin) and injected into PATH inside
        agent-run, keeping them off human users' default PATHs.
      '';
      example = lib.literalExpression "[ pkgs.pi-coding-agent ]";
    };

    agentUser = lib.mkOption {
      type = lib.types.str;
      default = "ai-agent";
      description = "Name of the sandboxed system user.";
    };

    agentGroup = lib.mkOption {
      type = lib.types.str;
      default = "ai-agent";
      description = "Primary group of the sandboxed system user.";
    };

    extraGroups = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Extra groups for the sandboxed system user (if you put wheel or docker in here you deserve to get owned).";
      example = lib.literalExpression "[ \"ai-gateway-access\", \"source-code-directory-access\" ]";
    };

    homeDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/ai-agent";
      description = "Isolated home directory for the agent's caches, auth tokens, and state.";
    };

    homeManagerModules = lib.mkOption {
      type = lib.types.listOf lib.types.deferredModule;
      default = [ ];
      description = "Home Manager modules applied to the sandboxed agent user.";
    };

    enablePodman = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Configure subuid/subgid ranges and lingering for rootless Podman.";
    };
  };

  config = lib.mkIf cfg.enable {
    # 1. Create the dedicated group and non-login system user
    users.groups.${cfg.agentGroup} = { };

    users.users.${cfg.agentUser} = {
      isSystemUser = true;
      group = cfg.agentGroup;
      extraGroups = cfg.extraGroups;
      description = "Sandboxed user for AI coding agents";
      home = cfg.homeDir;
      createHome = true;
      shell = pkgs.shadow; # /bin/nologin blocks interactive TTY/SSH logins

      # Packages available only in /etc/profiles/per-user/<agentUser>/bin
      packages = cfg.agentPackages;

      # Maintain /run/user/<uid> and cgroup delegation for rootless Podman
      linger = cfg.enablePodman;

      # Allocate subordinate UID/GID ranges (offset from standard 100000+ human ranges)
      subUidRanges = lib.mkIf cfg.enablePodman [
        {
          startUid = 200000;
          count = 65536;
        }
      ];
      subGidRanges = lib.mkIf cfg.enablePodman [
        {
          startGid = 200000;
          count = 65536;
        }
      ];
    };
    home-manager.users.${cfg.agentUser} = {
      imports = cfg.homeManagerModules;
      home = {
        username = cfg.agentUser;
        # Required because isSystemUser puts home at /var/lib/ai-agent instead of /home/ai-agent
        homeDirectory = cfg.homeDir;
        stateVersion = config.system.stateVersion;
      };
    };

    # Ensure Podman and setuid newuidmap/newgidmap wrappers exist when enabled
    virtualisation.podman.enable = lib.mkIf cfg.enablePodman (lib.mkDefault true);

    # 2. Explicitly block SSH login even if authorized_keys were ever created
    services.openssh.settings.DenyUsers = [ cfg.agentUser ];

    # 3. Restrict execution strictly to allowedUsers
    security.sudo.extraRules = [
      {
        users = cfg.allowedUsers;
        commands = [
          {
            command = "${pkgs.systemd}/bin/systemd-run";
            options = [ "NOPASSWD" ];
          }
        ];
      }
    ];

    # 4. Install only the wrapper script and acl utilities globally
    environment.systemPackages = [
      agent-run
      pkgs.acl
    ];
  };
}
