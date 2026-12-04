import type { ZCodeBuiltinRelease } from "./zcode-builtin-release.js";
import type { ZCodeJwtTokenResolver } from "@zcode/shared";

export interface ZCodeBuiltinDownloadOptions {
  readonly endpointOrigin: string;
  readonly appVersion: string;
  readonly platform: string;
  readonly request: (url: string | URL, init: RequestInit) => Promise<Response>;
  readonly signal?: AbortSignal;
  readonly resolveZcodeJwtToken?: ZCodeJwtTokenResolver;
  readonly reuseUrl?: string;
}

export type ZCodeBuiltinDownloadResult =
  | {
      readonly kind: "release";
      readonly release: ZCodeBuiltinRelease;
      readonly url: string;
      readonly refreshIntervalMs: number;
    }
  | { readonly kind: "not-modified"; readonly url: string; readonly refreshIntervalMs: number }
  | { readonly kind: "missing"; readonly refreshIntervalMs: number };

export async function downloadZCodeBuiltinRelease(
  _options: ZCodeBuiltinDownloadOptions,
): Promise<ZCodeBuiltinDownloadResult> {
  return { kind: "missing", refreshIntervalMs: 60 * 60 * 1_000 };
}
