import AppKit
import MonitorCore
import SwiftUI

/// 应用内置的 4 套主题（两套深色 + 两套浅色）。
///
/// `rawValue` 作为持久化标识存入 `UserDefaults`，不要随意修改。
enum AppTheme: String, CaseIterable, Identifiable, Sendable {
    case forestDark
    case midnightDark
    case mistLight
    case warmLight

    var id: String { rawValue }

    var isDark: Bool {
        switch self {
        case .forestDark, .midnightDark: return true
        case .mistLight, .warmLight: return false
        }
    }

    var colorScheme: ColorScheme {
        isDark ? .dark : .light
    }

    var nsAppearance: NSAppearance? {
        NSAppearance(named: isDark ? .darkAqua : .aqua)
    }

    func displayName(_ loc: Localization) -> String {
        switch self {
        case .forestDark: return loc.t(.themeForestDark)
        case .midnightDark: return loc.t(.themeMidnightDark)
        case .mistLight: return loc.t(.themeMistLight)
        case .warmLight: return loc.t(.themeWarmLight)
        }
    }

    var displayName: String {
        switch self {
        case .forestDark: return Strings.current(.themeForestDark)
        case .midnightDark: return Strings.current(.themeMidnightDark)
        case .mistLight: return Strings.current(.themeMistLight)
        case .warmLight: return Strings.current(.themeWarmLight)
        }
    }

    /// 设置页主题预览用的 3 色样本（背景、卡片、强调色）。
    var swatchColors: [Color] {
        let p = palette
        return [p.background, p.card, p.accent]
    }

