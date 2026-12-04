# The Qwen model mode is selected from the host's static resident contracts.
{ config, lib }:
let
  modelCatalog = import ../mlx/catalog-data.nix;
  routerCapabilities = config.programs.litellmLocal.aliases ++ [
    "embed"
    "ocr"
  ];
  residentContracts = config.programs.mlx.staticResidentContracts or { };
  qwenCatalogKeys = lib.filter (
    modelName:
    let
      entry = modelCatalog.${modelName};
    in
    lib.hasInfix "Qwen" entry.model
    && !(lib.elem modelName routerCapabilities)
    && !(lib.elem entry.model routerCapabilities)
  ) (lib.attrNames modelCatalog);
  residentQwenCatalogKeys = lib.filter (
    modelName: builtins.hasAttr modelCatalog.${modelName}.model residentContracts
  ) qwenCatalogKeys;
  bothSizesResident = lib.all (key: lib.elem key residentQwenCatalogKeys) [
    "qwen35-9b"
    "qwen4-35b-a3b-mlx"
  ];
  defaultModel =
    if lib.elem "qwen4-35b-a3b-mlx" residentQwenCatalogKeys then
      "qwen4-35b-a3b-mlx"
    else if lib.elem "qwen35-9b" residentQwenCatalogKeys then
      "qwen35-9b"
    else
      builtins.head residentQwenCatalogKeys;
  modelNames =
    if bothSizesResident then
      [
        "qwen4-35b-a3b-mlx"
        "qwen35-9b"
      ]
    else
      [ defaultModel ];
  modelId = modelName: (modelCatalog.${modelName} or { }).model or modelName;
  serverModelName =
    modelName:
    let
      model = modelId modelName;
      resident = residentContracts.${model} or null;
    in
    if resident == null then model else resident.serverModelName or model;
  hasResidentModel = modelName: builtins.hasAttr (modelId modelName) residentContracts;
  endpoint =
    modelName:
    let
      model = modelId modelName;
      resident = residentContracts.${model} or null;
    in
    if resident == null then null else "http://127.0.0.1:${toString resident.servicePort}/v1";
in
{
  inherit
    residentContracts
    residentQwenCatalogKeys
    modelNames
    defaultModel
    modelId
    serverModelName
    hasResidentModel
    endpoint
    ;
  bySize = residentQwenCatalogKeys != [ ];
  isQwenCatalogModel = modelName: lib.elem modelName qwenCatalogKeys;
}
