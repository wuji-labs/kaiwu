// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import Foundation
import SwiftUI
import WidgetKit

#if canImport(ActivityKit)
import ActivityKit

/// 灵动岛（Compact / Minimal / Expanded）与锁屏实况窗。
@available(iOS 16.2, *)
struct KaiwuLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: KaiwuTaskAttributes.self) { context in
            KaiwuLockScreenLiveActivityView(context: context)
                .activityBackgroundTint(Color(red: 0.05, green: 0.055, blue: 0.08).opacity(0.95))
                .activitySystemActionForegroundColor(Color(red: 1.0, green: 0.353, blue: 0.149))
                .widgetURL(destinationURL(for: context.state))
        } dynamicIsland: { context in
            let accent = KaiwuLivePalette.accentColor(for: context.state)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 5) {
                        Image(systemName: context.state.status.sfSymbolName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(accent)
                        Text(context.state.status.displayLabel)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(accent)
                    }
                    .padding(.leading, 4)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 4) {
                        if let progress = context.state.progress {
                            Text("\(Int((progress * 100).rounded()))%")
                                .font(.system(size: 12, weight: .bold).monospacedDigit())
                                .foregroundColor(.white)
                        }
                        if context.state.activeSubagents > 0 {
                            HStack(spacing: 3) {
                                Image(systemName: "cpu")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("\(context.state.activeSubagents)")
                                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(accent.opacity(0.22))
                            .foregroundColor(accent)
                            .clipShape(Capsule())
                        }
                    }
                    .padding(.trailing, 4)
                }

                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 7) {
                        if !context.state.subtitle.isEmpty {
                            Text(context.state.subtitle)
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.76))
                                .lineLimit(2)
                        }

                        if let progress = context.state.progress {
                            ProgressView(value: progress)
                                .tint(accent)
                        } else {
                            Capsule()
                                .fill(accent.opacity(0.65))
                                .frame(height: 3)
                        }

                        if context.state.status.isApprovalRequired {
                            HStack(spacing: 6) {
                                Image(systemName: "hand.raised.fill")
                                    .font(.system(size: 11, weight: .bold))
                                Text("等待您的审批决策 · 轻点立即查看")
                                    .font(.system(size: 11.5, weight: .semibold))
                                Spacer(minLength: 0)
                            }
                            .foregroundColor(Color(red: 0.08, green: 0.06, blue: 0.03))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(accent)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        } else {
                            HStack {
                                Label("子代理 \(context.state.activeSubagents)", systemImage: "cpu")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(.white.opacity(0.68))
                                Spacer()
                                Text("无极开物")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(.white.opacity(0.45))
                            }
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.top, 2)
                }
            } compactLeading: {
                Image(systemName: context.state.status.sfSymbolName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(accent)
            } compactTrailing: {
                if context.state.status.isApprovalRequired {
                    Text("审批")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(accent)
                } else if let progress = context.state.progress {
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundColor(accent)
                } else if context.state.activeSubagents > 0 {
                    Text("\(context.state.activeSubagents)路")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundColor(accent)
                } else {
                    Circle()
                        .fill(accent)
                        .frame(width: 8, height: 8)
                }
            } minimal: {
                Image(systemName: context.state.status.sfSymbolName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(accent)
            }
            .widgetURL(destinationURL(for: context.state))
            .keylineTint(accent)
        }
    }

    private func destinationURL(for state: KaiwuTaskAttributes.ContentState) -> URL {
        state.status.isApprovalRequired ? KaiwuDeepLink.pendingApprovals : KaiwuDeepLink.openWorkspace
    }
}

@available(iOS 16.2, *)
private struct KaiwuLockScreenLiveActivityView: View {
    let context: ActivityViewContext<KaiwuTaskAttributes>

    var body: some View {
        let state = context.state
        let accent = KaiwuLivePalette.accentColor(for: state)
        let isApproval = state.status.isApprovalRequired

        VStack(alignment: .leading, spacing: 10) {
            // 顶部状态色带
            Capsule()
                .fill(accent)
                .frame(height: 3.5)

            HStack(alignment: .center, spacing: 8) {
                Image(systemName: state.status.sfSymbolName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(accent)

                Text(state.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)

                Spacer(minLength: 6)

                Text(state.status.displayLabel)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(isApproval ? Color(red: 0.08, green: 0.06, blue: 0.03) : accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(isApproval ? accent : accent.opacity(0.18))
                    .clipShape(Capsule())
            }

            if !state.subtitle.isEmpty {
                Text(state.subtitle)
                    .font(.system(size: 12.5))
                    .foregroundColor(.white.opacity(0.75))
                    .lineLimit(2)
            }

            if let progress = state.progress {
                HStack(spacing: 8) {
                    ProgressView(value: progress)
                        .tint(accent)
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundColor(.white.opacity(0.86))
                }
            }

            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    Image(systemName: "cpu")
                        .font(.system(size: 11, weight: .semibold))
                    Text("\(state.activeSubagents) 个子代理运行中")
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                }
                .foregroundColor(.white.opacity(0.68))

                Spacer(minLength: 6)

                if isApproval {
                    Text("需立即审批 · 轻点处理")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(accent)
                } else {
                    Text(state.updatedAt, style: .relative)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.48))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(isApproval ? accent.opacity(0.8) : Color.white.opacity(0.08), lineWidth: isApproval ? 1.5 : 0.75)
                .padding(2)
        )
    }
}

@available(iOS 16.2, *)
private enum KaiwuLivePalette {
    static let ember = Color(red: 1.0, green: 0.353, blue: 0.149)
    static let approvalAmber = Color(red: 1.0, green: 0.68, blue: 0.12)
    static let successEmerald = Color(red: 0.19, green: 0.82, blue: 0.45)
    static let failureCoral = Color(red: 1.0, green: 0.27, blue: 0.23)
    static let idleSteel = Color(red: 0.56, green: 0.62, blue: 0.69)

    static func accentColor(for state: KaiwuTaskAttributes.ContentState) -> Color {
        if let hex = state.accentHex, let custom = color(fromHex: hex) {
            return custom
        }
        switch state.status {
        case .running: return ember
        case .approval: return approvalAmber
        case .completed: return successEmerald
        case .failed: return failureCoral
        case .idle: return idleSteel
        }
    }

    private static func color(fromHex hex: String) -> Color? {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}
#endif
