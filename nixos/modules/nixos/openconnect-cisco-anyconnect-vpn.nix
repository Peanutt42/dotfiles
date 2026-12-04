{
  pkgs,
  config,
  lib,
  ...
}:

# cisco anyconnect vpn using openconnect
{
  options.openconnect-cisco-anyconnect-vpn = {
    enable = lib.mkEnableOption "openconnect-cisco-anyconnect-vpn";
    vpnName = lib.mkOption {
      type = lib.types.nonEmptyStr;
      description = "gets prepended to the shell script filename: $\{vpnName\}-connect and $\{vpnName\}-disconnect";
    };
    vpnDomain = lib.mkOption {
      type = lib.types.nonEmptyStr;
    };
    usernameFile = lib.mkOption {
      type = lib.types.nonEmptyStr;
    };
    # password and MFA code cannot be supplied by sops
    # (cuz openconnect can only receive passwd from stdin if only password is required without MFA code :( )
  };

  config =
    let
      cfg = config.openconnect-cisco-anyconnect-vpn;
    in
    {
      environment.systemPackages = with pkgs; [
        openconnect

        (pkgs.writeShellApplication {
          name = "${cfg.vpnName}-connect";
          runtimeInputs = [ openconnect ];
          text = ''
            # you will still have to input your password (KIZ) and the MFA code
            sudo openconnect \
              --user="$(sudo cat ${cfg.usernameFile})" \
              --background \
              --pid-file=/run/openconnect-${cfg.vpnName}.pid \
              ${cfg.vpnDomain}
          '';
        })

        (pkgs.writeShellApplication {
          name = "${cfg.vpnName}-disconnect";
          runtimeInputs = [ procps ];
          text = ''
            sudo pkill -SIGINT --pid "$(cat /run/openconnect-${cfg.vpnName}.pid)"
          '';
        })
      ];

      networking.networkmanager = {
        enable = true;
        plugins = [ pkgs.networkmanager-openconnect ];
      };
    };
}
