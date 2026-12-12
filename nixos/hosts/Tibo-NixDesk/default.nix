{ config, pkgs, ... }:

{
  imports = [
    ./hardware-configuration.nix
  ];

  sisyphus = {
    desktop.sway.enable = true;

    hardware = {
      nvidia = {
        enable = true;
        model = "RTX 2060";
        gui-settings = true;
      };
      yubikey.enable = true;
    };

    networking = {
      networkmanager.enable = true;
      openconnect.enable = true;
      openvpn.enable = true;
      tailscale.enable = true;
    };

    nix = {
      flakes.enable = true;
      gc.onFull.enable = true;
    };

    programs = {
      direnv.enable = true;
      git.enable = true;
      home-manager.enable = true;
      sops.enable = true;
      ssh.enable = true;
    };

    services = {
      pipewire = {
        enable = true;
        crossover21 = {
          enable = true;
          crossoverFreq = 80.0;
          targetSink = "alsa_output.pci-0000_00_1f.3.analog-surround-21";
        };
      };
      printing.enable = true;
      openrgb.enable = true;
    };

    users.tdpeuter.enable = true;

    virtualisation = {
      docker.enable = true;
      virtualbox.enable = true;
    };
  };

  boot = {
    loader = {
      systemd-boot.enable = true;
      efi = {
        canTouchEfiVariables = true;
        efiSysMountPoint = "/boot/efi";
      };
    };

    plymouth.enable = true;
  };

  environment.systemPackages = with pkgs; [
    vim-full
    w3m
    wget
    zenith-nvidia
  ];

  programs = {
    steam.enable = true;
    zsh.enable = true;
  };

  hardware.bluetooth.enable = true;

  networking.hostName = "Tibo-NixDesk";

  services.xserver.xkb = {
    layout = "us";
    variant = "altgr-intl";
  };

  system.stateVersion = "24.05";

  time.timeZone = "Europe/Brussels";

  i18n.defaultLocale = "en_GB.UTF-8";
  console = {
    # font = "Lat2-Terminus16";
    useXkbConfig = true; # use xkbOptions in tty.
  };
}
