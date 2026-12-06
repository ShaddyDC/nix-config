# A second SSH key for coding agents, sealed in the TPM and served without a
# PIN by ssh-tpm-agent on a socket of its own. Agent sessions push to GitHub
# and sign with it, both in jj and in plain git (commits and tags), so their
# work no longer stops when gpg-agent drops the cached passphrase of the
# personal key (30 min idle, 2 h at most).
# Any process of this user can use the key while the machine runs, but the
# key cannot be copied off it.
#
# Home Manager's services.ssh-tpm-agent is not used: it points SSH_AUTH_SOCK
# at the TPM agent in every shell. Here nothing changes outside agent
# sessions. The key is used only when
#   - the process runs under Claude Code (CLAUDECODE=1) or sets
#     AGENT_TPM_KEY=1 (AGENT_TPM_KEY=0 turns it off), and
#   - ~/.ssh/agent-tpm/enabled exists (the switch; remove it to turn the
#     key off everywhere), and
#   - the TPM agent serves ~/.ssh/agent-tpm/id_ecdsa.pub.
# So the wiring does nothing until the key has been generated, added to
# GitHub for authentication and for signing, and switched on:
#   printf '\n\n' | setsid -w ssh-tpm-keygen -C agent-tpm -f ~/.ssh/agent-tpm/id_ecdsa
#   systemctl --user restart ssh-agent-tpm.service
#   touch ~/.ssh/agent-tpm/enabled
# (ssh-tpm-keygen asks for the PIN twice even with -N ""; two empty lines on
# stdin, without a terminal, answer "none".)
{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}: let
  socket = "ssh-agent-tpm.sock";
  keyDir = "${config.home.homeDirectory}/.ssh/agent-tpm";
  pubKey = "${keyDir}/id_ecdsa.pub";

  # Exit 0 when this process should use the TPM key. ssh runs `Match exec`
  # through the login shell (nushell), hence a script and no shell syntax in
  # the ssh config.
  active = pkgs.writeShellScript "agent-tpm-active" ''
    case "''${AGENT_TPM_KEY:-}" in
      1) ;;
      0) exit 1 ;;
      *) [ -n "''${CLAUDECODE:-}" ] || exit 1 ;;
    esac
    sock="''${XDG_RUNTIME_DIR:-}/${socket}"
    [ -e ${keyDir}/enabled ] && [ -r ${pubKey} ] && [ -S "$sock" ] || exit 1
    read -r _ blob _ < ${pubKey}
    SSH_AUTH_SOCK="$sock" ${pkgs.coreutils}/bin/timeout 5 ${pkgs.openssh}/bin/ssh-add -L 2>/dev/null \
      | ${pkgs.gnugrep}/bin/grep -qF " $blob"
  '';

  # The ssh signing program of jj and git: ssh-keygen, with the key swapped
  # for the TPM key in agent sessions. Everywhere else the arguments pass
  # through untouched.
  sshKeygen = pkgs.writeShellScript "agent-tpm-ssh-keygen" ''
    if [ "''${1:-}" = -Y ] && [ "''${2:-}" = sign ] && ${active}; then
      export SSH_AUTH_SOCK="$XDG_RUNTIME_DIR/${socket}"
      args=()
      while [ $# -gt 0 ]; do
        if [ "$1" = -f ] && [ $# -ge 2 ]; then
          args+=(-f ${pubKey})
          shift 2
        else
          args+=("$1")
          shift
        fi
      done
      set -- "''${args[@]}"
    fi
    exec ${pkgs.openssh}/bin/ssh-keygen "$@"
  '';
in {
  config = lib.mkIf osConfig.security.tpm2.enable {
    home.packages = [pkgs.ssh-tpm-agent];

    systemd.user.sockets.ssh-agent-tpm = {
      Unit.Description = "SSH agent for the agents' TPM key (socket)";
      Socket = {
        ListenStream = "%t/${socket}";
        SocketMode = "0600";
        Service = "ssh-agent-tpm.service";
      };
      Install.WantedBy = ["sockets.target"];
    };
    systemd.user.services.ssh-agent-tpm = {
      Unit = {
        Description = "SSH agent for the agents' TPM key";
        Documentation = "https://github.com/Foxboron/ssh-tpm-agent";
        Requires = ["ssh-agent-tpm.socket"];
        After = ["ssh-agent-tpm.socket"];
      };
      Service = {
        # -A: also offer the keys of the personal agent, after the TPM key, so
        # a push still works the old way if GitHub does not accept the TPM key.
        ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p -m 700 ${keyDir}";
        ExecStart = "${lib.getExe pkgs.ssh-tpm-agent} --key-dir ${keyDir} -A %t/gnupg/S.gpg-agent.ssh";
        SuccessExitStatus = 2;
      };
    };

    programs.ssh.settings.agent-tpm-github = lib.hm.dag.entryBefore ["github.com"] {
      header = "Match host github.com exec ${active}";
      IdentityAgent = "\${XDG_RUNTIME_DIR}/${socket}";
      IdentityFile = pubKey;
    };

    programs.jujutsu.settings.signing.backends.ssh.program = "${sshKeygen}";
    # Home Manager writes signing.signer to git's gpg.ssh.program.
    programs.git.signing.signer = "${sshKeygen}";
  };
}
