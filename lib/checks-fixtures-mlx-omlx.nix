# Catalog and static-serving home-manager configurations for MLX checks.
{
  mkHmConfig,
  localMlxCatalog,
  mkMlxRoleModel,
}:
{
  hmConfigCatalog = mkHmConfig [
    {
      programs.mlx = {
        enable = true;
        enabledBackends = [
          "mlx-lm"
          "omlx"
          "mlx-vlm"
        ];
        catalog = {
          qwen4-35b-a3b-mlx = {
            class = "resident";
            roles = [
              "default"
              "judge"
            ];
            memoryGuardGb = 36;
          };
          mimo-9b.class = "swap";
          glm-ocr = {
            class = "swap";
            roles = [ "ocr" ];
            tweaks.ttl = 600;
          };
        };
        modelFlagOverrides."mlx-community/MiMo-V2.6-Distill-Qwen-9B-OptiQ-4bit".cacheMemoryMb = 8192;
        clusterMode.standaloneWiredLimitMb = 65536;
      };
      programs.litellmLocal.enable = true;
      services.aiStack = {
        llmEndpoint = "router";
        llmRouterEndpoint = "https://router.example.invalid/v1";
        llmEndpointTokenFile = "/tmp/test-router-token";
      };
    }
  ];

  hmConfigStaticServing = mkHmConfig [
    {
      programs = {
        mlx = {
          enable = true;
          staticResidentLocalProxyConsumers = true;
          memoryHardLimitGb = 46;
          roleMap = {
            models = {
              qwen4-35b-a3b-mlx = mkMlxRoleModel "qwen4-35b-a3b-mlx";
              qwen35-9b = mkMlxRoleModel "qwen35-9b";
            };
            roles = {
              default.model = "qwen4-35b-a3b-mlx";
              fast.model = "qwen35-9b";
              judge.model = "qwen35-9b";
              recorder.model = "qwen35-9b";
              cheap.model = "qwen35-9b";
              small.model = "qwen35-9b";
            };
            hosts.workstation = {
              resident = [
                "qwen4-35b-a3b-mlx"
                "qwen35-9b"
              ];
              swap = [ ];
            };
          };
          catalog = {
            qwen4-35b-a3b-mlx = {
              class = "resident";
              roles = [ "default" ];
            };
            qwen35-9b = {
              class = "resident";
              roles = [
                "fast"
                "judge"
                "recorder"
                "cheap"
                "small"
              ];
            };
          };
        };
        litellmLocal = {
          enable = true;
          routerEntryModel = "medium";
          localModels = [
            {
              name = "medium";
              router = "medium";
            }
            {
              name = "medium-local";
              id = localMlxCatalog.qwen4-35b-a3b-mlx.model;
            }
          ];
        };
        qwen-code.enable = true;
      };
      services.aiStack = {
        llmEndpoint = "router";
        llmRouterEndpoint = "https://router.example.invalid/v1";
        llmEndpointTokenFile = "/tmp/test-router-token";
      };
    }
  ];
}
