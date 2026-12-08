{
  pkgs,
  config,
  lib,
  ...
}:

# cisco anyconnect vpn using openconnect
{
  options.uni-vpn = {
    enable = lib.mkEnableOption "openconnect-cisco-anyconnect-vpn";
  };

  config =
    let
      cfg = config.uni-vpn;
      uulmDomain = "vpn.uni-ulm.de";
      uulmIp = "134.60.112.86";
      uulmVpnRanges = [
        "134.60.0.0/16"
        "2001:7c0:3100::/40"
      ];
      isV6 = s: lib.hasInfix ":" s;
      v4Ranges = lib.filter (s: !isV6 s) uulmVpnRanges;
      v6Ranges = lib.filter isV6 uulmVpnRanges;
    in
    lib.mkIf cfg.enable {
      sops.secrets = {
        "uni-vpn/password".sopsFile = ../../secrets/uni-vpn.yaml;
        "uni-vpn/totp".sopsFile = ../../secrets/uni-vpn.yaml;
      };

      boot.kernel.sysctl = {
        "net.ipv4.ip_forward" = 1;
        "net.ipv6.conf.all.forwarding" = 1;
        "net.ipv6.conf.default.forwarding" = 1;
      };

      networking.openconnect.interfaces.uulm =
        let
          ip = "${pkgs.iproute2}/bin/ip";
          awk = "${pkgs.gawk}/bin/awk";

          splitScript = pkgs.writeShellScript "openconnect-split" ''
            env > /run/oc-env.txt
            case "$reason" in
              connect)
                fam=""
                case "$VPNGATEWAY" in *:*) fam="-6" ;; esac
                via="$(${ip} $fam route get "$VPNGATEWAY" | ${awk} '{for(i=1;i<=NF;i++) if($i=="via") {print $(i+1); exit}}')"
                dev="$(${ip} $fam route get "$VPNGATEWAY" | ${awk} '{for(i=1;i<=NF;i++) if($i=="dev") {print $(i+1); exit}}')"
                if [ -n "$via" ]; then
                  ${ip} $fam route replace "$VPNGATEWAY" via "$via" dev "$dev"
                else
                  ${ip} $fam route replace "$VPNGATEWAY" dev "$dev"
                fi

                ${ip} link set dev "$TUNDEV" up mtu 1300
                if [ -n "$INTERNAL_IP4_ADDRESS" ]; then
                  ${ip} addr replace "$INTERNAL_IP4_ADDRESS/32" dev "$TUNDEV"
                fi
                if [ -n "$INTERNAL_IP6_ADDRESS" ]; then
                  ${ip} -6 addr replace "''${INTERNAL_IP6_ADDRESS%%/*}/128" dev "$TUNDEV" nodad || true
                fi

                ${lib.concatMapStringsSep "\n" (
                  s: ''${ip} ${lib.optionalString (isV6 s) "-6 "}route replace ${s} dev "$TUNDEV"''
                ) uulmVpnRanges}
                ;;
              disconnect)
                fam=""
                case "$VPNGATEWAY" in *:*) fam="-6" ;; esac
                ${ip} $fam route del "$VPNGATEWAY" 2>/dev/null || true
                ;;
            esac
          '';
        in
        {
          protocol = "anyconnect";
          gateway = uulmDomain;
          user = "uhn87";
          passwordFile = config.sops.secrets."uni-vpn/password".path;
          autoStart = true;
          extraOptions = {
            interface = "vpn0";
            script = "${splitScript}";
            token-mode = "totp";
            token-secret = "@${config.sops.secrets."uni-vpn/totp".path}";
            resolve = "${uulmDomain}:${uulmIp}";
            non-inter = true;
          };
        };
    };
}
