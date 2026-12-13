{
  inputs,
  withSystem,
  self,
  ...
}: let
  # Injected into both NixOS and HM module systems
  moduleArgs = {_module.args = {inherit inputs self;};};

  # Shared NixOS modules that every host gets
  nixosBase = [
    inputs.hm.nixosModules.home-manager
    inputs.agenix.nixosModules.default
    ../modules/common.nix
    ../modules/nix.nix
    moduleArgs
    {home-manager.backupFileExtension = "backup";}
  ];

  # Additional NixOS modules for workstation hosts
  nixosWorkstation = with inputs; [
    nix-gaming.nixosModules.pipewireLowLatency
    ../modules/workstation.nix
    ../modules/xserver.nix
    ../modules/greetd.nix
    ../modules/app-netns.nix
  ];

  # NixOS modules that declare agenix secrets (mail passwords, pclaude's API
  # key and Kagi session). Only hosts with a key in the secrets repo's
  # recipients get these; a host without them needs no key at all.
  nixosSecrets = [
    ../modules/mail.nix
    ../modules/pclaude.nix
  ];

  # Shared HM modules that every user gets
  hmBase = [
    ../home
    ../home/common.nix
    ../home/shell
    inputs.nix-index-db.homeModules.nix-index
  ];

  # Additional HM modules for workstation users
  hmWorkstation = [
    ../home/programs
    ../home/wayland
  ];

  # Additional HM modules for personal workstation users (not work machines)
  hmPersonal = [
    ../home/games.nix
    ../home/programs/rclone.nix
  ];

  # The mail stack: its passwords are the agenix secrets of ../modules/mail.nix
  hmMail = [
    ../home/mail
    "${inputs.secrets}/accounts.nix"
  ];

  # Build a NixOS system, injecting system-specific self'/inputs' into both
  # the NixOS and embedded HM module systems.
  mkSystem = system: extraModules:
    inputs.nixpkgs.lib.nixosSystem {
      inherit system;
      modules =
        extraModules
        ++ nixosBase
        ++ withSystem system ({
          self',
          inputs',
          ...
        }: [
          {_module.args = {inherit self' inputs';};}
          # Propagate system-specific args into the embedded HM module system
          {home-manager.sharedModules = [moduleArgs {_module.args = {inherit self' inputs';};}];}
        ]);
    };
in {
  flake.nixosConfigurations = {
    framework = mkSystem "x86_64-linux" (
      [
        ./framework
        # Brings the PSR workaround (amdgpu.dcdebugmask=0x10), amd-pstate,
        # power-profiles-daemon, fwupd and the EC kernel module.
        inputs.hardware.nixosModules.framework-13-7040-amd
        inputs.lanzaboote.nixosModules.lanzaboote
        {
          home-manager.users.space.imports =
            hmBase
            ++ [../home/profiles/framework]
            ++ hmWorkstation
            ++ hmMail
            ++ hmPersonal;
        }
      ]
      ++ nixosWorkstation
      ++ nixosSecrets
    );

    # Gaming machine: no mail, no pclaude, so no agenix secrets and no host key
    # to keep in the secrets repo.
    spacedesktop = mkSystem "x86_64-linux" (
      [
        ./spacedesktop
        {
          home-manager.users.space.imports =
            hmBase
            ++ [../home/profiles/spacedesktop]
            ++ hmWorkstation
            ++ hmPersonal;
        }
        inputs.hardware.nixosModules.common-pc-ssd
      ]
      ++ nixosWorkstation
    );
  };
}
