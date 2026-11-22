import { z } from 'zod';

import { PI_BROKER_PROVIDERS } from '@/backends/pi/brokerExtension/piBrokerExtensionEnv';

const BROKER_LOAD_HANDSHAKE_PROVIDERS = [...PI_BROKER_PROVIDERS] as const;
type BrokerLoadHandshakeProvider = (typeof BROKER_LOAD_HANDSHAKE_PROVIDERS)[number];

const BrokerLoadHandshakeProviderSchema: z.ZodType<BrokerLoadHandshakeProvider> = z.enum(
  [...BROKER_LOAD_HANDSHAKE_PROVIDERS] as [BrokerLoadHandshakeProvider, ...BrokerLoadHandshakeProvider[]],
);

export const BROKER_LOADED_STATUS_PATH = '/connected-service-auth/broker/loaded-status';

export const BrokerLoadHandshakeRuntimeKindSchema = z.enum([
  'pi_rpc_process',
]);
export type BrokerLoadHandshakeRuntimeKind = z.infer<typeof BrokerLoadHandshakeRuntimeKindSchema>;

function isExactRuntimeSelectionIdentity(
  _runtimeKind: BrokerLoadHandshakeRuntimeKind,
  selectionIdentity: string,
): boolean {
  const prefix = 'pi|';
  return selectionIdentity.startsWith(prefix) && selectionIdentity.length > prefix.length;
}

const BrokerLoadHandshakeBaseRequestSchema = z.object({
  runtimeKind: BrokerLoadHandshakeRuntimeKindSchema,
  selectionIdentity: z.string().trim().min(1).max(4_096),
  loadNonce: z.string().trim().min(1).max(256),
  providers: z.array(BrokerLoadHandshakeProviderSchema)
    .min(1)
    .max(BROKER_LOAD_HANDSHAKE_PROVIDERS.length),
  pluginVersion: z.string().trim().min(1).max(64),
}).strict();

function addRuntimeKindSelectionIdentityIssue(
  value: Readonly<{
    runtimeKind: BrokerLoadHandshakeRuntimeKind;
    selectionIdentity: string;
  }>,
  context: z.RefinementCtx,
): void {
  if (isExactRuntimeSelectionIdentity(value.runtimeKind, value.selectionIdentity)) return;
  context.addIssue({
    code: z.ZodIssueCode.custom,
    path: ['selectionIdentity'],
    message: 'Selection identity does not match the broker runtime kind',
  });
}

export const BrokerLoadHandshakeRequestSchema =
  BrokerLoadHandshakeBaseRequestSchema.extend({
    processPid: z.number().int().positive().max(Number.MAX_SAFE_INTEGER),
  }).strict().superRefine(addRuntimeKindSelectionIdentityIssue);

export const BrokerLoadHandshakeStatusRequestSchema =
  BrokerLoadHandshakeBaseRequestSchema.superRefine(addRuntimeKindSelectionIdentityIssue);

export type BrokerLoadHandshakeKey = Readonly<{
  runtimeKind: BrokerLoadHandshakeRuntimeKind;
  selectionIdentity: string;
  loadNonce: string;
  providers: readonly string[];
  pluginVersion: string;
}>;

export type BrokerLoadHandshakeObservation = Readonly<{
  runtimeKind: BrokerLoadHandshakeRuntimeKind;
  selectionIdentity: string;
  loadNonce: string;
  providers: readonly BrokerLoadHandshakeProvider[];
  pluginVersion: string;
  processPid: number;
  observedAtMs: number;
}>;

type HandshakeRecord = Readonly<{
  observedAtMs: number;
  providers: readonly BrokerLoadHandshakeProvider[];
  pluginVersion: string;
  processPid: number;
  runtimeKind: BrokerLoadHandshakeRuntimeKind;
  conflicted: boolean;
}>;

const MAX_DAEMON_HANDSHAKE_RECORDS = 1_024;
const handshakesByIdentityAndNonce = new Map<string, HandshakeRecord>();

