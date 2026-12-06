import AppKit
import MonitorCore
import SwiftUI

struct ToastState: Equatable {
    let message: String
    let undoAction: (() -> Void)?

    static func == (lhs: ToastState, rhs: ToastState) -> Bool {
        lhs.message == rhs.message
    }
}

private struct PendingDeleteTarget {
    let item: HiddenFileItem
    let parentID: String?
}

struct HiddenFilesPanel: View {
    @StateObject private var model = HiddenFilesModel()
    @State private var selectedID: String?
    @State private var pendingDelete: PendingDeleteTarget?
    @State private var noteItem: HiddenFileItem?
    @State private var noteDraft = ""
    @State private var noteTagDraft: DotfileTagColor?
    @FocusState private var searchFocused: Bool
    @FocusState private var noteFocused: Bool
    @Environment(\.appTheme) private var theme
    @Environment(\.localization) private var loc
    var isActive = false

    private var p: ThemePalette { theme.palette }

    var body: some View {
        VStack(spacing: 0) {
            hero
            controlBar
            if !model.guideDismissed { guideBar }
            Divider().overlay(p.line)
            list
            Divider().overlay(p.line)
            footer
        }
        .background(p.background)
        .onAppear {
            if isActive && model.items.isEmpty { model.load() }
        }
        .onChange(of: isActive) { _, active in
            if active { model.load() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .focusHiddenFilesSearch)) { _ in
            if isActive { searchFocused = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: .refreshHiddenFiles)) { _ in
            if isActive { model.refresh(force: true) }
        }
        .onChange(of: model.sortOrder) { _, _ in model.persistDisplayState() }
        .onChange(of: model.filter) { _, _ in model.persistDisplayState() }
        .alert(loc.t(.operationFailedTitle), isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button(loc.t(.ok)) { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
        .overlay {
            if pendingDelete != nil || noteItem != nil || !model.batchCleanItems.isEmpty {
                modalScrim
            }
        }
        .overlay { deleteModal }
        .overlay { noteModal }
        .overlay { batchCleanModal }
        .overlay(alignment: .bottom) { toastView }
        .onExitCommand {
            pendingDelete = nil
            noteItem = nil
            model.cancelBatchClean()
        }
    }

    private var guideBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "lightbulb.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(p.accent)
                .frame(width: 24, height: 24)
                .background(p.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            guideRichText(loc.t(.hiddenFilesGuideText))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(p.ink.opacity(0.85))
                .lineLimit(2)
            Spacer(minLength: 8)
            Button(loc.t(.guideDismiss)) {
                withAnimation(.easeOut(duration: 0.2)) { model.dismissGuide() }
            }
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(p.accent)
            .padding(.horizontal, 11).padding(.vertical, 5)
            .background(p.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(p.accent.opacity(0.22), lineWidth: 1))
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(p.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(p.accent.opacity(0.20), lineWidth: 1))
        .padding(.horizontal, 24).padding(.bottom, 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(loc.t(.hiddenFilesGuideText))
    }

    private func guideRichText(_ raw: String) -> Text {
        let pencilParts = raw.components(separatedBy: "✏️")
        var result = Text("")
        for (i, part) in pencilParts.enumerated() {
            if i > 0 {
                result = result + Text(Image(systemName: "square.and.pencil")).foregroundStyle(p.accent)
            }
            let trashParts = part.components(separatedBy: "🗑")
            for (j, sub) in trashParts.enumerated() {
                if j > 0 {
                    result = result + Text(Image(systemName: "trash")).foregroundStyle(p.danger.opacity(0.85))
                }
                if !sub.isEmpty {
                    result = result + Text(sub)
                }
            }
        }
        return result
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(loc.t(.hiddenFilesHeroLabel)).font(.system(size: 11)).foregroundStyle(p.faint)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(ByteCountFormatter.string(fromByteCount: model.totalSize, countStyle: .file))
                            .font(.system(size: 34, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(LinearGradient(colors: [p.accent, p.accentSecondary], startPoint: .leading, endPoint: .trailing))
                            .accessibilityLabel(String(format: loc.t(.a11yTotalSize), ByteCountFormatter.string(fromByteCount: model.totalSize, countStyle: .file)))
                        Text(String(format: loc.t(.itemsCountFormat), model.items.count))
                            .font(.system(size: 11, weight: .bold)).foregroundStyle(p.accentOnFill)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(p.accent, in: Capsule())
                    }
                    Text(diskRatioText)
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(p.faint)
                }
                Spacer()
                ThemedSearchField(placeholder: loc.t(.searchHiddenFilesPlaceholder), text: $model.searchText, focused: $searchFocused, width: 240)
                CleanCacheButton(title: cleanButtonTitle) { model.prepareBatchClean() }
                ThemedRefreshButton(
                    loading: model.isScanning,
                    hasItems: !model.items.isEmpty,
                    helpLoading: loc.t(.scanningHelp),
                    helpIdle: loc.t(.refreshHelp)
                ) { model.refresh(force: true) }
            }
        }
        .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 4)
    }

    private var cleanButtonTitle: String {
        loc.t(.hiddenFilesCleanButton).replacingOccurrences(of: "🧹 ", with: "")
    }

    private var diskRatioText: String {
        let usedStr = ByteCountFormatter.string(fromByteCount: model.totalSize, countStyle: .file)
        guard model.homeDirectorySize > 0 else {
            return String(format: "%.1f%%", model.diskPercentage)
        }
        let homeStr = ByteCountFormatter.string(fromByteCount: model.homeDirectorySize, countStyle: .file)
        return "\(usedStr) / \(homeStr) (\(String(format: "%.1f%%", model.diskPercentage)))"
    }

