{
  description = "System configuration of my machines using flakes";

  inputs = {
    nixpkgs.url = "nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "nixpkgs/nixos-unstable";

    flake-utils.url = "github:numtide/flake-utils";
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    utils = {
      url = "github:gytis-ivaskevicius/flake-utils-plus";
      inputs.flake-utils.follows = "flake-utils";
    };
  };

  outputs = inputs@{
    self, nixpkgs, nixpkgs-unstable,
    flake-utils, home-manager, sops-nix, utils,
    ... }:
    let
      system = utils.lib.system.x86_64-linux;

      allowUnfreePredicate = pkg: builtins.elem (nixpkgs.lib.getName pkg) [
        "corefonts"
        "nvidia-settings" "nvidia-x11" "nvidia-persistenced" "nvidia-kernel-modules"
        "Oracle_VirtualBox_Extension_Pack" "virtualbox-extpack"
        "spotify"
        "steam" "steam-unwrapped" "steam-run"
        "vista-fonts"
        "intel-ocl"
        "libfprint-2-tod1-broadcom"
        "vmware-workstation"
        "firefox-esr-140-bin-unwrapped" # Zotero
      ];
      permittedInsecurePackages = [
        "firefox-esr-140-bin-unwrapped-140.17.0esr" # Zotero
      ];
    in
    utils.lib.mkFlake {
      inherit self inputs;

      channelsConfig = {
        inherit allowUnfreePredicate permittedInsecurePackages;
      };

      sharedOverlays = [
        (import ./overlays/cmdtime)
        (import ./overlays/icosystem)
        (import ./overlays/letter)
        (import ./overlays/spotify)
      ];

      hostDefaults = {
        inherit system;

        specialArgs = {
          pkgs-unstable = import nixpkgs-unstable {
            inherit system;
            config = {
              inherit allowUnfreePredicate permittedInsecurePackages;
            };
          };
        };

        modules = [
          ./modules
          ./users

          home-manager.nixosModules.home-manager
          sops-nix.nixosModules.sops
        ];
      };

      hosts = {
        Tibo-NixDesk.modules = [ ./hosts/Tibo-NixDesk ];
        Tibo-NixFat.modules  = [ ./hosts/Tibo-NixFat  ];
        Tibo-NixTest.modules = [ ./hosts/Tibo-NixTest ];
        Tibo-NixTop.modules  = [ ./hosts/Tibo-NixTop  ];
      };
    };
}
