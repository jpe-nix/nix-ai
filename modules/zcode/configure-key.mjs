import { configureCodingPlanApiKey } from "@zcode/bootstrap";
import {
  NodeModelSelectionConfigRepository,
  createNodeProviderConfigRuntime,
} from "@zcode/provider-node";
import {
  ProviderConfigMap,
  ProviderConfigResolver,
  completeNewModelSelection,
} from "@zcode/provider";

const apiKey = process.env.ZAI_API_KEY?.trim();
if (!apiKey) throw new Error("ZAI_API_KEY is required");
async function configure() {
  const configured = await configureCodingPlanApiKey({ apiKey, providerId: "zai", env: process.env });
  const runtime = createNodeProviderConfigRuntime({
    zcodeBuiltinFilePath: process.env.ZCODE_BUILTIN_PROVIDER_CONFIG_FILE,
    personalFilePath: configured.configPath,
    personalPollingIntervalMs: false,
    watch: false,
  });
  const repository = new NodeModelSelectionConfigRepository({ personalRepository: runtime.personalRepository });
  try {
    const selection = await repository.read();
    if (!selection) throw new Error("Native key initialization produced no model selection");
    const resolveProviders = async () => {
      const snapshot = await runtime.configService.read();
      return new ProviderConfigResolver().resolve({
        ...snapshot,
        accountProviders: new ProviderConfigMap([]),
      }).resolvedProviders;
    };
    const complete = (providers) => completeNewModelSelection({ providers }, selection);
    let providers = await resolveProviders();
    const completed = complete(providers);
    if (!completed) throw new Error("Native model selection could not be completed");
    await repository.saveConfiguredDefault(completed);
    const confirmed = await repository.read();
    if (confirmed?.modelId !== completed.modelId || confirmed?.providerId !== completed.providerId) {
      throw new Error("Native default model selection readback did not match the completed selection");
    }
    console.log(confirmed.modelId);
  } finally {
    repository.dispose();
    runtime.dispose();
  }
}

configure().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