    private var controlBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Text(String(format: loc.t(.statisticsSummary), model.filteredItems.count, ByteCountFormatter.string(fromByteCount: model.filteredTotalSize, countStyle: .file)))
                    .font(.system(size: 12))
                    .foregroundStyle(p.muted)
                if model.filteredCriticalCount > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10.5))
                        Text(String(format: loc.t(.criticalFilesBadge), model.filteredCriticalCount).replacingOccurrences(of: "⚠️ ", with: ""))
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(p.amber)
                }
            }
            Spacer()
            ForEach(HiddenFilesFilter.allCases, id: \.self) { option in
                filterPill(option)
            }
            TagFilterPill(selectedTag: $model.tagFilter, tagCounts: model.tagCounts)
            Rectangle()
                .fill(p.line)
                .frame(width: 1, height: 16)
                .padding(.horizontal, 4)
            ForEach(HiddenFilesSort.allCases, id: \.self) { option in
                sortPill(option)
            }
        }
        .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 8)
    }

    private func filterPill(_ option: HiddenFilesFilter) -> some View {
        let isSelected = model.filter == option
        let label = filterTitle(option).replacingOccurrences(of: "⚠️ ", with: "")
        return Button {
            model.filter = (model.filter == option && option != .all) ? .all : option
        } label: {
            HStack(spacing: 4) {
                if option == .critical {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(isSelected ? p.amber : p.amber.opacity(0.85))
                }
                Text(label)
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(isSelected ? p.pillActiveFg : p.muted)
            .padding(.horizontal, 11).padding(.vertical, 5)
            .background(isSelected ? p.pillActiveBg : p.pillBg, in: Capsule())
            .overlay(Capsule().stroke(isSelected ? p.line : .clear, lineWidth: 1))
        }.buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityLabel(filterTitle(option))
    }

    private func sortPill(_ option: HiddenFilesSort) -> some View {
        let isSelected = model.sortOrder == option
        let arrow = option == .name ? " ↑" : " ↓"
        return Button { model.sortOrder = option } label: {
            VStack(spacing: 1) {
                Text(sortTitle(option) + (isSelected ? arrow : ""))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isSelected ? p.accent : p.faint)
                Rectangle()
                    .fill(isSelected ? p.accent : .clear)
                    .frame(width: 16, height: 2)
            }
        }.buttonStyle(.plain)
            .padding(.horizontal, 4).padding(.vertical, 2)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityLabel(sortTitle(option))
    }

    private var list: some View {
        ThinScrollView {
            LazyVStack(spacing: 8) {
                ForEach(model.filteredItems) { item in
                    HiddenFileRow(
                        item: item,
                        model: model,
                        selectedID: $selectedID,
                        pendingDelete: $pendingDelete,
                        noteDraft: $noteDraft,
                        noteTagDraft: $noteTagDraft,
                        noteItem: $noteItem
                    )
                }
                if model.filteredItems.isEmpty && !model.isScanning {
                    VStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 32, weight: .light))
                            .foregroundStyle(p.faint.opacity(0.6))
                        Text(loc.t(.noMatchingHiddenFiles))
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(p.muted)
                        Text(loc.t(.noMatchingHiddenFilesHint))
                            .font(.system(size: 11.5))
                            .foregroundStyle(p.faint)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 52)
                }
                if model.isScanning && model.filteredItems.isEmpty {
                    ForEach(0..<6, id: \.self) { _ in
                        HiddenFileSkeletonRow()
                    }
                    Text(loc.t(.scanningHomeDirectory))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(p.muted)
                        .padding(.top, 6)
                }
            }
            .padding(18)
        }
    }

    private var footer: some View {
        HStack {
            Text(String(format: loc.t(.statisticsSummary), model.filteredItems.count, ByteCountFormatter.string(fromByteCount: model.filteredTotalSize, countStyle: .file)))
                .font(.system(size: 12)).foregroundStyle(p.muted)
            if let delta = deltaPresentation {
                Text(delta.text)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(delta.color)
                    .padding(.leading, 8)
            }
            Spacer()
            if let scannedAt = model.scannedAt {
                Text(String(format: loc.t(.lastScanLabel), scannedAt.formatted(date: .abbreviated, time: .shortened)))
                    .font(.system(size: 12)).foregroundStyle(p.faint)
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 10)
        .background(LinearGradient(colors: [p.footerTop, p.footerBottom], startPoint: .top, endPoint: .bottom))
    }

    @ViewBuilder private var deleteModal: some View {
        if let target = pendingDelete {
            let item = target.item
            let risk = deleteRiskStyle(item.riskLevel)
            let warnings = resolvedDeleteWarnings(for: item)
            let actionColor = item.riskLevel == .safe ? p.danger : risk.color
            VStack(alignment: .leading, spacing: 0) {
                // Header
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: risk.symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(risk.color)
                        .frame(width: 38, height: 38)
                        .background(risk.tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(risk.color.opacity(0.22), lineWidth: 1)
                        )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(deleteTitle(item))
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(item.riskLevel == .safe ? p.ink : risk.color)
                            .lineLimit(2)
                        if !item.note.isEmpty {
                            Text(item.note)
                                .font(.system(size: 11.5))
                                .foregroundStyle(p.muted)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 8)
                    ModalCloseButton { pendingDelete = nil }
                }
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 14)

                Divider().overlay(p.line)

                // Body
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: item.isDirectory ? "folder.fill" : "doc.text.fill")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(item.isDirectory ? p.blue : p.muted)
                            .frame(width: 34, height: 34)
                            .background((item.isDirectory ? p.blue : p.muted).opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(p.ink)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(model.displayPath(for: item))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(p.faint)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                            .font(.system(size: 12.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(p.ink)
                    }
                    .padding(11)
                    .background(p.inputBg, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(p.line, lineWidth: 1))

                    if item.riskLevel == .safe {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(p.accent)
                                .padding(.top, 1)
                            Text(safeDeleteNote(for: item))
                                .font(.system(size: 12))
                                .foregroundStyle(p.accent)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(p.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(p.accent.opacity(0.20), lineWidth: 1))
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(warnings, id: \.self) { warning in
                                HStack(alignment: .top, spacing: 7) {
                                    Image(systemName: "circle.fill")
                                        .font(.system(size: 4.5))
                                        .foregroundStyle(risk.color)
                                        .padding(.top, 5)
                                    Text(warning)
                                        .font(.system(size: 12))
                                        .foregroundStyle(item.riskLevel == .dangerous ? p.danger : p.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .padding(11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(risk.tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(risk.color.opacity(0.28), lineWidth: 1))
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 16)

                Divider().overlay(p.line)

                // Footer
                HStack(spacing: 8) {
                    Text(item.riskLevel == .safe ? loc.t(.deleteHintRecoverable) : loc.t(.deleteHintBackup))
                        .font(.system(size: 11))
                        .foregroundStyle(p.faint)
                    Spacer()
                    ModalActionButton(title: loc.t(.cancel), style: .secondary) {
                        pendingDelete = nil
                    }
                    ModalActionButton(
                        title: item.riskLevel == .dangerous ? loc.t(.confirmDangerousMove) : loc.t(.confirmMoveToTrash),
                        style: .solid(actionColor),
                        disabled: item.isProtected
                    ) {
                        withAnimation(.easeInOut(duration: 0.3)) {
                            model.delete(item: item, parentID: target.parentID)
                        }
                        pendingDelete = nil
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 13)
                .background(p.footerTop.opacity(0.65))
            }
            .frame(width: 460)
            .background(p.card)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(item.riskLevel == .dangerous ? p.danger.opacity(0.8) : p.line, lineWidth: item.riskLevel == .dangerous ? 1.5 : 1)
            )
            .shadow(color: .black.opacity(theme.isDark ? 0.45 : 0.14), radius: 24, y: 10)
            .shadow(color: .black.opacity(theme.isDark ? 0.25 : 0.06), radius: 4, y: 1)
            .accessibilityAddTraits(.isModal)
        }
    }

    private func safeDeleteNote(for item: HiddenFileItem) -> String {
        if item.name.lowercased() == ".ds_store" {
            return loc.t(.deleteSafeDSStoreNote)
        }
        if item.isSafeToClean {
            return loc.t(.deleteSafeCacheNote)
        }
        return loc.t(.deleteSafeGeneralNote)
    }

    private func resolvedDeleteWarnings(for item: HiddenFileItem) -> [String] {
        let bespoke = DotfileKnowledgeBase.deleteWarnings(for: item.name, language: Localization.currentLanguage)
        if !bespoke.isEmpty { return bespoke }
        switch item.riskLevel {
        case .dangerous, .protected:
            return [loc.t(.deleteDefaultDangerousWarning)]
        case .caution:
            return [loc.t(.deleteDefaultCautionWarning)]
        case .safe:
            return []
        }
    }

    @ViewBuilder private var batchCleanModal: some View {
        if !model.batchCleanItems.isEmpty {
            let totalBytes = model.batchCleanItems.reduce(0) { $0 + $1.size }
            let formattedTotal = ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
            VStack(alignment: .leading, spacing: 0) {
                // Header
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(p.accent)
                        .frame(width: 38, height: 38)
                        .background(p.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(p.accent.opacity(0.22), lineWidth: 1)
                        )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(loc.t(.batchCleanTitle))
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(p.ink)
                        Text(loc.t(.batchCleanSubtitle))
                            .font(.system(size: 11.5))
                            .foregroundStyle(p.muted)
                    }
                    Spacer(minLength: 8)
                    ModalCloseButton { model.cancelBatchClean() }
                }
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 14)

                Divider().overlay(p.line)

                // Body
                VStack(alignment: .leading, spacing: 12) {
                    ThinScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(model.batchCleanItems.enumerated()), id: \.element.id) { index, item in
                                HStack(spacing: 9) {
                                    Image(systemName: item.isDirectory ? "folder.fill" : "doc.text.fill")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(item.isDirectory ? p.blue : p.muted)
                                        .frame(width: 18)
                                    Text(item.name)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(p.ink)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(p.muted)
                                }
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                if index < model.batchCleanItems.count - 1 {
                                    Divider().overlay(p.line.opacity(0.6)).padding(.leading, 39)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 196)
                    .background(p.inputBg, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(p.line, lineWidth: 1))

                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12.5))
                        Text(String(format: loc.t(.batchCleanSummary), formattedTotal, model.batchCleanItems.count))
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(p.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(p.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(p.accent.opacity(0.20), lineWidth: 1))
                }
                .padding(.horizontal, 20).padding(.vertical, 16)

                Divider().overlay(p.line)

                // Footer
                HStack(spacing: 8) {
                    Spacer()
                    ModalActionButton(title: loc.t(.batchCleanCancel), style: .secondary) {
                        model.cancelBatchClean()
                    }
                    ModalActionButton(title: loc.t(.batchCleanConfirm), style: .accent) {
                        withAnimation(.easeInOut(duration: 0.3)) {
                            model.confirmBatchClean()
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 13)
                .background(p.footerTop.opacity(0.65))
            }
            .frame(width: 460)
            .background(p.card)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(p.line, lineWidth: 1))
            .shadow(color: .black.opacity(theme.isDark ? 0.45 : 0.14), radius: 24, y: 10)
            .shadow(color: .black.opacity(theme.isDark ? 0.25 : 0.06), radius: 4, y: 1)
            .accessibilityAddTraits(.isModal)
        }
    }

    private func deleteRiskStyle(_ level: DeleteRiskLevel) -> (color: Color, tint: Color, symbol: String) {
        switch level {
        case .safe: return (p.accent, p.accent.opacity(0.12), "trash.fill")
        case .caution: return (p.amber, p.amber.opacity(0.12), "exclamationmark.triangle.fill")
        case .dangerous, .protected: return (p.danger, p.danger.opacity(0.14), "exclamationmark.octagon.fill")
        }
    }

    private var modalScrim: some View {
        Color.black.opacity(theme.isDark ? 0.50 : 0.28)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture {
                pendingDelete = nil
                noteItem = nil
                model.cancelBatchClean()
            }
    }

    @ViewBuilder private var noteModal: some View {
        if let item = noteItem {
            VStack(alignment: .leading, spacing: 0) {
                // Header
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(p.accent)
                        .frame(width: 38, height: 38)
                        .background(p.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(p.accent.opacity(0.22), lineWidth: 1)
                        )
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(loc.t(.editNoteTitle)) · \(item.name)")
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(p.ink)
                            .lineLimit(1)
                        Text("~/\(item.name)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(p.faint)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    ModalCloseButton { noteItem = nil }
                }
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 14)

                Divider().overlay(p.line)

                // Body
                VStack(alignment: .leading, spacing: 14) {
                    TextField(loc.t(.editNoteTitle) + "…", text: $noteDraft, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(p.ink)
                        .lineLimit(4...6)
                        .focused($noteFocused)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
                        .background(p.inputBg, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(noteFocused ? p.accent.opacity(0.70) : p.line, lineWidth: noteFocused ? 1.25 : 1)
                        )
                        .shadow(color: p.accent.opacity(noteFocused ? 0.10 : 0), radius: 6, y: 1)

                    HStack(spacing: 10) {
                        Text(loc.t(.tagColorLabel))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(p.muted)
                        HStack(spacing: 8) {
                            ForEach(DotfileTagColor.allCases) { color in
                                let isSelected = noteTagDraft == color
                                Button {
                                    withAnimation(.easeOut(duration: 0.12)) {
                                        noteTagDraft = isSelected ? nil : color
                                    }
                                } label: {
                                    ZStack {
                                        Circle()
                                            .fill(color.swiftUIColor)
                                            .frame(width: 16, height: 16)
                                            .shadow(color: color.swiftUIColor.opacity(0.35), radius: isSelected ? 3 : 1, y: 1)
                                        if isSelected {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 8.5, weight: .bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                                    .padding(2)
                                    .overlay(
                                        Circle()
                                            .stroke(isSelected ? color.swiftUIColor : .clear, lineWidth: 1.5)
                                    )
                                    .contentShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .help(loc.t(color.titleKey))
                            }
                        }
                        Spacer()
                        if let selected = noteTagDraft {
                            Button {
                                withAnimation(.easeOut(duration: 0.12)) { noteTagDraft = nil }
                            } label: {
                                HStack(spacing: 3) {
                                    Text(loc.t(selected.titleKey))
                                        .font(.system(size: 11, weight: .medium))
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 11))
                                }
                                .foregroundStyle(p.faint)
                            }
                            .buttonStyle(.plain)
                            .help(loc.t(.tagColorClear))
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 16)

                Divider().overlay(p.line)

                // Footer
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        ModalKeycap(text: "⌘↩")
                        ModalKeycap(text: "Esc")
                    }
                    Spacer()
                    ModalActionButton(title: loc.t(.editNoteCancel), style: .secondary) {
                        noteItem = nil
                    }
                    ModalActionButton(title: loc.t(.editNoteSave), style: .accent) {
                        model.updateNote(for: item, note: noteDraft.trimmingCharacters(in: .whitespacesAndNewlines))
                        model.updateTagColor(for: item, color: noteTagDraft)
                        noteItem = nil
                    }
                    .keyboardShortcut(.return, modifiers: .command)
                }
                .padding(.horizontal, 20).padding(.vertical, 13)
                .background(p.footerTop.opacity(0.65))
            }
            .frame(width: 440)
            .background(p.card)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(p.line, lineWidth: 1))
            .shadow(color: .black.opacity(theme.isDark ? 0.45 : 0.14), radius: 24, y: 10)
            .shadow(color: .black.opacity(theme.isDark ? 0.25 : 0.06), radius: 4, y: 1)
            .accessibilityAddTraits(.isModal)
            .onAppear { noteFocused = true }
        }
    }

    private var toastView: some View {
        Group {
            if let toast = model.toastMessage {
                HStack(spacing: 10) {
                    Text(toast.message).font(.system(size: 12.5, weight: .medium))
                    if let undo = toast.undoAction {
                        Button(loc.t(.toastUndo)) {
                            withAnimation(.easeInOut(duration: 0.25)) { undo() }
                        }
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(p.accent)
                        .buttonStyle(.plain)
                        .accessibilityLabel(loc.t(.a11yUndoDelete))
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(p.card, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(p.line, lineWidth: 1))
                .shadow(radius: 10)
                .padding(.bottom, 18)
            }
        }
    }

    private var deltaPresentation: (text: String, color: Color)? {
        guard let delta = model.sizeDelta else { return nil }
        if abs(delta) < 1_048_576 {
            return (loc.t(.sizeDeltaUnchanged), p.faint)
        }
        let size = ByteCountFormatter.string(fromByteCount: abs(delta), countStyle: .file)
        if delta < 0 {
            return (loc.t(.sizeDeltaDecreased, size), p.accent)
        } else {
            return (loc.t(.sizeDeltaIncreased, size), p.amber)
        }
    }

    private func filterTitle(_ option: HiddenFilesFilter) -> String {
        switch option {
        case .all: return loc.t(.filterAll)
        case .config: return loc.t(.filterConfig)
        case .cache: return loc.t(.filterCache)
        case .critical: return loc.t(.filterCritical)
        }
    }

    private func sortTitle(_ option: HiddenFilesSort) -> String {
        switch option {
        case .size: return loc.t(.sortSize)
        case .name: return loc.t(.sortName)
        case .date: return loc.t(.sortDate)
        case .category: return loc.t(.sortCategory)
        }
    }

    private func deleteTitle(_ item: HiddenFileItem) -> String {
        switch item.riskLevel {
        case .safe: return loc.t(.deleteConfirmSafe)
        case .caution: return String(format: loc.t(.deleteConfirmCaution), item.name)
        case .dangerous: return String(format: loc.t(.deleteConfirmDangerous), item.name)
        case .protected: return loc.t(.deleteConfirmDangerous)
        }
    }
}

private struct HiddenFileRow: View {
    let item: HiddenFileItem
    @ObservedObject var model: HiddenFilesModel
    @Binding var selectedID: String?
    let pendingDelete: Binding<PendingDeleteTarget?>
    let noteDraft: Binding<String>
    let noteTagDraft: Binding<DotfileTagColor?>
    @Binding var noteItem: HiddenFileItem?
    @State private var hovering = false
    @Environment(\.appTheme) private var theme
    @Environment(\.localization) private var loc
    private var p: ThemePalette { theme.palette }

    private var isCritical: Bool {
        item.riskLevel == .caution || item.riskLevel == .dangerous
    }

    private var isExpanded: Bool {
        model.expandedDirectories.contains(item.id)
    }

    private var isSelected: Bool {
        selectedID == item.id || isExpanded
    }

    var body: some View {
        let bg: AnyShapeStyle = isSelected
            ? AnyShapeStyle(LinearGradient(colors: [p.selectedStart, p.selectedEnd], startPoint: .leading, endPoint: .trailing))
            : AnyShapeStyle(hovering ? p.cardElevated : p.card)
        let border = isSelected ? p.selectedBorder : (hovering ? p.line.opacity(1.2) : p.line)

        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                TagDotButton(tagColor: item.tagColor, rowHovering: hovering) { color in
                    model.updateTagColor(for: item, color: color)
                }
                itemIcon
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(item.name)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(p.ink)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if item.isDirectory {
                            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(p.faint)
                        }
                    }
                    noteView
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .trailing, spacing: 2) {
                    if item.sizeLoading {
                        PulsingSizeLabel(text: loc.t(.calculatingSize), color: p.faint)
                    } else {
                        Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                            .font(.system(size: 13, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(p.ink)
                            .transition(.opacity)
                    }
                    Text(loc.t(.colSize))
                        .font(.system(size: 10))
                        .foregroundStyle(p.faint)
                }
                .frame(width: 82, alignment: .trailing)

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.modifiedDate?.formatted(date: .abbreviated, time: .omitted) ?? "—")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(item.modifiedDate != nil ? p.muted : p.faint)
                        .lineLimit(1)
                    if let badge = timeBadge {
                        Text(badge.text)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(badge.color)
                            .padding(.horizontal, 6).padding(.vertical, 1.5)
                            .background(badge.color.opacity(0.12), in: Capsule())
                            .fixedSize()
                    }
                }
                .frame(width: 96, alignment: .leading)
                .padding(.leading, 14)

                actionButtons
                    .frame(width: 124, alignment: .trailing)
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .contentShape(Rectangle())
            .onTapGesture {
                if item.isDirectory {
                    let willExpand = !isExpanded
                    model.toggleExpand(directory: item)
                    selectedID = willExpand ? item.id : (selectedID == item.id ? nil : selectedID)
                } else {
                    selectedID = (selectedID == item.id) ? nil : item.id
                }
            }
            .onHover { active in
                withAnimation(.easeOut(duration: 0.12)) { hovering = active }
            }

            if isExpanded {
                expandedContent
            }
        }
        .frame(maxWidth: .infinity)
        .background(bg, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(border, lineWidth: 1))
        .opacity(item.hasPermission ? 1 : 0.65)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(rowAccessibilityLabel)
        .accessibilityAction(named: Text(loc.t(.revealInFinderMenu))) { model.revealInFinder(item: item) }
        .accessibilityAction(named: Text(loc.t(.openInTerminalMenu))) { model.openInTerminal(item: item) }
        .accessibilityAction(named: Text(loc.t(.editNoteMenu))) {
            noteDraft.wrappedValue = item.userNote ?? ""
            noteTagDraft.wrappedValue = item.tagColor
            noteItem = item
        }
        .accessibilityAction(named: Text(loc.t(.confirmMoveToTrash))) {
            if !item.isProtected {
                pendingDelete.wrappedValue = PendingDeleteTarget(item: item, parentID: nil)
            }
        }
        .contextMenu {
            Button(loc.t(.copyFileNameMenu)) { model.copyFileName(item: item) }
            Button(loc.t(.copyPathMenu)) { model.copyPath(item: item, absolute: false) }
            Button(loc.t(.copyFullPathMenu)) { model.copyPath(item: item, absolute: true) }
            Divider()
            Button(loc.t(.revealInFinderMenu)) { model.revealInFinder(item: item) }
            Button(loc.t(.openInTerminalMenu)) { model.openInTerminal(item: item) }
            Button(loc.t(.openInEditorMenu)) { model.openWithDefaultEditor(item: item) }
            Divider()
            Menu(loc.t(.tagColorLabel)) {
                ForEach(DotfileTagColor.allCases) { color in
                    Button {
                        model.updateTagColor(for: item, color: item.tagColor == color ? nil : color)
                    } label: {
                        Label {
                            Text(loc.t(color.titleKey))
                        } icon: {
                            Image(nsImage: color.menuSwatchImage(selected: item.tagColor == color))
                        }
                    }
                }
                if item.tagColor != nil {
                    Divider()
                    Button(loc.t(.tagColorClear)) {
                        model.updateTagColor(for: item, color: nil)
                    }
                }
            }
            Button(loc.t(.editNoteMenu)) {
                noteDraft.wrappedValue = item.userNote ?? ""
                noteTagDraft.wrappedValue = item.tagColor
                noteItem = item
            }
            Divider()
            Button(loc.t(.confirmMoveToTrash)) {
                pendingDelete.wrappedValue = PendingDeleteTarget(item: item, parentID: nil)
            }.disabled(item.isProtected)
        }
    }

    private var itemIcon: some View {
        let tint = iconTint
        return ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(tint.opacity(item.isDirectory ? 0.14 : 0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(tint.opacity(item.isDirectory ? 0.24 : 0.18), lineWidth: 1)
                )
                .overlay {
                    Image(systemName: item.isDirectory ? "folder.fill" : "doc.text.fill")
                        .font(.system(size: item.isDirectory ? 16 : 15, weight: .medium))
                        .foregroundStyle(tint)
                }
                .frame(width: 36, height: 36)
            if item.category == .securityKeys {
                Image(systemName: "lock.fill")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 14, height: 14)
                    .background(p.danger, in: Circle())
                    .offset(x: 3, y: 3)
            }
        }
        .frame(width: 36, height: 36)
    }

    private var iconTint: Color {
        switch item.category {
        case .shellConfig: return p.accent
        case .devTools: return p.blue
        case .ideEditor: return Color(red: 0.62, green: 0.52, blue: 0.85)
        case .packageCache: return p.amber
        case .containerVM: return Color(red: 0.26, green: 0.72, blue: 0.74)
        case .securityKeys: return p.danger
        case .cloudSync: return p.blue
        case .xdgDirs: return p.accent.opacity(0.85)
        case .other: return item.isDirectory ? p.blue : p.muted
        }
    }

    @ViewBuilder private var expandedContent: some View {
        if item.sizeLoading {
            HiddenFileSkeletonRow()
                .padding(.leading, 52).padding(.trailing, 12).padding(.bottom, 10)
        } else if !item.hasPermission {
            HStack {
                Text(loc.t(.noPermission))
                    .font(.system(size: 11.5)).foregroundStyle(p.muted)
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(p.inputBg, in: RoundedRectangle(cornerRadius: 9))
            .padding(.leading, 56).padding(.trailing, 12).padding(.bottom, 8)
        } else if let children = item.children {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(String(format: loc.t(.expandedSummary), children.count, ByteCountFormatter.string(fromByteCount: children.reduce(0) { $0 + $1.size }, countStyle: .file)))
                        .font(.system(size: 12)).foregroundStyle(p.ink.opacity(0.85))
                    Spacer()
                    Button(loc.t(.collapseSummary)) {
                        model.toggleExpand(directoryID: item.id)
                        if selectedID == item.id { selectedID = nil }
                    }
                    .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(p.accent)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(p.inputBg, in: RoundedRectangle(cornerRadius: 9))
                .padding(.leading, 56).padding(.trailing, 12).padding(.bottom, children.isEmpty ? 8 : 4)

                ForEach(children) { child in
                    HiddenChildRow(
                        item: child,
                        parentID: item.id,
                        model: model,
                        pendingDelete: pendingDelete
                    )
                }
                if !children.isEmpty {
                    Spacer().frame(height: 6)
                }
            }
        }
    }

    @ViewBuilder private var noteView: some View {
        if !item.hasPermission {
            HStack(spacing: 4) {
                Image(systemName: "lock.slash")
                    .font(.system(size: 10, weight: .semibold))
                Text(loc.t(.noPermission))
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(p.amber)
            .padding(.horizontal, 7).padding(.vertical, 2.5)
            .background(p.amber.opacity(0.11), in: RoundedRectangle(cornerRadius: 6))
        } else if let userNote = item.userNote, !userNote.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "note.text")
                    .font(.system(size: 10.5, weight: .semibold))
                Text(userNote)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(p.accent)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(p.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(p.accent.opacity(0.20), lineWidth: 1)
            )
        } else if !item.note.isEmpty {
            if isCritical {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                    Text(item.note)
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(p.amber)
            } else {
                Text(item.note)
                    .font(.system(size: 11.5))
                    .foregroundStyle(p.muted)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }


    private var timeBadge: (color: Color, text: String)? {
        guard let modifiedDate = item.modifiedDate else { return nil }
        let days = Calendar.current.dateComponents([.day], from: modifiedDate, to: Date()).day ?? 0
        if days <= 2 { return (p.accent, loc.t(.timeRecent)) }
        if days > 365 { return (p.amber, loc.t(.possiblyAbandoned)) }
        if days > 180 { return (p.amber, loc.t(.timeStale)) }
        return nil
    }

    @ViewBuilder private var actionButtons: some View {
        HStack(spacing: 4) {
            RowIconButton(
                symbol: "folder",
                tint: p.accent,
                restColor: p.muted,
                helpText: loc.t(.revealInFinderMenu)
            ) { model.revealInFinder(item: item) }
            RowIconButton(
                symbol: "terminal",
                tint: p.accent,
                restColor: p.muted,
                helpText: loc.t(.openInTerminalMenu)
            ) { model.openInTerminal(item: item) }
            RowIconButton(
                symbol: "square.and.pencil",
                tint: p.accent,
                restColor: (item.userNote?.isEmpty == false) ? p.accent : p.muted,
                helpText: loc.t(.editNoteMenu)
            ) {
                noteDraft.wrappedValue = item.userNote ?? ""
                noteTagDraft.wrappedValue = item.tagColor
                noteItem = item
            }
            RowIconButton(
                symbol: "trash",
                tint: p.danger,
                restColor: item.isProtected ? p.faint.opacity(0.4) : p.danger.opacity(0.75),
                disabled: item.isProtected,
                helpText: item.isProtected ? loc.t(.protectedFileTooltip) : loc.t(.confirmMoveToTrash)
            ) { pendingDelete.wrappedValue = PendingDeleteTarget(item: item, parentID: nil) }
        }
    }

    private var rowAccessibilityLabel: String {
        let sizeStr = item.sizeLoading ? loc.t(.calculatingSize) : ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)
        let noteStr = item.userNote ?? item.note
        let dateStr = item.modifiedDate?.formatted(date: .abbreviated, time: .omitted) ?? "—"
        var label = "\(item.name), \(noteStr), \(sizeStr), \(dateStr)"
        if item.riskLevel == .caution { label += ", ⚠️" }
        if item.riskLevel == .dangerous { label += ", ⛔" }
        if item.isProtected { label += ", \(loc.t(.protectedFileTooltip))" }
        return label
    }
}

