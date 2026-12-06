{...}:
{
  # Enable the OpenSSH daemon.
  services.openssh.enable = true;
  services.openssh.settings = {
    AllowAgentForwarding = true;
    PasswordAuthentication = false;
    PermitRootLogin = "no";
    KbdInteractiveAuthentication = false;
  };
}