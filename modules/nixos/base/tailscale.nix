{
  # Mesh VPN based on WireGuard.
  # On macOS it's installed via Homebrew, see modules/darwin/apps.nix
  #
  # Usage: run `sudo tailscale up` once to log in.
  services.tailscale = {
    enable = true;
    openFirewall = true;
  };
}
