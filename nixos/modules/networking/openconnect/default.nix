{ config, inputs, lib, pkgs, ... }:

let
  cfg = config.sisyphus.networking.openconnect;

  vpnHelper = pkgs.writeShellApplication {
    name = "vpn-helper";
    runtimeInputs = with pkgs; [
      openconnect
    ];
    text = builtins.readFile ./vpn-helper.sh;
  };
in {
  options.sisyphus.networking.openconnect.enable = lib.mkEnableOption "OpenConnect";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = with pkgs; [
      openconnect
      vpnHelper
    ];
  };
}