private struct PulsingSizeLabel: View {
    let text: String
    let color: Color
    @State private var dim = false

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(color)
            .opacity(dim ? 0.4 : 0.85)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    dim = true
                }
            }
    }
}

private struct HiddenFileSkeletonRow: View {
    @Environment(\.appTheme) private var theme
    private var p: ThemePalette { theme.palette }

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8).fill(p.badgeBg).frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 4).fill(p.badgeBg).frame(width: 160, height: 10)
                RoundedRectangle(cornerRadius: 4).fill(p.badgeBg.opacity(0.65)).frame(width: 96, height: 8)
            }
            Spacer()
            RoundedRectangle(cornerRadius: 4).fill(p.badgeBg).frame(width: 58, height: 10)
            RoundedRectangle(cornerRadius: 4).fill(p.badgeBg.opacity(0.65)).frame(width: 72, height: 10)
            RoundedRectangle(cornerRadius: 5).fill(p.badgeBg).frame(width: 86, height: 18)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(p.badgeBg.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct HiddenChildRow: View {
    let item: HiddenFileItem
    let parentID: String
    @ObservedObject var model: HiddenFilesModel
    let pendingDelete: Binding<PendingDeleteTarget?>
    @State private var hovering = false
    @Environment(\.appTheme) private var theme
    @Environment(\.localization) private var loc
    private var p: ThemePalette { theme.palette }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: item.isDirectory ? "folder.fill" : "doc.text.fill")
                .font(.system(size: 12))
                .foregroundStyle(item.isDirectory ? p.blue.opacity(0.85) : p.faint)
                .frame(width: 16)
            Text(item.name)
                .font(.system(size: 12))
                .foregroundStyle(p.ink)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                .font(.system(size: 11.5))
                .monospacedDigit()
                .foregroundStyle(p.muted)
                .frame(width: 82, alignment: .trailing)
            Text(item.modifiedDate?.formatted(date: .abbreviated, time: .omitted) ?? "—")
                .font(.system(size: 10.5))
                .monospacedDigit()
                .foregroundStyle(p.faint)
                .lineLimit(1)
                .frame(width: 96, alignment: .leading)
                .padding(.leading, 14)

            HStack(spacing: 4) {
                RowIconButton(
                    symbol: "folder",
                    tint: p.accent,
                    restColor: p.muted,
                    helpText: loc.t(.revealInFinderMenu)
                ) { model.revealInFinder(item: item) }
                RowIconButton(
                    symbol: "terminal",
                    tint: p.accent,
                    restColor: p.muted,
                    helpText: loc.t(.openInTerminalMenu)
                ) { model.openInTerminal(item: item) }
                RowIconButton(
                    symbol: "arrow.up.forward.app",
                    tint: p.accent,
                    restColor: p.muted,
                    helpText: loc.t(.openInEditorMenu)
                ) { model.openWithDefaultEditor(item: item) }
                RowIconButton(
                    symbol: "trash",
                    tint: p.danger,
                    restColor: item.isProtected ? p.faint.opacity(0.4) : p.danger.opacity(0.75),
                    disabled: item.isProtected,
                    helpText: item.isProtected ? loc.t(.protectedFileTooltip) : loc.t(.confirmMoveToTrash)
                ) { pendingDelete.wrappedValue = PendingDeleteTarget(item: item, parentID: parentID) }
            }
            .frame(width: 124, alignment: .trailing)
        }
        .padding(.leading, 12).padding(.trailing, 10).padding(.vertical, 3)
        .background(hovering ? p.inputBg.opacity(0.85) : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(.leading, 46).padding(.trailing, 4)
        .contentShape(Rectangle())
        .onHover { active in
            withAnimation(.easeOut(duration: 0.12)) { hovering = active }
        }
        .accessibilityAction(named: Text(loc.t(.revealInFinderMenu))) { model.revealInFinder(item: item) }
        .accessibilityAction(named: Text(loc.t(.openInTerminalMenu))) { model.openInTerminal(item: item) }
        .accessibilityAction(named: Text(loc.t(.openInEditorMenu))) { model.openWithDefaultEditor(item: item) }
        .accessibilityAction(named: Text(loc.t(.confirmMoveToTrash))) {
            if !item.isProtected {
                pendingDelete.wrappedValue = PendingDeleteTarget(item: item, parentID: parentID)
            }
        }
        .contextMenu {
            Button(loc.t(.copyFileNameMenu)) { model.copyFileName(item: item) }
            Button(loc.t(.copyPathMenu)) { model.copyPath(item: item, absolute: false) }
            Button(loc.t(.copyFullPathMenu)) { model.copyPath(item: item, absolute: true) }
            Divider()
            Button(loc.t(.revealInFinderMenu)) { model.revealInFinder(item: item) }
            Button(loc.t(.openInTerminalMenu)) { model.openInTerminal(item: item) }
            Button(loc.t(.openInEditorMenu)) { model.openWithDefaultEditor(item: item) }
            Divider()
            Button(loc.t(.confirmMoveToTrash)) {
                pendingDelete.wrappedValue = PendingDeleteTarget(item: item, parentID: parentID)
            }.disabled(item.isProtected)
        }
    }
}