    var palette: ThemePalette {
        switch self {
        case .forestDark:
            return ThemePalette(
                background: Color(red: 0.118, green: 0.160, blue: 0.145),
                card: Color(red: 0.165, green: 0.216, blue: 0.188),
                cardElevated: Color(red: 0.195, green: 0.255, blue: 0.220),
                selectedStart: Color(red: 0.161, green: 0.239, blue: 0.188),
                selectedEnd: Color(red: 0.145, green: 0.204, blue: 0.165),
                selectedBorder: Color(red: 0.267, green: 0.435, blue: 0.341),
                inputBg: Color(red: 0.133, green: 0.192, blue: 0.161),
                headerTop: Color(red: 0.141, green: 0.200, blue: 0.169),
                headerBottom: Color(red: 0.125, green: 0.169, blue: 0.149),
                footerTop: Color(red: 0.125, green: 0.173, blue: 0.145),
                footerBottom: Color(red: 0.114, green: 0.153, blue: 0.133),
                line: Color(red: 0.220, green: 0.290, blue: 0.243),
                ink: Color(red: 0.929, green: 0.957, blue: 0.933),
                muted: Color(red: 0.663, green: 0.737, blue: 0.682),
                dim: Color(red: 0.580, green: 0.640, blue: 0.610),
                faint: Color(red: 0.500, green: 0.580, blue: 0.525),
                accent: Color(red: 0.557, green: 0.847, blue: 0.702),
                accentSecondary: Color(red: 0.247, green: 0.663, blue: 0.627),
                accentOnFill: Color(red: 0.078, green: 0.208, blue: 0.122),
                blue: Color(red: 0.520, green: 0.750, blue: 0.920),
                amber: Color(red: 0.960, green: 0.780, blue: 0.520),
                danger: Color(red: 0.930, green: 0.490, blue: 0.450),
                rowHover: Color.white.opacity(0.07),
                badgeBg: Color.white.opacity(0.08),
                badgeFg: Color.white.opacity(0.82),
                ringTrack: Color.white.opacity(0.12),
                pillBg: Color(red: 0.125, green: 0.177, blue: 0.153),
                pillActiveBg: Color(red: 0.210, green: 0.294, blue: 0.247),
                pillActiveFg: Color(red: 0.918, green: 0.969, blue: 0.933)
            )
        case .midnightDark:
            return ThemePalette(
                background: Color(red: 0.098, green: 0.118, blue: 0.165),
                card: Color(red: 0.137, green: 0.165, blue: 0.227),
                cardElevated: Color(red: 0.165, green: 0.198, blue: 0.268),
                selectedStart: Color(red: 0.150, green: 0.210, blue: 0.305),
                selectedEnd: Color(red: 0.130, green: 0.180, blue: 0.260),
                selectedBorder: Color(red: 0.310, green: 0.510, blue: 0.740),
                inputBg: Color(red: 0.112, green: 0.137, blue: 0.192),
                headerTop: Color(red: 0.122, green: 0.149, blue: 0.208),
                headerBottom: Color(red: 0.106, green: 0.129, blue: 0.180),
                footerTop: Color(red: 0.110, green: 0.133, blue: 0.184),
                footerBottom: Color(red: 0.094, green: 0.114, blue: 0.157),
                line: Color(red: 0.210, green: 0.255, blue: 0.340),
                ink: Color(red: 0.925, green: 0.945, blue: 0.980),
                muted: Color(red: 0.660, green: 0.715, blue: 0.810),
                dim: Color(red: 0.585, green: 0.640, blue: 0.735),
                faint: Color(red: 0.495, green: 0.550, blue: 0.645),
                accent: Color(red: 0.430, green: 0.780, blue: 0.960),
                accentSecondary: Color(red: 0.460, green: 0.580, blue: 0.950),
                accentOnFill: Color(red: 0.060, green: 0.135, blue: 0.215),
                blue: Color(red: 0.580, green: 0.680, blue: 0.980),
                amber: Color(red: 0.960, green: 0.780, blue: 0.480),
                danger: Color(red: 0.950, green: 0.480, blue: 0.500),
                rowHover: Color.white.opacity(0.07),
                badgeBg: Color.white.opacity(0.09),
                badgeFg: Color.white.opacity(0.84),
                ringTrack: Color.white.opacity(0.13),
                pillBg: Color(red: 0.112, green: 0.137, blue: 0.192),
                pillActiveBg: Color(red: 0.200, green: 0.255, blue: 0.365),
                pillActiveFg: Color(red: 0.935, green: 0.960, blue: 1.000)
            )
        case .mistLight:
            return ThemePalette(
                background: Color(red: 0.933, green: 0.953, blue: 0.945),
                card: Color(red: 0.988, green: 0.996, blue: 0.992),
                cardElevated: Color(red: 0.960, green: 0.978, blue: 0.970),
                selectedStart: Color(red: 0.875, green: 0.945, blue: 0.914),
                selectedEnd: Color(red: 0.905, green: 0.960, blue: 0.933),
                selectedBorder: Color(red: 0.180, green: 0.580, blue: 0.430),
                inputBg: Color(red: 0.965, green: 0.980, blue: 0.973),
                headerTop: Color(red: 0.976, green: 0.988, blue: 0.984),
                headerBottom: Color(red: 0.949, green: 0.969, blue: 0.961),
                footerTop: Color(red: 0.960, green: 0.976, blue: 0.969),
                footerBottom: Color(red: 0.937, green: 0.957, blue: 0.949),
                line: Color(red: 0.835, green: 0.875, blue: 0.855),
                ink: Color(red: 0.098, green: 0.145, blue: 0.125),
                muted: Color(red: 0.345, green: 0.420, blue: 0.388),
                dim: Color(red: 0.390, green: 0.460, blue: 0.428),
                faint: Color(red: 0.465, green: 0.535, blue: 0.502),
                accent: Color(red: 0.094, green: 0.525, blue: 0.365),
                accentSecondary: Color(red: 0.086, green: 0.445, blue: 0.475),
                accentOnFill: Color(red: 0.985, green: 0.995, blue: 0.990),
                blue: Color(red: 0.165, green: 0.455, blue: 0.785),
                amber: Color(red: 0.765, green: 0.465, blue: 0.080),
                danger: Color(red: 0.780, green: 0.220, blue: 0.220),
                rowHover: Color.black.opacity(0.045),
                badgeBg: Color.black.opacity(0.06),
                badgeFg: Color(red: 0.180, green: 0.240, blue: 0.215),
                ringTrack: Color.black.opacity(0.09),
                pillBg: Color(red: 0.895, green: 0.925, blue: 0.914),
                pillActiveBg: Color(red: 0.992, green: 0.998, blue: 0.996),
                pillActiveFg: Color(red: 0.098, green: 0.145, blue: 0.125)
            )
        case .warmLight:
            return ThemePalette(
                background: Color(red: 0.957, green: 0.941, blue: 0.914),
                card: Color(red: 0.996, green: 0.990, blue: 0.976),
                cardElevated: Color(red: 0.975, green: 0.962, blue: 0.938),
                selectedStart: Color(red: 0.980, green: 0.925, blue: 0.885),
                selectedEnd: Color(red: 0.990, green: 0.948, blue: 0.915),
                selectedBorder: Color(red: 0.760, green: 0.370, blue: 0.220),
                inputBg: Color(red: 0.984, green: 0.974, blue: 0.956),
                headerTop: Color(red: 0.988, green: 0.980, blue: 0.965),
                headerBottom: Color(red: 0.965, green: 0.951, blue: 0.926),
                footerTop: Color(red: 0.976, green: 0.964, blue: 0.941),
                footerBottom: Color(red: 0.957, green: 0.941, blue: 0.914),
                line: Color(red: 0.875, green: 0.848, blue: 0.805),
                ink: Color(red: 0.165, green: 0.141, blue: 0.122),
                muted: Color(red: 0.420, green: 0.375, blue: 0.335),
                dim: Color(red: 0.460, green: 0.415, blue: 0.375),
                faint: Color(red: 0.535, green: 0.488, blue: 0.445),
                accent: Color(red: 0.765, green: 0.335, blue: 0.175),
                accentSecondary: Color(red: 0.640, green: 0.420, blue: 0.140),
                accentOnFill: Color(red: 0.996, green: 0.990, blue: 0.980),
                blue: Color(red: 0.215, green: 0.435, blue: 0.675),
                amber: Color(red: 0.745, green: 0.455, blue: 0.075),
                danger: Color(red: 0.785, green: 0.210, blue: 0.200),
                rowHover: Color.black.opacity(0.040),
                badgeBg: Color.black.opacity(0.06),
                badgeFg: Color(red: 0.220, green: 0.190, blue: 0.165),
                ringTrack: Color.black.opacity(0.09),
                pillBg: Color(red: 0.915, green: 0.892, blue: 0.855),
                pillActiveBg: Color(red: 0.998, green: 0.994, blue: 0.985),
                pillActiveFg: Color(red: 0.165, green: 0.141, blue: 0.122)
            )
        }
    }
}

