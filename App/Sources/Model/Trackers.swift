import AsaCore
import Foundation

/// The accounts of the trackers. The client ID of each site is a setting. The token is in the Keychain.
enum TrackerAccounts {
    static func clientKey(_ kind: TrackerKind) -> String { "tracker.\(kind.rawValue).client" }
    private static func tokenKey(_ kind: TrackerKind) -> String { "tracker.\(kind.rawValue)" }

    static func clientID(_ kind: TrackerKind) -> String {
        (UserDefaults.standard.string(forKey: clientKey(kind)) ?? "").trimmingCharacters(in: .whitespaces)
    }

    static func token(_ kind: TrackerKind) -> String? { Keychain.secret(tokenKey(kind)) }

    static func setToken(_ token: String?, for kind: TrackerKind) { Keychain.setSecret(token, for: tokenKey(kind)) }

    /// The numbers that go to the trackers.
    @MainActor static let queue = ProgressQueue()

    /// A UI test sends the calls of the trackers to the test server.
    private static let base = ProcessInfo.processInfo.environment["ASABUNKO_TRACKER_BASE"].flatMap(URL.init(string:))

    static func tracker(_ kind: TrackerKind) -> Tracker {
        Tracker(kind: kind, clientID: clientID(kind), token: token(kind), fetcher: appFetcher, base: base)
    }
}

extension AppModel {
    /// Sends the progress of a book to each of its trackers. A tracker gets only a number that is higher than its own.
    /// A failed call tries again at the next change of the book.
    func sendProgress(of id: Book.ID) {
        guard let book = book(id), !book.tracking.isEmpty else { return }
        for link in book.tracking {
            guard TrackerAccounts.token(link.kind) != nil,
                  let chapters = Tracker.progress(page: book.page, pageCount: book.pageCount, finished: book.finished, sent: link.sent)
            else { continue }
            Task { await TrackerAccounts.queue.add(chapters, to: link) { await send($0, to: link) } }
        }
    }

    /// Sends a number to an entry of a tracker, when a book still has the link and the tracker does not have the number.
    private func send(_ chapters: Int, to link: TrackLink) async {
        func same(_ other: TrackLink) -> Bool { other.kind == link.kind && other.id == link.id }
        guard library.books.contains(where: { $0.tracking.contains { same($0) && $0.sent < chapters } }) else { return }
        do {
            let now = try await TrackerAccounts.tracker(link.kind).setProgress(of: link, chapters: chapters)
            changeLibrary { library in
                for book in library.books.indices {
                    for place in library.books[book].tracking.indices where same(library.books[book].tracking[place]) {
                        library.books[book].tracking[place].sent = max(library.books[book].tracking[place].sent, now)
                    }
                }
            }
        } catch TrackerError.notSignedIn {
            fault = String(localized: "Sign in to \(link.kind.name) again in Settings to send your progress.")
        } catch {}
    }

    /// Links a book to an entry of a tracker, and sends the progress at once.
    func track(_ id: Book.ID, with hit: TrackerHit, on kind: TrackerKind) {
        update(id) { book in
            book.tracking.removeAll { $0.kind == kind }
            book.tracking.append(TrackLink(kind: kind, id: hit.id, title: hit.title))
        }
        sendProgress(of: id)
    }

    func untrack(_ id: Book.ID, from kind: TrackerKind) {
        update(id) { $0.tracking.removeAll { $0.kind == kind } }
    }
}
