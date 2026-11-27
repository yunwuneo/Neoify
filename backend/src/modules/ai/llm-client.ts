import { AppError } from '../../middleware/error-handler.js';

export interface LLMChatMessage {
  role: 'system' | 'user' | 'assistant';
  content: string;
}

export interface LLMCompletionResult {
  content: string;
  model: string;
}

export interface LLMClient {
  readonly isConfigured: boolean;
  readonly modelName: string;
  completeJSON(messages: LLMChatMessage[], temperature?: number): Promise<LLMCompletionResult>;
}

export class OpenAICompatibleLLMClient implements LLMClient {
  private readonly baseUrl: string | null;
  private readonly apiKey: string | null;
  public readonly modelName: string;
  private readonly timeoutMs: number;

  constructor(options: {
    baseUrl?: string | null;
    apiKey?: string | null;
    model?: string;
    timeoutMs?: number;
  }) {
    this.baseUrl = options.baseUrl?.trim().replace(/\/+$/, '') || null;
    this.apiKey = options.apiKey?.trim() || null;
    this.modelName = options.model?.trim() || 'gpt-4.1-mini';
    this.timeoutMs = options.timeoutMs ?? 45_000;
  }

  get isConfigured(): boolean {
    return Boolean(this.baseUrl && this.apiKey);
  }

  async completeJSON(
    messages: LLMChatMessage[],
    temperature = 0.7
  ): Promise<LLMCompletionResult> {
    if (!this.isConfigured || !this.baseUrl || !this.apiKey) {
      throw new AppError(
        503,
        'AI_NOT_CONFIGURED',
        'AI Music Assistant is not configured on this server. Set AI_BASE_URL and AI_API_KEY in backend/.env.'
      );
    }

    const endpoint = this.baseUrl.endsWith('/chat/completions')
      ? this.baseUrl
      : `${this.baseUrl}/chat/completions`;

    let response: Response;
    try {
      response = await fetch(endpoint, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer ${this.apiKey}`,
        },
        body: JSON.stringify({
          model: this.modelName,
          temperature,
          response_format: { type: 'json_object' },
          messages,
        }),
        signal: AbortSignal.timeout(this.timeoutMs),
      });
    } catch (error) {
      const detail = error instanceof Error ? error.message : 'Network error';
      throw new AppError(502, 'AI_UPSTREAM_ERROR', `Failed to reach AI provider: ${detail}`);
    }

    if (!response.ok) {
      const errText = (await response.text().catch(() => '')).slice(0, 300);
      throw new AppError(
        502,
        'AI_UPSTREAM_ERROR',
        `AI provider returned HTTP ${response.status}${errText ? `: ${errText}` : ''}`
      );
    }

    const payload = (await response.json()) as {
      model?: string;
      choices?: Array<{ message?: { content?: string } }>;
    };
    const content = payload.choices?.[0]?.message?.content?.trim();
    if (!content) {
      throw new AppError(502, 'AI_EMPTY_RESPONSE', 'AI provider returned an empty completion.');
    }

    return {
      content,
      model: payload.model?.trim() || this.modelName,
    };
  }
}

export function extractJSONObject(rawText: string): unknown {
  const trimmed = rawText.trim();
  const fenced = trimmed.match(/```(?:json)?\s*([\s\S]*?)```/i);
  const candidate = fenced?.[1]?.trim() ?? trimmed;
  try {
    return JSON.parse(candidate);
  } catch {
    const start = candidate.indexOf('{');
    const end = candidate.lastIndexOf('}');
    if (start !== -1 && end > start) {
      return JSON.parse(candidate.slice(start, end + 1));
    }
    throw new AppError(502, 'AI_INVALID_JSON', 'AI response did not contain valid JSON.');
  }
}
