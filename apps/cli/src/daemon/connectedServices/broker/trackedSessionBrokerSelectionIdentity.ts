import {
  HAPPIER_SESSION_CONNECTED_SERVICE_BROKER_SELECTION_IDENTITY_ENV_KEY,
  readSessionConnectedServiceBrokerSelectionIdentity,
} from '@/agent/runtime/sessionConnectedServiceBrokerSelectionIdentityEnv';
import type { TrackedSession } from '@/daemon/types';
import { PI_BROKER_SELECTION_IDENTITY_ENV } from '@/backends/pi/brokerExtension';

const LEGACY_PROVIDER_BROKER_SELECTION_IDENTITY_ENV_KEYS = [
  PI_BROKER_SELECTION_IDENTITY_ENV,
] as const;

export function readTrackedSessionBrokerSelectionIdentity(tracked: Pick<
  TrackedSession,
  'happySessionMetadataFromLocalWebhook' | 'spawnOptions'
>): string | null {
  const currentIdentity = readSessionConnectedServiceBrokerSelectionIdentity(
    tracked.happySessionMetadataFromLocalWebhook?.connectedServiceBrokerSelectionIdentityV1,
  ) ?? readSessionConnectedServiceBrokerSelectionIdentity(
    tracked.spawnOptions?.environmentVariables?.[
      HAPPIER_SESSION_CONNECTED_SERVICE_BROKER_SELECTION_IDENTITY_ENV_KEY
    ],
  );
  if (currentIdentity) return currentIdentity;

  for (const envKey of LEGACY_PROVIDER_BROKER_SELECTION_IDENTITY_ENV_KEYS) {
    const legacyIdentity = readSessionConnectedServiceBrokerSelectionIdentity(
      tracked.spawnOptions?.environmentVariables?.[envKey],
    );
    if (legacyIdentity) return legacyIdentity;
  }
  return null;
}
