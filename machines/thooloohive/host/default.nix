# Edit this configuration file to define what should be installed on
# your system. Help is available in the configuration.nix(5) man page, on
# https://search.nixos.org/options and in the NixOS manual (`nixos-help`).

{
  config,
  pkgs,
  lib,
  modules,
  secrets,
  ...
}:

{
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    "${modules}/common/host"
    "${modules}/common-desktop-nixos/host"
    "${modules}/services/openssh"
    "${modules}/services/coding-agent-user"
    "${modules}/services/openrouter-proxy"
  ];

  age.identityPaths = [ "/root/age_host_key.txt" ];
  age.secrets.thoolooexpress-login-hashed-password-2.file = "${secrets}/thoolooexpress-login-hashed-password-2.age";
  users.users.thoolooexpress.hashedPasswordFile =
    config.age.secrets.thoolooexpress-login-hashed-password-2.path;

  # Set up Podman (I only use rootless)
  virtualisation.containers.enable = true;
  virtualisation.podman = {
    enable = true;
    dockerCompat = true;
    defaultNetwork.settings.dns_enabled = true;
  };

  # Use the systemd-boot EFI boot loader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Use latest kernel.
  boot.kernelPackages = pkgs.linuxPackages_latest;

  boot.initrd.luks.devices."luks-2153a30b-6668-46d4-99a1-4050a940fb74".device =
    "/dev/disk/by-uuid/2153a30b-6668-46d4-99a1-4050a940fb74";
  networking.hostName = "thooloohive"; # Define your hostname.

  # Enable networking
  networking.networkmanager.enable = true;

  # Resolve .local domains with mDNS
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    nssmdns6 = true;
  };

  # Set your time zone.
  time.timeZone = "America/New_York";

  # Select internationalisation properties.
  i18n.defaultLocale = "en_US.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_US.UTF-8";
    LC_IDENTIFICATION = "en_US.UTF-8";
    LC_MEASUREMENT = "en_US.UTF-8";
    LC_MONETARY = "en_US.UTF-8"; # Set up a Caddy proxy to broker access to OpenRouter
    LC_NAME = "en_US.UTF-8";
    LC_NUMERIC = "en_US.UTF-8";
    LC_PAPER = "en_US.UTF-8";
    LC_TELEPHONE = "en_US.UTF-8";
    LC_TIME = "en_US.UTF-8";
  };

  # Enable the X11 windowing system.
  # You can disable this if you're only using the Wayland session.
  services.xserver.enable = true;

  # Enable the KDE Plasma Desktop Environment.
  services.displayManager.sddm.enable = true;
  services.desktopManager.plasma6.enable = true;

  # Configure keymap in X11
  services.xserver.xkb = {
    layout = "us";
    variant = "dvorak";
  };

  # Configure console keymap
  console.keyMap = "dvorak";

  # Enable CUPS to print documents.
  services.printing.enable = true;

  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    # If you want to use JACK applications, uncomment this
    # jack.enable = true;

    wireplumber.extraConfig."99-disable-suspend" = {
      "monitor.alsa.rules" = [
        {
          matches = [
            {
              "node.name" = "~alsa_input.*";
            }
            {
              "node.name" = "~alsa_output.*";
            }
          ];
          actions = {
            update-props = {
              "session.suspend-timeout-seconds" = 0;
            };
          };
        }
      ];
    };
  };

  # Install firefox.
  programs.firefox.enable = true;

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true;
    dedicatedServer.openFirewall = true;
    extraCompatPackages = [
      pkgs.proton-ge-bin
    ];
  };
  programs.gamemode.enable = true;

  # Create a separate user for my coding agents because I'm not a careless
  # idiot, just a tasteless asshole.
  services.coding-agent-user = {
    enable = true;
    allowedUsers = [ "thoolooexpress" ];
    agentPackages = [ pkgs.llm-agents.pi ];
    extraGroups = [ "openrouter-proxy" ];
    homeManagerModules = [
      {
        programs.pi-coding-agent = {
          enable = true;
          package = pkgs.llm-agents.pi;
        };
      }
      "${modules}/services/openrouter-proxy/pi-extension"
      "${modules}/programs/pi-coding-agent"
    ];
  };

  # Set up a Caddy proxy to broker access to OpenRouter
  age.secrets.thooloohive-openrouter-key.file = "${secrets}/thooloohive-openrouter-key.age";
  services.openrouter-proxy = {
    enable = true;
    tokenFile = config.age.secrets.thooloohive-openrouter-key.path;
  };

  system.stateVersion = "26.11"; # Did you read the comment?
}
