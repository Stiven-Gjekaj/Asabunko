import AsaCore
import SwiftUI

/// The error of a list that comes in pages, with a button to try again.
struct PageFault<Content: Sendable, Place: Sendable>: View {
    let pages: PageLoader<Content, Place>
    var title: LocalizedStringKey = "The source did not answer"

    var body: some View {
        ContentUnavailableView(title, systemImage: "wifi.exclamationmark", description: Text(pages.fault?.localizedDescription ?? ""))
        Button("Try again") { Task { await pages.tryAgain() } }
            .buttonStyle(PillButtonStyle())
            .frame(maxWidth: .infinity)
    }
}

/// The end of a list that comes in pages: the progress, the error, or the button for more.
struct PageEnd<Content: Sendable, Place: Sendable>: View {
    let pages: PageLoader<Content, Place>
    var title: LocalizedStringKey = "The source did not answer"
    let more: () -> Void

    var body: some View {
        if pages.loading {
            ProgressView().frame(maxWidth: .infinity).padding()
        } else if pages.fault != nil, !pages.refreshFailed {
            PageFault(pages: pages, title: title)
        } else if pages.next != nil {
            Button("Load more", action: more)
                .buttonStyle(PillButtonStyle())
                .frame(maxWidth: .infinity)
        }
    }
}
