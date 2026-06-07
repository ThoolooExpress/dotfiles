# Configures a basic virt-manager setup.
# All users that are intended to use virt-manager still need to be added to the
# "libvirtd" group, and the command `virsh net-autostart default` must be run
# one time.
{ pkgs, ... }:
{
  virtualisation.libvirtd = {
    enable = true;
    qemu.vhostUserPackages = with pkgs; [ virtiofsd ];
  };
  programs.virt-manager = {
    enable = true;
  };

  networking.firewall.trustedInterfaces = [ "virbr0" ];
}
