import SwiftUI
import SetCraftCore

/// Zeigt das Album-Cover des geladenen Tracks. Lädt asynchron über
/// `ArtworkReader`; während des Ladens und wenn kein Cover hinterlegt ist,
/// bleibt nur der leere Rahmen stehen — die Player-Header-Höhe bleibt
/// dadurch konstant, unabhängig vom Cover-Status.
///
/// Ein Klick auf das Cover zeigt es gross in einem Popover (Esc oder Klick
/// daneben schliesst es). Ohne Cover gibt es nichts zu vergrössern, dann ist
/// es auch nicht klickbar.
struct ArtworkView: View {
    let url: URL?
    let size: CGFloat

    @State private var image: NSImage?
    @State private var showsLarge = false
    @State private var pushedCursor = false

    var body: some View {
        Button {
            showsLarge = true
        } label: {
            thumbnail
        }
        .buttonStyle(.plain)
        .disabled(image == nil)
        .help(image == nil ? "" : String(localized: "Show cover in large size"))
        .onHover { inside in
            // Nur zurücknehmen, was selbst gesetzt wurde — sonst bringt ein
            // Cover, das beim Darüberfahren erscheint oder verschwindet, den
            // Cursor-Stapel durcheinander.
            if inside, image != nil, !pushedCursor {
                NSCursor.pointingHand.push()
                pushedCursor = true
            } else if !inside, pushedCursor {
                NSCursor.pop()
                pushedCursor = false
            }
        }
        .popover(isPresented: $showsLarge, arrowEdge: .bottom) {
            if let image {
                LargeArtwork(image: image)
            }
        }
        .task(id: url) {
            showsLarge = false
            await loadArtwork()
        }
    }

    private var thumbnail: some View {
        RoundedRectangle(cornerRadius: Theme.Metrics.radius)
            .fill(Theme.Palette.surface)
            .frame(width: size, height: size)
            .overlay {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size, height: size)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Metrics.radius))
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Metrics.radius)
                    .strokeBorder(Theme.Palette.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
    }

    private func loadArtwork() async {
        guard let url else {
            image = nil
            return
        }
        let data = await ArtworkReader.loadArtwork(url: url)
        if Task.isCancelled { return }
        if let data, let nsImage = NSImage(data: data) {
            image = nsImage
        } else {
            image = nil
        }
    }
}

/// Das Cover in gross. Höchstens 512 pt an der langen Seite, damit es auch
/// auf kleinen Bildschirmen ins Fenster passt; kleine Cover werden nicht über
/// ihre eigene Grösse hinaus aufgeblasen, aber auch nicht unter 256 pt
/// gezeigt — sonst wäre das Popover kaum grösser als das Vorschaubild.
private struct LargeArtwork: View {
    let image: NSImage

    private var side: CGFloat {
        let longest = max(image.size.width, image.size.height)
        return min(512, max(256, longest))
    }

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(maxWidth: side, maxHeight: side)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Metrics.radius))
            .padding(12)
    }
}
