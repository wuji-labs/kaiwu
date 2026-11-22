import type { ImageSourcePropType } from 'react-native';
import type { UnistylesThemes } from 'react-native-unistyles';

import { DEFAULT_AGENT_ID, type AgentId } from './registryCore';

import { PI_UI } from '@/agents/providers/pi/ui';
import { CLAUDE_UI } from '@/agents/providers/claude/ui';
import { CODEX_UI } from '@/agents/providers/codex/ui';
import { GEMINI_UI } from '@/agents/providers/gemini/ui';
import { CUSTOM_ACP_UI } from '@/agents/providers/customAcp/ui';

export type AgentIconSvgXmlResolver = (
    theme: UnistylesThemes[keyof UnistylesThemes],
) => string;

export type AgentUiConfig = Readonly<{
    id: AgentId;
    icon: ImageSourcePropType | null;
    svgIconXml: AgentIconSvgXmlResolver | null;
    /**
     * Visual scaling for small list/picker icons (for example backend picker rows).
     * Some marks have more inherent whitespace than others; this keeps them visually consistent.
     */
    pickerIconScale?: number;
    /**
     * Optional tint for the icon (Codex icon is monochrome and should match text color).
     */
    tintColor: ((theme: UnistylesThemes[keyof UnistylesThemes]) => string) | null;
    /**
     * Avatar overlay sizing tweaks.
     */
    avatarOverlay: Readonly<{
        circleScale: number; // relative to avatar size
        iconScale: (params: { size: number }) => number; // absolute px derived from avatar size
    }>;
    /**
     * Text glyph used in compact CLI/profile compatibility indicators.
     */
    cliGlyph: string;
}>;

export const AGENTS_UI: Readonly<Record<AgentId, AgentUiConfig>> = Object.freeze({
    pi: PI_UI,
    claude: CLAUDE_UI,
    codex: CODEX_UI,
    gemini: GEMINI_UI,
    customAcp: CUSTOM_ACP_UI,
});

function getAgentUiConfig(agentId: AgentId): AgentUiConfig {
    const config = (AGENTS_UI as Partial<Record<AgentId, AgentUiConfig>>)[agentId];
    return config ?? AGENTS_UI[DEFAULT_AGENT_ID];
}

export function getAgentIconSource(agentId: AgentId): ImageSourcePropType | null {
    return getAgentUiConfig(agentId).icon;
}

export function getAgentIconSvgXml(
    agentId: AgentId,
    theme: UnistylesThemes[keyof UnistylesThemes],
): string | null {
    const resolveSvgXml = getAgentUiConfig(agentId).svgIconXml;
    return resolveSvgXml ? resolveSvgXml(theme) : null;
}

export function getAgentIconTintColor(agentId: AgentId, theme: UnistylesThemes[keyof UnistylesThemes]): string | undefined {
    const tint = getAgentUiConfig(agentId).tintColor;
    if (!tint) return undefined;
    return tint(theme);
}

export function getAgentPickerIconScale(agentId: AgentId): number {
    const cfg = getAgentUiConfig(agentId);
    return cfg.pickerIconScale ?? 1;
}

export function getAgentAvatarOverlaySizes(agentId: AgentId, size: number): { circleSize: number; iconSize: number } {
    const cfg = getAgentUiConfig(agentId);
    const circleSize = Math.round(size * cfg.avatarOverlay.circleScale);
    const iconSize = cfg.avatarOverlay.iconScale({ size });
    return { circleSize, iconSize };
}

export function getAgentCliGlyph(agentId: AgentId): string {
    return getAgentUiConfig(agentId).cliGlyph;
}