function enforceHandshakeRegistryBound(): void {
  while (handshakesByIdentityAndNonce.size > MAX_DAEMON_HANDSHAKE_RECORDS) {
    const oldestKey = handshakesByIdentityAndNonce.keys().next().value;
    if (typeof oldestKey !== 'string') return;
    handshakesByIdentityAndNonce.delete(oldestKey);
  }
}

function normalizeHandshakeKey(
  input: Pick<BrokerLoadHandshakeKey, 'selectionIdentity' | 'loadNonce'>,
): string | null {
  const identity = input.selectionIdentity.trim();
  const nonce = input.loadNonce.trim();
  if (!identity || !nonce) return null;
  return `${identity}\0${nonce}`;
}

function normalizeProviders(providers: readonly string[]): readonly BrokerLoadHandshakeProvider[] {
  return [...new Set(
    providers
      .map((provider) => provider.trim())
      .filter((provider): provider is BrokerLoadHandshakeProvider =>
        BROKER_LOAD_HANDSHAKE_PROVIDERS.some((candidate) => candidate === provider)),
  )].sort();
}

function haveExactProviders(actual: readonly string[], expected: readonly string[]): boolean {
  const normalizedActual = normalizeProviders(actual);
  const normalizedExpected = normalizeProviders(expected);
  return normalizedActual.length === normalizedExpected.length
    && normalizedActual.every((provider, index) => provider === normalizedExpected[index]);
}

export function recordBrokerLoadHandshake(
  request: Readonly<{
    runtimeKind: BrokerLoadHandshakeRuntimeKind;
    selectionIdentity: string;
    loadNonce: string;
    providers: readonly string[];
    pluginVersion: string;
    processPid: number;
  }>,
  nowMs: number = Date.now(),
): void {
  const key = normalizeHandshakeKey(request);
  if (!key) return;
  const pluginVersion = request.pluginVersion.trim();
  const providers = normalizeProviders(request.providers);
  if (!pluginVersion || providers.length === 0 || !Number.isInteger(request.processPid) || request.processPid <= 0) {
    return;
  }
  const existing = handshakesByIdentityAndNonce.get(key);
  if (existing) {
    const conflicted = existing.conflicted
      || existing.runtimeKind !== request.runtimeKind
      || existing.pluginVersion !== pluginVersion
      || existing.processPid !== request.processPid;
    handshakesByIdentityAndNonce.delete(key);
    handshakesByIdentityAndNonce.set(key, {
      observedAtMs: Math.max(existing.observedAtMs, nowMs),
      providers: normalizeProviders([...existing.providers, ...providers]),
      pluginVersion: existing.pluginVersion,
      processPid: existing.processPid,
      runtimeKind: existing.runtimeKind,
      conflicted,
    });
    enforceHandshakeRegistryBound();
    return;
  }
  handshakesByIdentityAndNonce.set(key, {
    observedAtMs: nowMs,
    providers,
    pluginVersion,
    processPid: request.processPid,
    runtimeKind: request.runtimeKind,
    conflicted: false,
  });
  enforceHandshakeRegistryBound();
}

export function readBrokerLoadHandshakeObservation(
  keyInput: BrokerLoadHandshakeKey,
): BrokerLoadHandshakeObservation | null {
  const key = normalizeHandshakeKey(keyInput);
  if (!key) return null;
  const record = handshakesByIdentityAndNonce.get(key);
  if (!record || record.conflicted) return null;
  if (record.runtimeKind !== keyInput.runtimeKind) return null;
  if (record.pluginVersion !== keyInput.pluginVersion.trim()) return null;
  if (!haveExactProviders(record.providers, keyInput.providers)) return null;
  return {
    runtimeKind: record.runtimeKind,
    selectionIdentity: keyInput.selectionIdentity.trim(),
    loadNonce: keyInput.loadNonce.trim(),
    providers: [...record.providers],
    pluginVersion: record.pluginVersion,
    processPid: record.processPid,
    observedAtMs: record.observedAtMs,
  };
}

export function resetBrokerLoadHandshakesForTests(): void {
  handshakesByIdentityAndNonce.clear();
}
