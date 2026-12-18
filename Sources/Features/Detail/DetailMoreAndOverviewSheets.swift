import SwiftUI

struct DetailMoreSheetView: View {
    enum ActionRowID: Hashable, Sendable {
        case readOverview
        case toggleWatched
        case toggleSeasonWatched
        case monitor
        case deleteSeason
        case deleteTitle
    }

    let item: TvItemDetail
    let hasLocalEpisodes: Bool
    var selectedSeasonNumber: Int? = nil
    var canDeleteSelectedSeason: Bool = false
    var canReadOverview: Bool = false
    var watchedActionTitle: String = "Marker som sett"
    var seasonWatchedActionTitle: String? = nil
    var isSelectedSeasonWatched: Bool = false
    let onReadOverview: () -> Void
    let onToggleWatched: () -> Void
    var onToggleSeasonWatched: ((Int) -> Void)? = nil
    let onToggleMonitor: () -> Void
    var onDeleteSeason: ((Int) -> Void)? = nil
    let onDeleteTitle: () -> Void
    let onClose: () -> Void

    @FocusState private var focusedAction: ActionRowID?
    @Namespace private var moreSheetFocusNamespace

    private var defaultAction: ActionRowID {
        Self.defaultAction(canReadOverview: canReadOverview)
    }

    private var shouldShowMonitorButton: Bool {
        Self.shouldShowMonitorButton(item: item)
    }

    private var shouldShowDeleteButton: Bool {
        Self.shouldShowDeleteButton(item: item, hasLocalEpisodes: hasLocalEpisodes)
    }

    nonisolated static func defaultAction(canReadOverview: Bool) -> ActionRowID {
        canReadOverview ? .readOverview : .toggleWatched
    }

    nonisolated static func shouldShowMonitorButton(item: TvItemDetail) -> Bool {
        if item.mediaType == "series" { return true }
        return item.availability?.isPhysicalLocal != true
    }

    nonisolated static func shouldShowDeleteButton(item: TvItemDetail, hasLocalEpisodes: Bool) -> Bool {
        item.availability?.isPhysicalLocal == true
            || hasLocalEpisodes
            || item.isMonitoredFlag
    }

    nonisolated static func monitorTitle(item: TvItemDetail) -> String {
        if item.mediaType == "series" {
            return "Auto-hent nye episoder"
        }
        return item.isMonitoredFlag ? "Avbryt henting" : "Hent"
    }

    nonisolated static func monitorStatusLabel(item: TvItemDetail) -> String? {
        guard item.mediaType == "series" else { return nil }
        return item.isMonitoredFlag ? "Aktiv" : "Av"
    }

    nonisolated static func monitorIcon(item: TvItemDetail) -> String {
        item.isMonitoredFlag ? "arrow.down.circle.fill" : "arrow.down.circle"
    }

    nonisolated static func watchedIcon(isWatched: Bool) -> String {
        isWatched ? "eye.slash" : "eye"
    }

    nonisolated static func deleteTitle(mediaType: String) -> String {
        "Slett fra bibliotek…"
    }

    nonisolated static func deleteSeasonTitle(seasonNumber: Int) -> String {
        seasonNumber == 0 ? "Slett Spesialer" : "Slett sesong \(seasonNumber)"
    }

    var body: some View {
        LunaSheetContainer(
            title: item.title,
            titleUsesSerif: true,
            width: .narrow,
            onClose: onClose
        ) {
            LunaListGroup(showsSurface: false) {
                if canReadOverview {
                    LunaSelectableRow(
                        title: "Les hele handlingen",
                        leadingSystemImage: "text.alignleft",
                        showsChevron: true,
                        externalIsFocused: focusedAction == .readOverview
                    ) {
                        onReadOverview()
                    }
                    .focused($focusedAction, equals: .readOverview)
                    .prefersDefaultFocus(defaultAction == .readOverview, in: moreSheetFocusNamespace)

                    LunaSelectableRowDivider()
                }

                LunaSelectableRow(
                    title: watchedActionTitle,
                    leadingSystemImage: Self.watchedIcon(isWatched: item.watched),
                    isSelected: item.watched,
                    externalIsFocused: focusedAction == .toggleWatched
                ) {
                    onToggleWatched()
                }
                .focused($focusedAction, equals: .toggleWatched)
                .prefersDefaultFocus(defaultAction == .toggleWatched, in: moreSheetFocusNamespace)

                if let seasonNum = selectedSeasonNumber,
                   let seasonWatchedActionTitle,
                   let onToggleSeasonWatched {
                    LunaSelectableRowDivider()

                    LunaSelectableRow(
                        title: seasonWatchedActionTitle,
                        leadingSystemImage: Self.watchedIcon(isWatched: isSelectedSeasonWatched),
                        isSelected: isSelectedSeasonWatched,
                        externalIsFocused: focusedAction == .toggleSeasonWatched
                    ) {
                        onToggleSeasonWatched(seasonNum)
                    }
                    .focused($focusedAction, equals: .toggleSeasonWatched)
                }

                if shouldShowMonitorButton {
                    LunaSelectableRowDivider()

                    LunaSelectableRow(
                        title: monitorTitle,
                        leadingSystemImage: monitorIcon,
                        trailingText: Self.monitorStatusLabel(item: item),
                        trailingTextProminent: item.isMonitoredFlag,
                        isSelected: item.isMonitoredFlag,
                        externalIsFocused: focusedAction == .monitor
                    ) {
                        onToggleMonitor()
                    }
                    .focused($focusedAction, equals: .monitor)
                }

                if canDeleteSelectedSeason, let seasonNum = selectedSeasonNumber, let onDeleteSeason {
                    LunaSelectableRowDivider()

                    LunaSelectableRow(
                        title: Self.deleteSeasonTitle(seasonNumber: seasonNum),
                        leadingSystemImage: "trash",
                        isDestructive: true,
                        showsChevron: true,
                        externalIsFocused: focusedAction == .deleteSeason
                    ) {
                        onDeleteSeason(seasonNum)
                    }
                    .focused($focusedAction, equals: .deleteSeason)
                }

                if shouldShowDeleteButton {
                    LunaSelectableRowDivider()

                    LunaSelectableRow(
                        title: Self.deleteTitle(mediaType: item.mediaType),
                        leadingSystemImage: "trash",
                        isDestructive: true,
                        showsChevron: true,
                        externalIsFocused: focusedAction == .deleteTitle
                    ) {
                        onDeleteTitle()
                    }
                    .focused($focusedAction, equals: .deleteTitle)
                }
            }
            .defaultFocus($focusedAction, defaultAction, priority: .userInitiated)
            .focusScope(moreSheetFocusNamespace)
        }
        .onAppear {
            focusedAction = defaultAction
        }
    }

