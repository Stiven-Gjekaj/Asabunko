import SwiftUI

/// A cover from the network.
struct RemoteCover: View {
    let request: URLRequest?
    var title: String = ""
    @State private var image: UIImage?

    var body: some View {
        CoverShape(image: image, title: title)
            .task(id: request?.url) {
                guard let request else { return }
                image = await PageImages.shared.image(.remote(request), maxPixels: 600)
            }
    }
}

/// A grid of covers with titles, for a page of a catalog or of a source.
struct CoverGrid<Item: Identifiable, Destination: View>: View {
    let items: [Item]
    let title: (Item) -> String
    let subtitle: (Item) -> String?
    let cover: (Item) -> URLRequest?
    let destination: (Item) -> Destination

    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 160), spacing: 16, alignment: .top)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 22) {
            ForEach(items) { item in
                NavigationLink { destination(item) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        RemoteCover(request: cover(item), title: title(item))
                        Text(title(item)).font(Karla.font(14, .bold)).lineLimit(2).multilineTextAlignment(.leading)
                        if let subtitle = subtitle(item) {
                            Text(subtitle).font(Karla.font(12)).foregroundStyle(Palette.textSecondary).lineLimit(1)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
