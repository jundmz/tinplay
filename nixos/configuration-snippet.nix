# Workstation foundation for this project.
# Import into your NixOS configuration.nix:
#
#   imports = [ ./nixos/configuration-snippet.nix ];
#
# then: sudo nixos-rebuild switch
{ ... }:
{
  # kind's container runtime
  virtualisation.docker.enable = true;

  # Lets dynamically-linked provider binaries (OpenTofu/Terraform plugins,
  # downloaded prebuilt ELF) run on NixOS.
  programs.nix-ld.enable = true;

  # Kubernetes / kind watch a lot of files; the defaults are too low.
  boot.kernel.sysctl = {
    "fs.inotify.max_user_watches" = 524288;
    "fs.inotify.max_user_instances" = 512;
  };

  # Add your login user to the docker group (and libvirtd for the VM stretch).
  # users.users.YOURNAME.extraGroups = [ "docker" "libvirtd" ];

  # --- Stretch: on-prem VM track (libvirt) ---
  # virtualisation.libvirtd.enable = true;
  # programs.virt-manager.enable = true;
}