private struct CleanCacheButton: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.appTheme) private var theme
    private var p: ThemePalette { theme.palette }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(p.accentOnFill)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(
                LinearGradient(
                    colors: [p.accent, p.accentSecondary],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .opacity(hovering ? 0.92 : 1.0)
            .shadow(color: p.accent.opacity(hovering ? 0.28 : 0.16), radius: hovering ? 8 : 5, y: 2)
        }
        .buttonStyle(.plain)
        .onHover { active in
            withAnimation(.easeOut(duration: 0.12)) { hovering = active }
        }
    }
}

private struct RowIconButton: View {
    let symbol: String
    let tint: Color
    let restColor: Color
    var disabled = false
    let helpText: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(hovering && !disabled ? tint : restColor)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(hovering && !disabled ? tint.opacity(0.14) : Color.clear)
                )
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(helpText)
        .accessibilityLabel(helpText)
        .onHover { active in
            withAnimation(.easeOut(duration: 0.12)) { hovering = active }
        }
    }
}

private struct ModalCloseButton: View {
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.appTheme) private var theme
    private var p: ThemePalette { theme.palette }

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(hovering ? p.ink : p.faint)
                .frame(width: 26, height: 26)
                .background(hovering ? p.pillBg : Color.clear, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { active in
            withAnimation(.easeOut(duration: 0.12)) { hovering = active }
        }
    }
}

