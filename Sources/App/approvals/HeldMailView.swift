import SwiftUI

/// A held mail send as it will leave, on its Needs you card, as the iPad's `HeldMailView`: To, Cc, Bcc and From whole, the
/// subject, what the call does besides send, the body as it goes (plain, never a link or markup), and each file as the taf's
/// own label beside the file it actually sends. Every line is KIFF's.
struct HeldMailView: View {
    @Environment(\.words) private var words
    let mail: HeldMail

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            field(words("needs_you.mail.to"), mail.to.joined(separator: ", "), id: "to")
            if !mail.cc.isEmpty { field(words("needs_you.mail.cc"), mail.cc.joined(separator: ", "), id: "cc") }
            if !mail.bcc.isEmpty { field(words("needs_you.mail.bcc"), mail.bcc.joined(separator: ", "), id: "bcc") }
            if let from = mail.from { field(words("needs_you.mail.from"), from, id: "from") }
            if let subject = mail.subject { field(words("needs_you.mail.subject"), subject, id: "subject") }
            ForEach(flags, id: \.self) { line in
                Text(verbatim: line).font(.system(size: 12)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
            }
            // The body as it goes, the disclosure line included: plain text, never a link or markup.
            Text(verbatim: mail.body)
                .font(.system(size: 14)).foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.soft.opacity(0.08)))
                .accessibilityIdentifier("held.mail.body")
            // Each file: the taf's own label, then the file it sends, whole. Never drawn as a checked file.
            ForEach(Array(mail.attachments.enumerated()), id: \.offset) { _, file in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: words("needs_you.mail.attached_by_taf", ["name": file.name])).font(.system(size: 13)).foregroundColor(Theme.ink)
                    Text(verbatim: Self.withSize(words("needs_you.mail.attached_file", ["file": file.file]), file.size))
                        .font(.system(size: 12)).foregroundColor(Theme.soft)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("held.mail.file")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("held.mail")
    }

    /// What the call does besides send, in the card's words, when KIFF says so.
    private var flags: [String] {
        [mail.reply ? words("needs_you.mail.reply") : nil,
         mail.draft ? words("needs_you.mail.draft") : nil,
         mail.signature ? words("needs_you.mail.signature") : nil].compactMap { $0 }
    }

    private func field(_ label: String, _ value: String, id: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: label).font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.soft)
            Text(verbatim: value).font(.system(size: 14)).foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("held.mail." + id)
    }

    nonisolated static func size(_ bytes: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
    nonisolated static func withSize(_ line: String, _ bytes: Int?) -> String { bytes.map { line + " · " + size($0) } ?? line }
}
