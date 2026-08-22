# Set up Photoprism as a systemd service running under Podman / runsc.
{ config, secrets,... }:
{
  age.secrets.thooloocraft-photoprism-default-admin-password.file = "${secrets}/thooloocraft-photoprism-default-admin-password.age";
  virtualisation.oci-containers.containers = {
    photoprism = {
      image = "docker.io/photoprism/photoprism@sha256:0f85369636ad99ca9a1c33f2d04df6c590802d16b7c33b4a1ea026b595be06d1";
      autoStart = true;
      extraOptions = [ "--runtime=runsc" ];
      ports = [
        "2342:2342"
      ];
      environment = {
        "PHOTOPRISM_UPLOAD_NSFW" = "true";
      };
      environmentFiles = [
        config.age.secrets.thooloocraft-photoprism-default-admin-password.path
      ];
      volumes = [
        # Originals go directly onto the RAID drives
        "/mnt/data/photoprism/originals:/photoprism/originals"
        # Config data goes onto SSD, for now just whack it into the default
        # volume storage.
        "photoprism-storage:/photoprism/storage"
        "/var/photoprism-import:/photoprism/import"
      ];
    };
  };
}