    private var monitorTitle: String {
        Self.monitorTitle(item: item)
    }

    private var monitorIcon: String {
        Self.monitorIcon(item: item)
    }
}

struct DetailOverviewSheetView: View {
    let item: TvItemDetail
    let overview: String
    let onClose: () -> Void

    @FocusState private var focusedChunkIndex: Int?
    @State private var contentHeight: CGFloat = 280
    @Namespace private var overviewFocusNamespace

    private static let topScrollFadeHeight: CGFloat = 12
    private static let bottomScrollFadeHeight: CGFloat = 14
    nonisolated static let maxScrollAreaHeight: CGFloat = 620

    nonisolated static func resolvedScrollHeight(
        contentHeight: CGFloat,
        maxHeight: CGFloat = maxScrollAreaHeight
    ) -> CGFloat {
        min(max(contentHeight, 96), maxHeight)
    }

    private var focusableParagraphs: [String] {
        Self.makeFocusableChunks(from: overview)
    }

    nonisolated static func makeFocusableChunks(from raw: String) -> [String] {
        let explicit = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var chunks: [String] = []
        for block in explicit {
            if block.count <= 280 {
                chunks.append(block)
                continue
            }
            var current = ""
            for sentence in block.components(separatedBy: ". ") {
                let piece = sentence.hasSuffix(".") ? sentence : "\(sentence)."
                if current.isEmpty {
                    current = piece
                } else if current.count + piece.count + 1 <= 280 {
                    current += " \(piece)"
                } else {
                    chunks.append(current)
                    current = piece
                }
            }
            if !current.isEmpty {
                if !block.hasSuffix(".") && current.hasSuffix(".") {
                    current.removeLast()
                }
                chunks.append(current)
            }
        }
        return chunks.isEmpty ? [raw] : chunks
    }

    var body: some View {
        let paragraphs = focusableParagraphs
        let isScrollable = contentHeight > Self.maxScrollAreaHeight + 2

        LunaSheetContainer(
            title: item.title,
            titleUsesSerif: true,
            width: .narrow,
            maxHeight: 860,
            onClose: onClose
        ) {
            ScrollView(.vertical, showsIndicators: isScrollable) {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(Array(paragraphs.enumerated()), id: \.offset) { index, paragraph in
                        Text(paragraph)
                            .lunaEditorialBodyStyle()
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .focusable(true)
                            .focusEffectDisabled(true)
                            .focused($focusedChunkIndex, equals: index)
                            .prefersDefaultFocus(index == 0, in: overviewFocusNamespace)
                    }
                }
                .padding(.leading, 24)
                .padding(.vertical, 6)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(LunaTheme.tabActiveThread.opacity(0.60))
                        .frame(width: 3)
                        .padding(.vertical, 10)
                        .allowsHitTesting(false)
                }
                .onGeometryChange(for: CGFloat.self) { geo in
                    geo.size.height
                } action: { newHeight in
                    if newHeight > 10, abs(contentHeight - newHeight) > 1 {
                        contentHeight = newHeight
                    }
                }
            }
            .frame(height: Self.resolvedScrollHeight(contentHeight: contentHeight))
            .lunaVerticalScrollFadeMask(
                enabled: isScrollable,
                topHeight: Self.topScrollFadeHeight,
                bottomHeight: Self.bottomScrollFadeHeight
            )
            .defaultFocus($focusedChunkIndex, 0, priority: .userInitiated)
            .focusScope(overviewFocusNamespace)
        }
        .onAppear {
            focusedChunkIndex = 0
        }
    }
}
