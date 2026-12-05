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

struct HiddenFilesPanel: View {
    @StateObject private var model = HiddenFilesModel()
    @State private var pendingDelete: HiddenFileItem?
    @State private var noteItem: HiddenFileItem?
    @State private var noteDraft = ""
    @FocusState private var searchFocused: Bool
    @Environment(\.appTheme) private var theme
    @Environment(\.localization) private var loc
    var isActive = false

    private var p: ThemePalette { theme.palette }

    var body: some View {
        VStack(spacing: 0) {
            hero
            if !model.guideDismissed { guideBar }
            controlBar
            Divider().overlay(p.line)
            list
            Divider().overlay(p.line)
            footer
        }
        .background(p.background)
        .onChange(of: isActive) { _, active in
            if active { model.refresh() }
        }
        .onChange(of: model.searchText) { _, _ in model.onSearchTextChanged() }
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
            Text("💡 " + loc.t(.hiddenFilesGuideText)).font(.system(size: 12.5)).foregroundStyle(p.ink)
            Spacer()
            Button(loc.t(.guideDismiss)) { model.dismissGuide() }
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(p.accent)
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 24).padding(.vertical, 10)
        .background(p.amber.opacity(0.15))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(loc.t(.hiddenFilesGuideText))
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(loc.t(.hiddenFilesHeroLabel)).font(.system(size: 11)).foregroundStyle(p.faint)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(ByteCountFormatter.string(fromByteCount: model.totalSize, countStyle: .file))
                            .font(.system(size: 34, weight: .heavy, design: .rounded))
                            .foregroundStyle(LinearGradient(colors: [p.accent, p.accentSecondary], startPoint: .leading, endPoint: .trailing))
                            .accessibilityLabel(String(format: loc.t(.a11yTotalSize), ByteCountFormatter.string(fromByteCount: model.totalSize, countStyle: .file)))
                        Text(String(format: loc.t(.itemsCountFormat), model.filteredItems.count))
                            .font(.system(size: 11, weight: .bold)).foregroundStyle(p.accentOnFill)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(p.accent, in: Capsule())
                    }
                    Text(String(format: "%.1f%%", model.diskPercentage)).font(.system(size: 12)).foregroundStyle(p.muted)
                }
                Spacer()
                ThemedSearchField(placeholder: loc.t(.searchHiddenFilesPlaceholder), text: $model.searchText, focused: $searchFocused, width: 240)
                Button { model.prepareBatchClean() } label: {
                    Text(loc.t(.hiddenFilesCleanButton))
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(p.accentOnFill)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(p.accent, in: Capsule())
                }.buttonStyle(.plain)
                ThemedRefreshButton(
                    loading: model.isScanning,
                    hasItems: !model.items.isEmpty,
                    helpLoading: loc.t(.scanningHelp),
                    helpIdle: loc.t(.refreshHelp)
                ) { model.refresh() }
            }
        }
        .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 4)
    }

    private var controlBar: some View {
        HStack(spacing: 8) {
            // Statistics on the left
            if model.criticalFilesCount > 0 {
                Text(String(format: loc.t(.statisticsWithCritical), model.items.count, ByteCountFormatter.string(fromByteCount: model.totalSize, countStyle: .file), model.criticalFilesCount))
                    .font(.system(size: 12))
                    .foregroundStyle(p.muted)
            }
            Spacer()
            // Filter tabs
            ForEach(HiddenFilesFilter.allCases, id: \.self) { option in
                filterPill(option)
            }
            // Separator
            Rectangle()
                .fill(p.line)
                .frame(width: 1, height: 16)
                .padding(.horizontal, 4)
            // Sort buttons
            ForEach(HiddenFilesSort.allCases, id: \.self) { option in
                sortPill(option)
            }
        }
        .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 8)
    }

    private func filterPill(_ option: HiddenFilesFilter) -> some View {
        Button { model.filter = option } label: {
            Text(filterTitle(option))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(model.filter == option ? p.pillActiveFg : p.muted)
                .padding(.horizontal, 11).padding(.vertical, 5)
                .background(model.filter == option ? p.pillActiveBg : p.pillBg, in: Capsule())
        }.buttonStyle(.plain)
            .accessibilityAddTraits(model.filter == option ? .isSelected : [])
            .accessibilityLabel(filterTitle(option))
    }

    private func sortPill(_ option: HiddenFilesSort) -> some View {
        Button { model.sortOrder = option } label: {
            Text(sortTitle(option))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(model.sortOrder == option ? p.accent : p.faint)
        }.buttonStyle(.plain)
            .accessibilityAddTraits(model.sortOrder == option ? .isSelected : [])
            .accessibilityLabel(sortTitle(option))
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 7) {
                ForEach(model.filteredItems) { item in
                    HiddenFileRow(item: item, model: model, pendingDelete: $pendingDelete, noteDraft: $noteDraft, noteItem: $noteItem)
                    if model.expandedDirectories.contains(item.id) {
                        if item.sizeLoading {
                            HiddenFileSkeletonRow()
                        } else if let children = item.children {
                            ForEach(children) { child in
                                HiddenChildRow(item: child)
                            }
                            expandedSummary(children: children, directoryID: item.id)
                        } else {
                            Text(loc.t(.noPermission))
                                .font(.system(size: 11)).foregroundStyle(p.muted)
                                .padding(.leading, 46).padding(.vertical, 5)
                        }
                    }
                }
                if model.filteredItems.isEmpty && !model.isScanning {
                    Text(loc.t(.noMatchingHiddenFiles)).foregroundStyle(p.muted).padding(34)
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
            .padding(16)
        }
    }

    private var footer: some View {
        HStack {
            Text(String(format: loc.t(.itemsCountFormat), model.items.count) + " · " + ByteCountFormatter.string(fromByteCount: model.totalSize, countStyle: .file))
                .font(.system(size: 12)).foregroundStyle(p.muted)
            if let scannedAt = model.scannedAt {
                Text(String(format: loc.t(.lastScanLabel), scannedAt.formatted(date: .abbreviated, time: .shortened)))
                    .font(.system(size: 12)).foregroundStyle(p.faint)
                    .padding(.leading, 10)
            }
            Spacer()
            Text(deltaText).font(.system(size: 12)).foregroundStyle(p.faint)
        }
        .padding(.horizontal, 24).padding(.vertical, 10)
        .background(LinearGradient(colors: [p.footerTop, p.footerBottom], startPoint: .top, endPoint: .bottom))
    }

    @ViewBuilder private var deleteModal: some View {
        if let item = pendingDelete {
            let risk = deleteRiskStyle(item.riskLevel)
            VStack(spacing: 14) {
                Text("\(risk.icon)  \(deleteTitle(item))")
                    .font(.headline)
                    .foregroundStyle(risk.color)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(DotfileKnowledgeBase.deleteWarnings(for: item.name, language: Localization.currentLanguage), id: \.self) { warning in
                    Text(warning)
                        .font(.system(size: 12.5))
                        .foregroundStyle(item.riskLevel == .dangerous ? p.danger : p.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Button(loc.t(.cancel)) { pendingDelete = nil }
                        .buttonStyle(.plain)
                        .foregroundStyle(p.muted)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(p.pillBg, in: Capsule())
                    Button(item.riskLevel == .dangerous ? loc.t(.confirmDangerousMove) : loc.t(.confirmMoveToTrash)) {
                        model.delete(item: item)
                        pendingDelete = nil
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(p.accentOnFill)
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(risk.color, in: Capsule())
                    .disabled(item.isProtected)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(18)
            .frame(width: 420)
            .background(risk.background)
            .cornerRadius(14)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(risk.color.opacity(0.55), lineWidth: 1.5))
            .shadow(radius: 18)
            .accessibilityAddTraits(.isModal)
        }
    }

    @ViewBuilder private var batchCleanModal: some View {
        if !model.batchCleanItems.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text(loc.t(.batchCleanTitle)).font(.headline)
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(model.batchCleanItems) { item in
                            HStack {
                                Text(item.name).font(.system(size: 12)).lineLimit(1)
                                Spacer()
                                Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(p.muted)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxHeight: 180)
                HStack {
                    Text(ByteCountFormatter.string(fromByteCount: model.batchCleanItems.reduce(0) { $0 + $1.size }, countStyle: .file))
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(p.accent)
                    Spacer()
                    Button(loc.t(.batchCleanCancel)) { model.cancelBatchClean() }
                        .buttonStyle(.plain).foregroundStyle(p.muted)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(p.pillBg, in: Capsule())
                    Button(loc.t(.batchCleanConfirm)) { model.confirmBatchClean() }
                        .buttonStyle(.plain).foregroundStyle(p.accentOnFill)
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(p.accent, in: Capsule())
                }
            }
            .padding(18)
            .frame(width: 440)
            .background(p.card)
            .cornerRadius(14)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(p.line, lineWidth: 1))
            .shadow(radius: 18)
        }
    }

    private func expandedSummary(children: [HiddenFileItem], directoryID: String) -> some View {
        HStack(spacing: 8) {
            Text(String(format: loc.t(.expandedSummary), children.count, ByteCountFormatter.string(fromByteCount: children.reduce(0) { $0 + $1.size }, countStyle: .file)))
                .font(.system(size: 11)).foregroundStyle(p.muted)
            Spacer()
            Button(loc.t(.collapseSummary)) { model.toggleExpand(directoryID: directoryID) }
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(p.accent)
                .buttonStyle(.plain)
        }
        .padding(.leading, 46).padding(.trailing, 12).padding(.vertical, 5)
    }

    private func deleteRiskStyle(_ level: DeleteRiskLevel) -> (color: Color, background: Color, icon: String) {
        switch level {
        case .safe: return (p.accent, p.accent.opacity(0.08), "🟢")
        case .caution: return (p.amber, p.amber.opacity(0.12), "⚠️")
        case .dangerous, .protected: return (p.danger, p.danger.opacity(0.14), "⛔")
        }
    }

    private var modalScrim: some View {
        Color.black.opacity(0.35)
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
            VStack(spacing: 12) {
                Text(loc.t(.editNoteTitle)).font(.headline)
                TextEditor(text: $noteDraft).frame(width: 360, height: 120)
                HStack {
                    Button(loc.t(.editNoteCancel)) { noteItem = nil }
                    Button(loc.t(.editNoteSave)) {
                        model.updateNote(for: item, note: noteDraft)
                        noteItem = nil
                    }
                }
            }
            .padding(20).background(p.card).cornerRadius(14).shadow(radius: 18)
        }
    }

    private var toastView: some View {
        Group {
            if let toast = model.toastMessage {
                HStack(spacing: 10) {
                    Text(toast.message).font(.system(size: 12.5))
                    if let undo = toast.undoAction {
                        Button(loc.t(.toastUndo), action: undo)
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(p.accent)
                            .buttonStyle(.plain)
                            .accessibilityLabel(loc.t(.a11yUndoDelete))
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(p.card).cornerRadius(12).shadow(radius: 10)
                .padding(.bottom, 18)
            }
        }
    }

    private var deltaText: String {
        guard let delta = model.sizeDelta else { return "—" }
        let size = ByteCountFormatter.string(fromByteCount: abs(delta), countStyle: .file)
        if delta == 0 { return loc.t(.sizeDeltaUnchanged) }
        return loc.t(delta > 0 ? .sizeDeltaIncreased : .sizeDeltaDecreased, size)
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
    let pendingDelete: Binding<HiddenFileItem?>
    let noteDraft: Binding<String>
    @Binding var noteItem: HiddenFileItem?
    @State private var hovering = false
    @FocusState private var isFocused: Bool
    @Environment(\.appTheme) private var theme
    @Environment(\.localization) private var loc
    private var p: ThemePalette { theme.palette }

    var body: some View {
        let bg: AnyShapeStyle = AnyShapeStyle(hovering ? p.cardElevated : p.card)
        let border = hovering ? p.line.opacity(1.2) : p.line

        return HStack(spacing: 12) {
            // #11 Risk level left border
            if item.riskLevel == .caution || item.riskLevel == .dangerous {
                RoundedRectangle(cornerRadius: 2)
                    .fill(item.riskLevel == .dangerous ? p.danger : p.amber)
                    .frame(width: 3)
            } else {
                Color.clear.frame(width: 3)
            }
            Text(item.category.icon).font(.system(size: 15)).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(p.ink)
                // Always show note with emoji prefix (tooltip shows path on hover)
                let noteText = item.userNote ?? item.note
                if !noteText.isEmpty {
                    Text("📝 " + noteText)
                        .font(.system(size: 11)).foregroundStyle(item.userNote == nil ? p.muted : p.accent).lineLimit(1)
                }
                // File type only (size shown on right side)
                Text(item.isDirectory ? loc.t(.typeFolder) : loc.t(.typeFile))
                    .font(.system(size: 10))
                    .foregroundStyle(p.faint)
            }
            Spacer()
            // Show size with label (always visible per prototype)
            VStack(alignment: .trailing, spacing: 2) {
                Text(item.sizeLoading ? loc.t(.calculatingSize) : ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(p.ink)
                Text(loc.t(.colSize))
                    .font(.system(size: 10))
                    .foregroundStyle(p.faint)
            }
            if !item.hasPermission {
                Text(loc.t(.noPermission))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(p.amber)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(p.amber.opacity(0.12), in: Capsule())
            }
            // Date and badge always visible per prototype
            if let modifiedDate = item.modifiedDate {
                let timeStyle = timeAgoStyle(modifiedDate)
                HStack(spacing: 5) {
                    Text(modifiedDate.formatted(date: .abbreviated, time: .omitted))
                        .font(.system(size: 11)).foregroundStyle(p.muted)
                    if let badge = timeStyle.badge {
                        Text(badge)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(timeStyle.color)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(timeStyle.color.opacity(0.12), in: Capsule())
                    }
                    if isPossiblyAbandoned(modifiedDate) {
                        Text(loc.t(.possiblyAbandoned))
                            .font(.system(size: 10)).foregroundStyle(p.faint)
                    }
                }
            } else {
                Text("—").font(.system(size: 11)).foregroundStyle(p.faint)
            }
            // Action buttons - always visible per prototype
            actionButtons
                .frame(width: 120, alignment: .trailing)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(bg, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(border, lineWidth: 1))
        .contentShape(Rectangle())
        .focusable()
        .focused($isFocused)
        // #30 VoiceOver: combined row label with accessibility actions
        .accessibilityElement(children: .combine)
        .accessibilityLabel(rowAccessibilityLabel)
        .accessibilityAction(named: Text(loc.t(.revealInFinderMenu))) { model.revealInFinder(item: item) }
        .accessibilityAction(named: Text(loc.t(.openInTerminalMenu))) { model.openInTerminal(item: item) }
        .accessibilityAction(named: Text(loc.t(.editNoteMenu))) { noteDraft.wrappedValue = item.userNote ?? ""; noteItem = item }
        .accessibilityAction(named: Text(loc.t(.confirmMoveToTrash))) { if !item.isProtected { pendingDelete.wrappedValue = item } }
        .onHover { active in
            withAnimation(.easeOut(duration: 0.12)) { hovering = active }
        }
        .onTapGesture { if item.isDirectory { model.toggleExpand(directory: item) } }
        .contextMenu {
            Button(loc.t(.copyPathMenu)) { model.copyPath(item: item, absolute: false) }
            Button(loc.t(.copyFullPathMenu)) { model.copyPath(item: item, absolute: true) }
            Button(loc.t(.revealInFinderMenu)) { model.revealInFinder(item: item) }
            Button(loc.t(.openInTerminalMenu)) { model.openInTerminal(item: item) }
            if !item.isDirectory {
                Button(loc.t(.openInEditorMenu)) { model.openWithDefaultEditor(item: item) }
            }
            Button(loc.t(.editNoteMenu)) { noteDraft.wrappedValue = item.userNote ?? ""; noteItem = item }
            Button(loc.t(.confirmMoveToTrash)) { pendingDelete.wrappedValue = item }.disabled(item.isProtected)
        }
        .overlay(alignment: .bottomTrailing) {
            if hovering {
                hoverTooltip
                    .offset(x: -140, y: 8)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
    }

    private var hoverTooltip: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Line 1: Short path (~/...)
            Text(item.path.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(p.ink)
            // Line 2: Note
            let noteText = item.userNote ?? item.note
            if !noteText.isEmpty {
                Text(noteText)
                    .font(.system(size: 11))
                    .foregroundStyle(p.muted)
                    .lineLimit(2)
            }
            // Line 3: Type + precise size
            HStack(spacing: 4) {
                Text(item.isDirectory ? loc.t(.typeFolder) : loc.t(.typeFile))
                Text("·")
                Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                Text("(\(item.size) bytes)")
            }
            .font(.system(size: 10))
            .foregroundStyle(p.faint)
        }
        .padding(10)
        .frame(maxWidth: 380, alignment: .leading)
        .background(Color.black.opacity(0.85))
        .cornerRadius(8)
        .shadow(radius: 8)
    }

    private func timeAgoStyle(_ date: Date) -> (color: Color, badge: String?) {
        let days = Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
        if days <= 2 { return (p.accent, loc.t(.timeRecent)) }
        if days > 180 { return (p.amber, loc.t(.timeStale)) }
        return (p.faint, nil)
    }

    private func isPossiblyAbandoned(_ date: Date) -> Bool {
        Calendar.current.dateComponents([.day], from: date, to: Date()).day.map { $0 > 365 } ?? false
    }

    @ViewBuilder private var actionButtons: some View {
        HStack(spacing: 8) {
            Button { model.revealInFinder(item: item) } label: { Image(systemName: "folder.badge.gear") }
                .buttonStyle(.plain).foregroundStyle(p.accent)
                .accessibilityLabel(loc.t(.revealInFinderMenu))
            Button { model.openInTerminal(item: item) } label: { Image(systemName: "terminal") }
                .buttonStyle(.plain).foregroundStyle(p.accent)
                .accessibilityLabel(loc.t(.openInTerminalMenu))
            Button { noteDraft.wrappedValue = item.userNote ?? ""; noteItem = item } label: { Image(systemName: "pencil") }
                .buttonStyle(.plain).foregroundStyle(p.accent)
                .accessibilityLabel(loc.t(.editNoteMenu))
            Button { pendingDelete.wrappedValue = item } label: { Image(systemName: "trash") }
                .buttonStyle(.plain)
                .foregroundStyle(item.isProtected ? p.faint : p.danger)
                .disabled(item.isProtected)
                .accessibilityLabel(loc.t(.confirmMoveToTrash))
        }
    }

    /// #30 VoiceOver: row combined accessibility label
    private var rowAccessibilityLabel: String {
        let sizeStr = item.sizeLoading ? loc.t(.calculatingSize) : ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)
        let noteStr = item.userNote ?? item.note
        let dateStr = item.modifiedDate?.formatted(date: .abbreviated, time: .omitted) ?? "—"
        var label = "\(item.name), \(noteStr), \(sizeStr), \(dateStr)"
        if item.riskLevel == .caution { label += ", ⚠️" }
        if item.riskLevel == .dangerous { label += ", ⛔" }
        if item.isProtected { label += ", \(loc.t(.noPermission))" }
        return label
    }
}

private struct HiddenFileSkeletonRow: View {
    @Environment(\.appTheme) private var theme
    private var p: ThemePalette { theme.palette }

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 5).fill(p.badgeBg).frame(width: 24, height: 22)
            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 4).fill(p.badgeBg).frame(width: 160, height: 10)
                RoundedRectangle(cornerRadius: 4).fill(p.badgeBg.opacity(0.65)).frame(width: 96, height: 8)
            }
            Spacer()
            RoundedRectangle(cornerRadius: 4).fill(p.badgeBg).frame(width: 58, height: 10)
            RoundedRectangle(cornerRadius: 4).fill(p.badgeBg.opacity(0.65)).frame(width: 72, height: 10)
            RoundedRectangle(cornerRadius: 5).fill(p.badgeBg).frame(width: 86, height: 18)
        }
        .padding(.horizontal, 12).padding(.vertical, 12)
        .background(p.badgeBg.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct HiddenChildRow: View {
    let item: HiddenFileItem
    @Environment(\.appTheme) private var theme
    private var p: ThemePalette { theme.palette }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: item.isDirectory ? "folder" : "doc").foregroundStyle(p.faint)
            Text(item.name).font(.system(size: 12.5)).foregroundStyle(p.ink)
            Spacer()
            Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                .font(.system(size: 11.5)).foregroundStyle(p.muted)
        }
        .padding(.leading, 46).padding(.trailing, 12).padding(.vertical, 6)
    }
}
