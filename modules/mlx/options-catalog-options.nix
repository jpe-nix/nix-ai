{ lib, capContext }:
{
  programs.mlx = {
    staticResidentLocalProxyConsumers = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether host-local clients consume static resident role aliases through programs.litellmLocal; true requires that proxy to be enabled.";
    };

    staticResidentContracts = lib.mkOption {
      type = lib.types.attrsOf lib.types.attrs;
      default = { };
      internal = true;
      description = "Catalog-derived serving, routing, queue, and timeout limits for static resident model servers.";
    };

    modelTrustRemoteCode = lib.mkOption {
      type = lib.types.attrsOf lib.types.bool;
      default = { };
      internal = true;
      description = "Catalog trust-remote-code settings keyed by physical model id.";
    };

    modelChatTemplateKwargs = lib.mkOption {
      type = lib.types.attrsOf lib.types.attrs;
      default = { };
      internal = true;
      description = "Catalog chat-template defaults for oMLX models keyed by physical model id; a request's own values win.";
    };

    modelContextWindows = lib.mkOption {
      type = lib.types.attrsOf lib.types.ints.positive;
      default = { };
      apply = lib.mapAttrs (_: capContext);
      internal = true;
      description = "Selected catalog context windows keyed by physical model id.";
    };

    catalog = import ./options-catalog-selection.nix { inherit lib; };

    residentWeightBudgetGb = lib.mkOption {
      type = lib.types.numbers.between 10 120;
      default = 70;
      description = "Eval-time ceiling on the summed 4-bit weight footprint of resident-class catalog entries. Guards against scheduling a resident set whose weights alone crowd out KV caches and the OS working set.";
    };
  };
}
