import SwiftUI

struct MobileRouteItem: Hashable, Identifiable {
    let id: String
    let mediaType: String
    let itemId: String
    let title: String

    init(card: TvMediaCard) {
        self.mediaType = card.mediaType
        self.itemId = card.itemId
        self.title = card.title
        self.id = "\(card.mediaType):\(card.itemId)"
    }

    init(mediaType: String, itemId: String, title: String) {
        self.mediaType = mediaType
        self.itemId = itemId
        self.title = title
        self.id = "\(mediaType):\(itemId)"
    }
}

enum MobilePosterGrid {
    /// Two columns on iPhone; three (portrait) or five (landscape) beside the iPad sidebar.
    static func columns(for sizeClass: UserInterfaceSizeClass?) -> [GridItem] {
        sizeClass == .regular
            ? [GridItem(.adaptive(minimum: 144), spacing: 18, alignment: .top)]
            : [GridItem(.adaptive(minimum: 118), spacing: 14, alignment: .top)]
    }
}

struct MobilePosterCard: View {
    let card: TvMediaCard
    let client: LunaCoreClient?
    /// `nil` fills the grid cell.
    var width: CGFloat? = 132

    private static let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Color.clear
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                .frame(width: width, height: width.map { ($0 * 1.5).rounded() })
                .overlay { artwork }
                .clipShape(Self.shape)
                .overlay(Self.shape.strokeBorder(LunaTheme.warmSpecular.opacity(0.08), lineWidth: 0.7))
                .overlay(alignment: .bottom) {
                    if let pct = card.progress?.percent, pct > 1, pct < 99 {
                        progressBar(pct / 100.0)
                    }
                }
                .overlay(alignment: .topTrailing) { statusMark }

            VStack(alignment: .leading, spacing: 2) {
                Text(card.title)
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.linenPrimary)
                    .lineLimit(1)
                if let sub = subtitleText {
                    Text(sub)
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(LunaTheme.sandMuted)
                        .lineLimit(1)
                }
            }
            .frame(width: width, alignment: .leading)
        }
        .contentShape(Rectangle())
    }

    private var artwork: some View {
        CachedArtworkView(
            url: client?.resolveArtworkURL(card.posterUrl, target: .poster2x),
            client: client,
            maxPixelSize: width == nil ? 720 : 480,
            blurHash: card.blurHash,
            dominantColor: card.dominantColor,
            placeholderSymbol: card.mediaType == "series" ? "tv" : "film"
        )
    }

    @ViewBuilder
    private var statusMark: some View {
        if card.isCardWatched {
            Image(systemName: "checkmark.circle.fill")
                .font(LunaTheme.Font.caption)
                .foregroundStyle(LunaTheme.champagneLight)
                .padding(6)
                .background(Circle().fill(LunaTokens.Surface.canvas.opacity(0.75)))
                .padding(6)
        }
    }

    private var subtitleText: String? {
        if let year = card.year {
            return String(year)
        }
        return card.mediaType == "series" ? "Serie" : nil
    }

    private func progressBar(_ fraction: Double) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.black.opacity(0.55))
                Rectangle()
                    .fill(LunaTheme.champagneLight)
                    .frame(width: geo.size.width * min(1, max(0, fraction)))
            }
        }
        .frame(height: 3.5)
        .clipShape(Capsule())
        .padding(.horizontal, 6)
        .padding(.bottom, 6)
    }
}

/// Landscape card for resume and upcoming episodes.
struct MobileContinueCard: View {
    let card: TvMediaCard
    let client: LunaCoreClient?
    var isUpcoming = false
    var width: CGFloat = 256

    private var height: CGFloat { (width * 9.0 / 16.0).rounded() }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                CachedArtworkView(
                    url: client?.resolveArtworkURL(card.preferredLandscapePath ?? card.posterUrl, target: .landscape2x),
                    client: client,
                    maxPixelSize: 640,
                    blurHash: card.blurHash,
                    dominantColor: card.dominantColor,
                    placeholderSymbol: "play.rectangle"
                )
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    LinearGradient(
                        colors: [.clear, LunaTokens.Surface.canvas.opacity(0.85)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(LunaTheme.warmSpecular.opacity(0.10), lineWidth: 0.7)
                )

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        if let label = isUpcoming ? card.upcomingPillText : episodeLabel {
                            Text(label)
                                .font(LunaTheme.Font.badge)
                                .foregroundStyle(LunaTheme.champagneLight)
                        }
                        Spacer()
                        if !isUpcoming {
                            Image(systemName: "play.fill")
                                .font(LunaTheme.Font.badge)
                                .foregroundStyle(LunaTheme.linenPrimary)
                                .padding(6)
                                .background(Circle().fill(LunaTokens.Surface.canvas.opacity(0.68)))
                        }
                    }
                    if !isUpcoming, let pct = card.progress?.percent, pct > 1 {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.20))
                                Capsule()
                                    .fill(LunaTheme.champagneLight)
                                    .frame(width: geo.size.width * min(1, max(0, pct / 100.0)))
                            }
                        }
                        .frame(height: 3.5)
                    }
                }
                .padding(10)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(card.title)
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.linenPrimary)
                    .lineLimit(1)
                if let subtitle = isUpcoming ? card.cleanUpcomingSubtitle : card.handheldContinueSubtitle {
                    Text(subtitle)
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(LunaTheme.sandMuted)
                        .lineLimit(1)
                }
            }
            .frame(width: width, alignment: .leading)
        }
    }

    private var episodeLabel: String? {
        if let code = card.episodeCode, !code.isEmpty {
            return code
        }
        if let s = card.progress?.season ?? card.nextUp?.season ?? card.directPlayTarget?.season,
           let e = card.progress?.episode ?? card.nextUp?.episode ?? card.directPlayTarget?.episode {
            return String(format: "S%02dE%02d", s, e)
        }
        return nil
    }
}

struct MobileShelfSection: View {
    let row: TvShelfRow
    let client: LunaCoreClient?
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var isWide: Bool { sizeClass == .regular }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(row.title)
                .font(LunaTheme.Font.sectionSerif)
                .foregroundStyle(LunaTheme.linenPrimary)
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(row.items) { card in
                        NavigationLink(value: MobileRouteItem(card: card)) {
                            if row.isUpcomingRow {
                                MobileContinueCard(card: card, client: client, isUpcoming: true, width: isWide ? 256 : 212)
                            } else if row.isContinueRow {
                                MobileContinueCard(card: card, client: client, width: isWide ? 300 : 256)
                            } else {
                                MobilePosterCard(card: card, client: client, width: isWide ? 156 : 132)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}