private struct ModalKeycap: View {
    let text: String
    @Environment(\.appTheme) private var theme
    private var p: ThemePalette { theme.palette }

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
            .foregroundStyle(p.muted)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(p.card, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(p.line, lineWidth: 1)
            )
    }
}

private struct ModalActionButton: View {
    enum Style {
        case secondary
        case accent
        case solid(Color)
    }

    let title: String
    let style: Style
    var disabled = false
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.appTheme) private var theme
    private var p: ThemePalette { theme.palette }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(foregroundColor)
                .padding(.horizontal, 16)
                .frame(height: 32)
                .background(backgroundStyle, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(borderColor, lineWidth: 1)
                )
                .opacity(disabled ? 0.45 : (hovering ? 0.90 : 1.0))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { active in
            withAnimation(.easeOut(duration: 0.12)) { hovering = active }
        }
    }

    private var foregroundColor: Color {
        switch style {
        case .secondary: return hovering ? p.ink : p.muted
        case .accent, .solid: return p.accentOnFill
        }
    }

    private var backgroundStyle: AnyShapeStyle {
        switch style {
        case .secondary:
            return AnyShapeStyle(hovering ? p.cardElevated : p.pillBg)
        case .accent:
            return AnyShapeStyle(LinearGradient(
                colors: [p.accent, p.accentSecondary],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ))
        case .solid(let color):
            return AnyShapeStyle(color)
        }
    }

    private var borderColor: Color {
        switch style {
        case .secondary: return p.line
        case .accent, .solid: return .clear
        }
    }
}

