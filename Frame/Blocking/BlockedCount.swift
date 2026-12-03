import Foundation

/// What blocking stopped on the page on screen, as WebKit reports it.
nonisolated struct BlockedCount: Equatable {
    /// Requests that were never sent.
    private(set) var requests = 0
    /// The hosts they were for, without `www.`.
    private(set) var domains: Set<String> = []

    /// The request reported last, and the rule lists that reported it. WebKit reports a request
    /// once for each list whose rules block it, one after another, and Frame's rules are split
    /// over several lists.
    private var last: (url: URL, lists: Set<String>)?

    /// - Parameter list: the identifier of the rule list that blocked it.
    mutating func record(_ url: URL, list: String) {
        if let last, last.url == url, !last.lists.contains(list) {
            self.last?.lists.insert(list) // the same request again, by another list
            return
        }
        last = (url, [list])
        requests += 1
        if let host = url.displayHost { domains.insert(host) }
    }

    static func == (a: Self, b: Self) -> Bool { a.requests == b.requests && a.domains == b.domains }
}
