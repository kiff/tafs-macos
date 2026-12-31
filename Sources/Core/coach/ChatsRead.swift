import Foundation

/// How the list of chats stands: read, still reading, or not read and why (empty when there's no reason to give).
enum ChatsRead: Equatable {
    case reading, read
    case failed(String)

    /// What an empty list says: "none" only once read whole; while reading, that; not read, why, and Try again.
    static func emptyWords(_ state: ChatsRead, words: Words) -> (text: String, retry: Bool) {
        switch state {
        case .read: return (words("coach.chats.none"), false)
        case .reading: return (words("common.loading"), false)
        case .failed(let why): return (words("common.could_not_read_why", ["what": words("coach.chats.previous"), "why": why]), true)
        }
    }
}
