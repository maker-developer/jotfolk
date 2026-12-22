// The models Jot and the agents can think with. The person picks one in the app's settings
// (profiles.ai_model) and it's the same for all of them; the keys are the platform's, kept as
// this server's secrets (OPENAI_API_KEY, ANTHROPIC_API_KEY). A model whose key isn't there is
// shown as not available, and whoever had picked it goes on with the first one.

export type Service = "openai" | "claude";
export type Model = { id: string; service: Service; model: string; name: string };

/// In the order the app shows them, the lightest first. The ids are what's kept and what the app
/// knows (JotfolkCore/AgentModel.swift); the models behind them, and the names the app shows,
/// change here alone.
export const MODELS: Model[] = [
  { id: "luna", service: "openai", model: "gpt-6-luna", name: "GPT-6 Luna" },
  { id: "haiku", service: "claude", model: "claude-haiku-5-5", name: "Claude Haiku 5.5" },
  { id: "sonnet", service: "claude", model: "claude-sonnet-5-6", name: "Claude Sonnet 5.6" },
  { id: "opus", service: "claude", model: "claude-opus-5-6", name: "Claude Opus 5.6" },
];

export function isAvailable(model: Model, has: (service: Service) => boolean): boolean {
  return has(model.service);
}

/// The model to think with: the one picked when it can be used, else the first that can.
export function pick(id: unknown, has: (service: Service) => boolean): Model | null {
  return MODELS.find((model) => model.id === id && has(model.service)) ?? MODELS.find((model) => has(model.service)) ?? null;
}

/// What an answer's reading counts towards the day's allowance: what the service remembers from
/// the request before costs a tenth, so it counts a tenth; remembering it costs a quarter more.
export function counted(fresh: number, remembered: number, kept = 0): number {
  return Math.ceil(fresh + remembered * 0.1 + kept * 1.25);
}

/// Claude's settings that depend on the model. Declined requests go on with the model Anthropic
/// recommends for each reason, inside the same call; Haiku has no such second model.
export function claudeExtras(model: string): { betas?: string[]; fallbacks?: "default" } {
  return model.includes("haiku") ? {} : { betas: ["server-side-fallback-2026-07-01"], fallbacks: "default" };
}

/// The part of Anthropic's client that's used here, so tests can stand in for it.
export interface ClaudeClient {
  beta: { messages: { stream(body: any, options?: { signal?: AbortSignal }): AsyncIterable<any> & { finalMessage(): Promise<any> } } };
}
