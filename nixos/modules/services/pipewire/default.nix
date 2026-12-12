{ config, lib, pkgs, ... }:

let
  cfg = config.sisyphus.services.pipewire;
  butterworthQ = 0.70710678;

  # Build a 2-stage cascaded biquad chain (LR24 when label is bq_highpass/bq_lowpass with Butterworth Q)
  mkLr24Chain = prefix: label: freq: {
    nodes = [
      {
        type = "builtin";
        name = "${prefix}_1";
        inherit label;
        control = { "Freq" = freq; "Q" = butterworthQ; };
      }
      {
        type = "builtin";
        name = "${prefix}_2";
        inherit label;
        control = { "Freq" = freq; "Q" = butterworthQ; };
      }
    ];
    links = [
      { output = "${prefix}_1:Out"; input = "${prefix}_2:In"; }
    ];
    entry = "${prefix}_1:In";
    exit = "${prefix}_2:Out";
  };

  # Split a graph input into a high-pass chain and a sub-sum input via a `copy` node
  mkChannelBranch = chName: subPort: freq:
    let
      copyNode = {
        type = "builtin";
        name = "split_${chName}";
        label = "copy";
      };
      hp = mkLr24Chain "hp_${chName}" "bq_highpass" freq;
    in {
      nodes = [ copyNode ] ++ hp.nodes;
      links = [
        { output = "split_${chName}:Out"; input = hp.entry; }
        { output = "split_${chName}:Out"; input = subPort; }
      ] ++ hp.links;
      input = "split_${chName}:In";
      output = hp.exit;
    };

  leftBranch = mkChannelBranch "l" "sub_sum:In 1" cfg.crossover21.crossoverFreq;
  rightBranch = mkChannelBranch "r" "sub_sum:In 2" cfg.crossover21.crossoverFreq;
  subLp = mkLr24Chain "lp_s" "bq_lowpass" cfg.crossover21.crossoverFreq;

  subSumNode = {
    type = "builtin";
    name = "sub_sum";
    label = "mixer";
    control = {
      "Gain 1" = 0.5;
      "Gain 2" = 0.5;
    };
  };
in {
  options.sisyphus.services.pipewire = {
    enable = lib.mkEnableOption "Pipewire";

    crossover21 = {
      enable = lib.mkEnableOption "2.1 active crossover filter-chain (80 Hz LR24)";

      crossoverFreq = lib.mkOption {
        type = lib.types.float;
        default = 80.0;
        description = "Crossover frequency in Hz for high-pass (mains) and low-pass (subwoofer) filters.";
      };

      # Determine targetSink from `wpctl status` and `wpctl inspect <id>`:
      # 1. Run `wpctl status` and look under `Audio -> Sinks:` for your output sink
      #    (e.g. `73. Built-in Audio Analog Surround 2.1`).
      # 2. Run `wpctl inspect <sink-id>` and copy `node.name`
      #    (for example, `alsa_output.pci-0000_00_1f.3.analog-surround-21`).
      targetSink = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "alsa_output.pci-0000_00_1f.3.analog-surround-21";
        description = ''
          Target ALSA sink node.name (from `wpctl inspect <sink-id>` after checking `wpctl status`)
          that `effect_output.21_crossover` should connect to.
        '';
      };
    };
  };

  config = lib.mkIf cfg.enable {
    security.rtkit.enable = true;

    services.pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
      # If you want to use JACK applications, uncomment this
      #jack.enable = true;

      # use the example session manager (no others are packaged yet so this is enabled by default,
      # no need to redefine it in your config for now)
      #media-session.enable = true;

      extraConfig.pipewire = lib.mkIf cfg.crossover21.enable {
        "99-21-crossover" = {
          "context.modules" = [
            {
              name = "libpipewire-module-filter-chain";
              args = {
                "node.description" = "2.1 Active Crossover (${toString cfg.crossover21.crossoverFreq} Hz LR24)";
                "media.class" = "Audio/Sink";
                "filter.graph" = {
                  "nodes" =
                    leftBranch.nodes
                    ++ rightBranch.nodes
                    ++ [ subSumNode ]
                    ++ subLp.nodes;

                  "links" =
                    leftBranch.links
                    ++ rightBranch.links
                    ++ [ { output = "sub_sum:Out"; input = subLp.entry; } ]
                    ++ subLp.links;

                  "inputs" = [ leftBranch.input rightBranch.input ];
                  "outputs" = [ leftBranch.output rightBranch.output subLp.exit ];
                };

                "capture.props" = {
                  "node.name" = "effect_input.21_crossover";
                  "media.class" = "Audio/Sink";
                  "audio.channels" = 2;
                  "audio.position" = [ "FL" "FR" ];
                  "priority.session" = 2000;
                  "priority.driver" = 2000;
                };

                "playback.props" = {
                  "node.name" = "effect_output.21_crossover";
                  "node.passive" = false;
                  "audio.channels" = 3;
                  "audio.position" = [ "FL" "FR" "LFE" ];
                } // lib.optionalAttrs (cfg.crossover21.targetSink != null) {
                  "target.object" = cfg.crossover21.targetSink;
                  "node.autoconnect" = true;
                };
              };
            }
          ];
        };
      };

      wireplumber = {
        enable = true;

        # Fix pops after silence
        extraConfig."99-disable-suspend" = {
          "monitor.alsa.rules" = [
            {
              matches = [
                # Headphone jack on laptop
                { "node.name" = "alsa_output.pci-0000_00_1f.3.analog-stereo"; }
              ];
              actions.update-props = {
                "session.suspend-timeout-seconds" = 0;
              };
            }
          ];
        };

        # Keep Z390 onboard sink preferred over GPU/TV outputs when 2.1 crossover is enabled
        extraConfig."99-21-crossover-routing" = lib.mkIf cfg.crossover21.enable {
          "monitor.alsa.rules" = [
            {
              matches = [
                { "node.name" = "alsa_output.pci-0000_01_00.1.pro-output-3"; }
              ];
              actions.update-props = {
                "priority.session" = 100;
                "priority.driver" = 100;
              };
            }
          ] ++ lib.optional (cfg.crossover21.targetSink != null) {
            matches = [
              { "node.name" = cfg.crossover21.targetSink; }
            ];
            actions.update-props = {
              "priority.session" = 1500;
              "priority.driver" = 1500;
            };
          };
        };
      };
    };
  };
}