/// 列表行首的 macOS 风格彩色标签圆点：悬停可见，点击弹出 7 色快速选择气泡。
private struct TagDotButton: View {
    let tagColor: DotfileTagColor?
    let rowHovering: Bool
    let onSelect: (DotfileTagColor?) -> Void
    @State private var showPicker = false
    @State private var hovering = false
    @Environment(\.appTheme) private var theme
    @Environment(\.localization) private var loc
    private var p: ThemePalette { theme.palette }

    var body: some View {
        Button {
            showPicker.toggle()
        } label: {
            ZStack {
                if let tagColor {
                    Circle()
                        .fill(tagColor.swiftUIColor)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().stroke(.white.opacity(theme.isDark ? 0.25 : 0.50), lineWidth: 0.75))
                        .shadow(color: tagColor.swiftUIColor.opacity(0.35), radius: 2, y: 0.5)
                        .scaleEffect(hovering ? 1.18 : 1.0)
                } else {
                    Circle()
                        .fill(hovering || showPicker ? p.accent.opacity(0.16) : p.inputBg)
                        .frame(width: 10, height: 10)
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    hovering || showPicker ? p.accent : (rowHovering ? p.muted.opacity(0.65) : p.faint.opacity(0.45)),
                                    lineWidth: 1.25
                                )
                        )
                        .scaleEffect(hovering ? 1.14 : 1.0)
                }
            }
            .frame(width: 16, height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tagColor.map { loc.t($0.titleKey) } ?? loc.t(.tagColorLabel))
        .onHover { active in
            withAnimation(.easeOut(duration: 0.12)) { hovering = active }
        }
        .popover(isPresented: $showPicker, arrowEdge: .leading) {
            HStack(spacing: 8) {
                ForEach(DotfileTagColor.allCases) { color in
                    let isSelected = tagColor == color
                    Button {
                        onSelect(isSelected ? nil : color)
                        showPicker = false
                    } label: {
                        ZStack {
                            Circle()
                                .fill(color.swiftUIColor)
                                .frame(width: 15, height: 15)
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .padding(2)
                        .overlay(Circle().stroke(isSelected ? color.swiftUIColor : .clear, lineWidth: 1.5))
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(loc.t(color.titleKey))
                }
                if tagColor != nil {
                    Divider().frame(height: 14)
                    Button {
                        onSelect(nil)
                        showPicker = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(p.muted)
                            .frame(width: 18, height: 18)
                            .background(p.pillBg, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help(loc.t(.tagColorClear))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
    }
}

/// 控制栏中的 macOS 标签颜色筛选胶囊。
private struct TagFilterPill: View {
    @Binding var selectedTag: DotfileTagColor?
    let tagCounts: [DotfileTagColor: Int]
    @State private var showPopover = false
    @Environment(\.appTheme) private var theme
    @Environment(\.localization) private var loc
    private var p: ThemePalette { theme.palette }

    var body: some View {
        Button {
            showPopover.toggle()
        } label: {
            HStack(spacing: 5) {
                if let selectedTag {
                    Circle()
                        .fill(selectedTag.swiftUIColor)
                        .frame(width: 8, height: 8)
                    Text(loc.t(selectedTag.titleKey))
                        .font(.system(size: 11.5, weight: .semibold))
                } else {
                    HStack(spacing: -2.5) {
                        Circle().fill(DotfileTagColor.red.swiftUIColor).frame(width: 6.5, height: 6.5)
                        Circle().fill(DotfileTagColor.orange.swiftUIColor).frame(width: 6.5, height: 6.5)
                        Circle().fill(DotfileTagColor.blue.swiftUIColor).frame(width: 6.5, height: 6.5)
                    }
                    Text(loc.t(.tagColorLabel))
                        .font(.system(size: 11.5, weight: .semibold))
                }
            }
            .foregroundStyle(selectedTag != nil ? p.pillActiveFg : p.muted)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(selectedTag != nil ? p.pillActiveBg : p.pillBg, in: Capsule())
            .overlay(Capsule().stroke(selectedTag != nil ? p.line : .clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showPopover, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Button {
                    selectedTag = nil
                    showPopover = false
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "circle.grid.2x2")
                            .font(.system(size: 11))
                            .foregroundStyle(p.muted)
                            .frame(width: 14)
                        Text(loc.t(.tagColorAll))
                            .font(.system(size: 12, weight: selectedTag == nil ? .semibold : .regular))
                            .foregroundStyle(p.ink)
                        Spacer()
                        if selectedTag == nil {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(p.accent)
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(selectedTag == nil ? p.pillBg : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Divider().padding(.vertical, 3)

                ForEach(DotfileTagColor.allCases) { color in
                    let count = tagCounts[color] ?? 0
                    let isSelected = selectedTag == color
                    Button {
                        selectedTag = isSelected ? nil : color
                        showPopover = false
                    } label: {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(color.swiftUIColor)
                                .frame(width: 11, height: 11)
                                .frame(width: 14)
                            Text(loc.t(color.titleKey))
                                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(p.ink)
                            Spacer()
                            if count > 0 {
                                Text("\(count)")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(p.faint)
                            }
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(p.accent)
                            }
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(isSelected ? p.pillBg : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .frame(width: 164)
        }
    }
}
