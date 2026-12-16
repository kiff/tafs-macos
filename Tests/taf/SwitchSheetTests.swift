import Foundation

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try JSONDecoder().decode(type, from: Data(json.utf8))
}

private let sheetJSON = #"{"title":"Pause every start","sections":[{"heading":"What it does","text":"Nothing starts Refunds until you resume."},{"heading":"What could go wrong","text":"A refund waits."}]}"#

let tafSwitchSheetTests: [Test] = [
    Test("a switch's sheet is read whole, in tafs cloud's words and order; Halt all and Pause every start carry theirs") {
        let knob = try decode(Knob.self, #"{"can_pause":true,"pause_sheet":\#(sheetJSON)}"#)
        try expectEqual(knob.pauseSheet?.title, "Pause every start")
        try expectEqual(knob.pauseSheet?.sections.map(\.heading), ["What it does", "What could go wrong"])
        try expectEqual(knob.pauseSheet?.sections.last?.text, "A refund waits.")
        let halt = try decode(Halt.self, #"{"state":"running","sheet":\#(sheetJSON)}"#)
        try expectEqual(halt.sheet?.sections.count, 2)
    },
    Test("no ⓘ without a whole sheet: none sent, no title, no section, a blank heading or text, or a wrong type") {
        try expectEqual(try decode(Knob.self, #"{"can_pause":true}"#).pauseSheet, nil)
        try expectEqual(try decode(Halt.self, #"{"state":"running"}"#).sheet, nil)
        let halves = [
            #"{"sections":[{"heading":"What it does","text":"x"}]}"#,
            #"{"title":"  ","sections":[{"heading":"What it does","text":"x"}]}"#,
            #"{"title":"Halt all","sections":[]}"#,
            #"{"title":"Halt all","sections":[{"heading":"What it does","text":"x"},{"heading":" ","text":"y"}]}"#,
            #"{"title":"Halt all","sections":[{"heading":"What it does"}]}"#,
            #"{"title":"Halt all","sections":"What it does"}"#,
            #"{"title":7,"sections":[{"heading":"What it does","text":"x"}]}"#,
        ]
        for half in halves {
            try expectEqual(try decode(Halt.self, #"{"state":"halted","sheet":\#(half)}"#).sheet, nil)
        }
        // A sheet that isn't whole never stops the rest of the answer being read.
        try expectEqual(try decode(Halt.self, #"{"state":"halted","sheet":"nope"}"#).state, .halted)
    },
]
