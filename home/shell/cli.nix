{
  pkgs,
  lib,
  ...
}: let
  brNushell = pkgs.runCommand "br.nushell" {nativeBuildInputs = [pkgs.broot];} ''
    broot --print-shell-function nushell \
      | sed -e 's/export def --env main/export def --env br/' \
            -e '/^ *--help /d' -e '/if \$help /d' > $out
  '';
  store-path = pkgs.writeScriptBin "store-path" ''
    nix --extra-experimental-features flakes eval -f "<nixpkgs>" --raw "''${1}"
  '';
in {
  home.packages = with pkgs; let
    pyWithPackages = python3.withPackages (py: [
      py.llm
      py.llm-anthropic
    ]);
    llm = runCommand "llm" {} ''
      mkdir -p $out/bin
      ln -s ${pyWithPackages}/bin/llm $out/bin/llm
    '';
  in [
    # archives
    zip
    unzip
    unrar

    # utils
    file
    dust
    duf
    fd
    ripgrep
    wget
    curl
    python3
    socat
    jc
    hexyl
    viu
    ouch
    glow
    httpie
    trashy
    procs
    doggo
    curlie
    # lazyjj
    llm
    # aider-chat # posthog dep marked broken in nixpkgs (mcp >= 2), restore once fixed
    cntr
    claude-code
    tdl

    # file managers
    joshuto
    ranger
    kondo
    broot

    # nix
    store-path

    # zed-editor
    # code-cursor
  ];

  programs = {
    bat = {
      enable = true;
      config = {
        pager = "less -FR";
      };
    };

    yazi = {
      enable = true;
      enableBashIntegration = true;
      shellWrapperName = "y";

      # C-n drags the selection out to GUI apps that accept a file drop
      keymap.mgr.prepend_keymap = [
        {
          on = ["<C-n>"];
          run = ''shell '${lib.getExe pkgs.ripdrag} "$@" -x 2>/dev/null &' --confirm'';
        }
      ];
    };

    herdr = {
      enable = true;
      # herdr's settings UI writes to config.toml (theme, onboarding), so merge
      # the declared keys into it instead of making the file read-only.
      mutableSettings = true;
      # Desktop notification (via notify-send) when a background agent finishes
      # or needs input, without herdr's own sound on top.
      settings.ui = {
        toast.delivery = "system";
        sound.enabled = false;
      };
    };

    zoxide.enable = true;
    broot = {
      enable = true;
      # broot's generated nushell function declares `--help`, which nushell
      # 0.117 rejects as reserved and fails to load config.nu. Source a copy
      # without that flag until broot fixes it upstream.
      enableNushellIntegration = false;
    };

    bottom.enable = true;

    vim.enable = true;
    neovim = {
      enable = true;
      # defaultEditor = true;

      # These defaulted to true and now default to false; nothing here needs
      # the Ruby or Python remote-plugin providers, so follow the new default
      # explicitly and drop them from the closure.
      withRuby = false;
      withPython3 = false;
    };

    zellij = {
      enable = true;
      # bashIntegration = true;
    };

    btop.enable = true;
    htop.enable = true;
    eza = {
      enable = true;
      enableNushellIntegration = false;
      # enableAliases = true;
    };

    skim = {
      enable = true;
      enableZshIntegration = true;
      defaultCommand = "rg --files --hidden";
      changeDirWidgetOptions = [
        "--preview '${lib.getExe pkgs.eza} --icons --git --color always -T -L 3 {} | head -200'"
        "--exact"
      ];
    };

    bash.enable = true;
  };

  # comma wrapped with the prebuilt nix-index database
  programs.nix-index-database.comma.enable = true;

  programs.bash.bashrcExtra = ''
    # run programs that are not in PATH with comma
    command_not_found_handler() {
      , "$@"
    }
  '';

  services.pueue = {
    enable = true;
    settings = {
      shared = {};
      client = {};
      daemon = {};
    };
  };

  home.sessionVariables = {
    PAGER = "less -FR";
  };

  # home.shellAliases = {
  #   cdsk = "cd $(SKIM_DEFAULT_COMMAND='${lib.getExe pkgs.fd} --type d' ${lib.getExe pkgs.skim})";
  #   p = "cd ~/repos; cd `${lib.getExe pkgs.skim} -p 'Open project?' --cmd '${lib.getExe pkgs.eza} --oneline --color=never'`";
  # };

  programs.nushell.extraConfig = "source ${brNushell}";
}