struct ThemePalette: Sendable {
    let background: Color
    let card: Color
    let cardElevated: Color
    let selectedStart: Color
    let selectedEnd: Color
    let selectedBorder: Color
    let inputBg: Color
    let headerTop: Color
    let headerBottom: Color
    let footerTop: Color
    let footerBottom: Color
    let line: Color
    let ink: Color
    let muted: Color
    let dim: Color
    let faint: Color
    let accent: Color
    let accentSecondary: Color
    let accentOnFill: Color
    let blue: Color
    let amber: Color
    let danger: Color
    let rowHover: Color
    let badgeBg: Color
    let badgeFg: Color
    let ringTrack: Color
    let pillBg: Color
    let pillActiveBg: Color
    let pillActiveFg: Color
}

private struct AppThemeKey: EnvironmentKey {
    static let defaultValue: AppTheme = .forestDark
}

extension EnvironmentValues {
    var appTheme: AppTheme {
        get { self[AppThemeKey.self] }
        set { self[AppThemeKey.self] = newValue }
    }
}

/// 监听 `MonitorStore.theme`，为子树注入当前主题和色彩外观。
struct ThemedRoot<Content: View>: View {
    @ObservedObject var store: MonitorStore
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .environment(\.appTheme, store.theme)
            .preferredColorScheme(store.theme.colorScheme)
    }
}

/// 卸载页与启动项页共用的搜索框：带聚焦高亮、一键清除，支持外部控制焦点（如 ⌘F）。
struct ThemedSearchField: View {
    let placeholder: String
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    var width: CGFloat = 260
    @Environment(\.appTheme) private var theme
    @Environment(\.localization) private var loc

    var body: some View {
        let p = theme.palette
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(focused.wrappedValue ? p.accent : p.faint)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(p.ink)
                .focused(focused)
                .frame(maxWidth: .infinity)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(p.faint)
                }
                .buttonStyle(.plain)
                .help(loc.t(.clearSearch))
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 11).padding(.vertical, 7)
        .frame(width: width)
        .background(p.inputBg, in: RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(focused.wrappedValue ? p.accent.opacity(0.75) : p.line, lineWidth: 1)
        )
        .animation(.easeOut(duration: 0.15), value: focused.wrappedValue)
        .animation(.easeOut(duration: 0.12), value: text.isEmpty)
    }
}

/// 卸载页与启动项页共用的刷新按钮：加载中显示指示器，完成后短暂打勾确认。
struct ThemedRefreshButton: View {
    let loading: Bool
    let hasItems: Bool
    let helpLoading: String
    let helpIdle: String
    let action: () -> Void

    @Environment(\.appTheme) private var theme
    @State private var triggered = false
    @State private var succeeded = false

    var body: some View {
        let p = theme.palette
        Button {
            triggered = true
            action()
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 9)
                    .fill(p.card)
                RoundedRectangle(cornerRadius: 9)
                    .stroke(loading ? p.accent.opacity(0.6) : p.line, lineWidth: 1)
                if loading {
                    ProgressView().controlSize(.small)
                        .tint(p.accent)
                } else if succeeded {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(p.accent)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(p.faint)
                }
            }
            .frame(width: 32, height: 32)
            .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .disabled(loading)
        .animation(.easeInOut(duration: 0.25), value: succeeded)
        .onChange(of: loading) { _, isLoading in
            if isLoading {
                succeeded = false
            } else if triggered && hasItems {
                triggered = false
                succeeded = true
                Task {
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    succeeded = false
                }
            }
        }
        .help(loading ? helpLoading : helpIdle)
    }
}
