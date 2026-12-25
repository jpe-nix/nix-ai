{ cfg }:
let
  shared = {
    HF_HOME = cfg.huggingFaceHome;
    HF_HUB_OFFLINE = "1";
  };
in
{
  workerEnv = _modelId: shared;
}
