import SwiftUI

/// An email door's two answer settings on the Mac (design/door-switches-apple-mockup, frames 5 and 6), as the iPhone's
/// `DoorAnswerSettings`: "Answers any proven address" and "Sends its replies by itself", each a row of tafs cloud's title
/// and line, its ⓘ and its switch, drawn only when its words are whole. The switch shows the door as tafs cloud last
/// answered: on is signed on this Mac's key in tafs cloud's `on_prompt` words, off is a click.
struct DoorAnswerSettings: View {
    let door: TafDoors.Door
    @ObservedObject var doors: DoorsModel

    var body: some View {
        if let proven = door.words?.provenSenders, proven.whole {
            row(proven, isOn: door.provenSenders == true, id: "proven") { on in
                await doors.setAnswers(door, replies: false, on: on, prompt: proven.onPrompt)
            }
        }
        if let replies = door.words?.replies, replies.whole {
            row(replies, isOn: door.replies == "auto", id: "replies") { on in
                await doors.setAnswers(door, replies: true, on: on, prompt: replies.onPrompt)
            }
        }
    }

    private func row(_ words: TafDoors.Door.SettingText, isOn: Bool, id: String, set: @escaping (Bool) async -> Void) -> some View {
        DoorPanel {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: words.title).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: words.line).font(.system(size: 12.5)).foregroundColor(Theme.soft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                if let sheet = words.sheet { InfoSheetButton(sheet: sheet) }
                Toggle(isOn: Binding(get: { isOn }, set: { on in Task { await set(on) } })) { Text(verbatim: words.title) }
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .disabled(doors.busy)
                    .accessibilityIdentifier("door.answers." + id)
            }
        }
    }
}
