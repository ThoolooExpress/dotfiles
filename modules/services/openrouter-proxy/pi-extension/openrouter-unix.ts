// ~/.pi/agent/extensions/openrouter-unix.ts
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { streamSimpleOpenAICompletions } from "@earendil-works/pi-ai";
import { Agent, fetch as undiciFetch } from "undici";

const SOCKET_PATH = "/run/openrouter-proxy/proxy.sock";
const BASE_URL = "http://openrouter.local/api/v1";

const unixAgent = new Agent({
  connect: {
    socketPath: SOCKET_PATH,
  },
});

const unixFetch: typeof fetch = (input, init) =>
  undiciFetch(input as any, { ...(init as any), dispatcher: unixAgent }) as any;

// Optional: filter to specific vendors or slugs so the model picker isn't flooded with 300+ models
const ALLOWED_PREFIXES = [
  "anthropic/",
  "openai/",
  "google/",
  "deepseek/",
  "qwen/",
  "openrouter/free",
];

interface OpenRouterModel {
  id: string;
  name?: string;
  context_length?: number;
  top_provider?: { max_completion_tokens?: number | null };
  pricing?: {
    prompt?: string;
    completion?: string;
    input_cache_read?: string;
    input_cache_write?: string;
  };
  architecture?: { input_modalities?: string[] };
  supported_parameters?: string[];
}

async function discoverModels() {
  try {
    const res = await unixFetch(`${BASE_URL}/models`, {
      headers: { Authorization: "Bearer dummy-key-injected-by-caddy" },
      signal: AbortSignal.timeout(3000),
    });

    if (!res.ok) {
      throw new Error(`HTTP ${res.status}`);
    }

    const body = (await res.json()) as { data?: OpenRouterModel[] };
    const rawModels = body.data ?? [];

    const mapped = rawModels
      .filter(
        (m) =>
          ALLOWED_PREFIXES.length === 0 ||
          ALLOWED_PREFIXES.some((prefix) => m.id.startsWith(prefix))
      )
      .map((m) => {
        // OpenRouter pricing is per-token in USD; Pi expects per-1M tokens
        const toPerMillion = (val?: string) =>
          val ? Number.parseFloat(val) * 1_000_000 : 0;

        const inputModalities = m.architecture?.input_modalities ?? ["text"];
        const supportsImages = inputModalities.includes("image");
        const supportsReasoning =
          m.supported_parameters?.includes("reasoning") ?? false;

        return {
          id: m.id,
          name: m.name ?? m.id,
          reasoning: supportsReasoning,
          input: supportsImages ? (["text", "image"] as const) : (["text"] as const),
          cost: {
            input: toPerMillion(m.pricing?.prompt),
            output: toPerMillion(m.pricing?.completion),
            cacheRead: toPerMillion(m.pricing?.input_cache_read),
            cacheWrite: toPerMillion(m.pricing?.input_cache_write),
          },
          contextWindow: m.context_length ?? 128000,
          maxTokens: m.top_provider?.max_completion_tokens ?? 16384,
        };
      });

    if (mapped.length > 0) {
      return mapped;
    }
  } catch (err) {
    console.warn(`[openrouter-unix] Model discovery failed, using fallback:`, err);
  }

  // Fallback if the Caddy socket isn't reachable during startup
  return [
    {
      id: "anthropic/claude-sonnet-4.5",
      name: "Claude Sonnet 4.5 (Fallback)",
      reasoning: true,
      input: ["text", "image"] as const,
      cost: { input: 3, output: 15, cacheRead: 0.3, cacheWrite: 3.75 },
      contextWindow: 200000,
      maxTokens: 16384,
    },
  ];
}

export default async function (pi: ExtensionAPI) {
  const models = await discoverModels();

  pi.registerProvider("openrouter-unix", {
    baseUrl: BASE_URL,
    apiKey: "dummy-key-injected-by-caddy",
    api: "openai-completions",
    models,
    streamSimple(model, context, options) {
      return streamSimpleOpenAICompletions(model, context, {
        ...options,
        fetch: unixFetch,
      });
    },
  });
}