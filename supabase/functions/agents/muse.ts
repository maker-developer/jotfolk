// Agents thinking with Meta's Muse: OpenAI's same Responses, with what's different in it.
// https://dev.meta.ai/docs/protocols/responses and /docs/code-execution

import { OpenAIError } from "./engine.ts";

type Ask = (method: "GET" | "POST", path: string, body?: any) => Promise<any>;

/// Stands where the engine's `openai` does.
export function muse(ask: Ask, sleep: (ms: number) => Promise<void>): Ask {
  return async (method, path, body) => {
    // It doesn't run code in the background, which is how agents work: it goes without.
    const sent = Array.isArray(body?.tools) ? { ...body, tools: body.tools.filter((tool: any) => tool?.type !== "code_interpreter") } : body;
    for (let again = 0; ; again++) {
      try {
        return await ask(method, path, sent);
      } catch (error) {
        // An answer just made can take a few seconds to be found, to read it or to go on from it.
        if (again >= 3 || !(error instanceof OpenAIError) || !isLate(method, error, sent)) throw error;
        await sleep(1_500 * (again + 1));
      }
    }
  };
}

function isLate(method: string, error: OpenAIError, body: any): boolean {
  if (method === "GET") return error.status === 404;
  return body?.previous_response_id !== undefined && (error.status === 400 || error.status === 404) && /previous.?response|not found/i.test(error.message);
}
