final: prev: {
  spotify-adblock = final.rustPlatform.buildRustPackage rec {
    name = "spotify-adblock";
    version = "v1.1.1";
    src = final.fetchFromGitHub {
      owner = "abba23";
      repo = "spotify-adblock";
      rev = "403b3491cc89d0207c2aa5c349991ba420d97cd1";
      sha256 = "sha256-R1xM/a+EzFd3I94EVCphbW+M114x6CtIeCOi9Fd9tpc=";
    };

    cargoHash = "sha256-gxGetdqaoJa/ZF1VnW6UXJyJfLBGZxZnyKpT/Qk/8Og=";

    buildInputs = with final; [
      cargo
      rustc
    ];

    postPatch = ''
      mkdir -p $out
      cp $src/config.toml $out/config.toml
    '';
  };
}
