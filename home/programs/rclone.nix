{pkgs, ...}: {
  home.packages = with pkgs; [
    rclone
  ];

  # TODO Create directory ~/mnt/gdrive
  systemd.user.services."rclone_gdrive" = {
    Unit = {
      Description = "Remote FUSE filesystem for cloud storage";
      Wants = "network-online.target";
      After = "network-online.target";
    };
    Install = {
      WantedBy = ["default.target"];
    };
    Service = {
      Type = "notify";
      Restart = "on-failure";
      RestartSec = "10s";

      ExecStart = " \\
        ${pkgs.rclone}/bin/rclone mount \\
          --config=%h/.config/rclone/rclone.conf \\
          --vfs-cache-mode writes \\
          --vfs-cache-max-size 100M \\
          --log-file /tmp/rclone-gdrive.log \\
          gdrive: %h/mnt/gdrive
      ";
      # Not a template unit, so %i is empty; and `rclone -u` was never valid,
      # which left a stale FUSE mount behind on every restart.
      ExecStop = "/run/wrappers/bin/fusermount3 -u %h/mnt/gdrive";
    };
  };
}
