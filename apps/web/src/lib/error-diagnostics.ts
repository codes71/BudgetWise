import type { Provider } from '@/ai/provider-policy';

const accountCodes = new Set([
  'insufficient_quota', 'credit_balance_exhausted', 'billing_not_active',
  'api_key_spend_limit_exceeded', 'project_spend_limit_exceeded', 'organization_spend_limit_exceeded',
]);
const providerCodes = new Set([
  ...accountCodes, 'rate_limit_exceeded', 'slow_down', 'server_is_overloaded',
  'model_not_found', 'invalid_api_key',
]);

type Diagnostic = { kind: string; status?: number; provider?: Provider; code?: string };

/** Preserve only bounded metadata across the SDK boundary. Never retain the original exception or its cause. */
export class ProviderFailure extends Error {
  readonly diagnostic: Readonly<Diagnostic>;

  constructor(summary: string, provider: Provider, error: unknown) {
    super(summary);
    const { kind, status } = errorDiagnostics(error);
    const code = error && typeof error === 'object' && 'code' in error ? error.code : undefined;
    this.diagnostic = Object.freeze({
      kind, provider,
      ...(status !== undefined ? { status } : {}),
      ...(typeof code === 'string' && providerCodes.has(code) ? { code } : {}),
    });
  }

  get accountBlocked(): boolean {
    const { status, code } = this.diagnostic;
    return status === 401 || status === 403 || (status === 429 && !!code && accountCodes.has(code));
  }
}

/** Only fixed classifications and HTTP status codes may cross into operational logs. */
export function errorDiagnostics(error: unknown): Diagnostic {
  if (error instanceof ProviderFailure) return error.diagnostic;
  const record = error !== null && typeof error === 'object'
    ? error as { name?: unknown; status?: unknown }
    : {};
  const status = typeof record.status === 'number' && Number.isInteger(record.status)
    && record.status >= 400 && record.status <= 599 ? record.status : undefined;
  const kinds: Record<string, string> = {
    AbortError: 'cancelled', APIUserAbortError: 'cancelled',
    TimeoutError: 'timeout', APIConnectionTimeoutError: 'timeout', DeadlineError: 'timeout',
    APIConnectionError: 'connection', RefusalError: 'refusal', ZodError: 'validation', SyntaxError: 'validation',
  };
  const kind = typeof record.name === 'string' && Object.hasOwn(kinds, record.name)
    ? kinds[record.name] : status ? 'http' : 'unexpected';
  return { kind, ...(status === undefined ? {} : { status }) };
}

export function errorSummary(error: unknown): string {
  const { kind, status } = errorDiagnostics(error);
  return status === undefined ? kind : `${kind} ${status}`;
}
