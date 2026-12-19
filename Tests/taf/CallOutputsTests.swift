import Foundation

/// The call screen's Audio (`CallOutputs`): named and drawn as the output in use, and what a click on it does.
let tafCallOutputsTests: [Test] = [
    Test("Audio is named as the output in use, without direction characters; Audio itself when it has no name that draws") {
        let speakers = CallOutput(id: 55, name: "Built-in Output", kind: .builtIn)
        let phones = CallOutput(id: 80, name: "\u{202E}AirPods Pro\u{202C}", kind: .bluetooth)
        try expectEqual(CallOutputs(all: [speakers, phones], current: 80).label, "AirPods Pro")
        try expectEqual(CallOutputs(all: [speakers, phones], current: 80).symbol, "headphones")
        try expectEqual(CallOutputs(all: [speakers], current: 55).symbol, "speaker.wave.2.fill")
        // Not listed, or blank: the button says Audio, with a speaker.
        try expectEqual(CallOutputs(all: [speakers], current: 9).label, nil)
        try expectEqual(CallOutputs(all: [CallOutput(id: 1, name: " \u{200E} ", kind: .other)], current: 1).label, nil)
        try expectEqual(CallOutputs.none.label, nil)
        try expectEqual(CallOutputs.none.symbol, "speaker.wave.2.fill")
    },
    Test("a click on Audio lists the outputs when there are two or more, and says it's the only one otherwise") {
        let a = CallOutput(id: 1, name: "A", kind: .builtIn)
        let b = CallOutput(id: 2, name: "B", kind: .display)
        try expectEqual(CallOutputs(all: [a, b], current: 1).click, .list)
        try expectEqual(CallOutputs(all: [a], current: 1).click, .alone)
        try expectEqual(CallOutputs.none.click, .alone)
        try expectEqual(b.symbol, "tv")
        try expectEqual(CallOutput(id: 3, name: "Living room", kind: .airPlay).symbol, "airplayaudio")
    },
    Test("a picked output that's gone gives way to the system's default; one still there, or none picked, stays") {
        try expectEqual(CallOutputs.fallback(picked: 80, listed: [55, 75], systemDefault: 55), 55)
        try expectEqual(CallOutputs.fallback(picked: 80, listed: [55, 80], systemDefault: 55), nil)
        try expectEqual(CallOutputs.fallback(picked: nil, listed: [55], systemDefault: 55), nil)
        // A read that lists nothing failed: the call stays on the headset, never moved to the speakers.
        try expectEqual(CallOutputs.fallback(picked: 80, listed: [], systemDefault: 55), nil)
    },
]
