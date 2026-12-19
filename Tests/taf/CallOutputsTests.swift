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
    Test("a picked output gives way to the default only when two raw reads both say it's gone; a blip or a failed read keeps it") {
        // Gone in both reads: the system's default.
        try expectEqual(CallOutputs.fallback(picked: 80, first: [55, 75], confirmed: [55, 75], systemDefault: 55), 55)
        // Gone, then back within the wait (a headset changing profile): the call stays on it.
        try expectEqual(CallOutputs.fallback(picked: 80, first: [55, 75], confirmed: [55, 75, 80], systemDefault: 55), nil)
        // Still there, or nothing picked: nothing moves.
        try expectEqual(CallOutputs.fallback(picked: 80, first: [55, 80], confirmed: [55, 80], systemDefault: 55), nil)
        try expectEqual(CallOutputs.fallback(picked: nil, first: [55], confirmed: [55], systemDefault: 55), nil)
        // A failed read (nil) or one listing nothing is no evidence: the headset call never moves to the speakers.
        try expectEqual(CallOutputs.fallback(picked: 80, first: nil, confirmed: [55], systemDefault: 55), nil)
        try expectEqual(CallOutputs.fallback(picked: 80, first: [55], confirmed: nil, systemDefault: 55), nil)
        try expectEqual(CallOutputs.fallback(picked: 80, first: [], confirmed: [], systemDefault: 55), nil)
        // The raw read has no per-device filter: a headset whose own properties fail to read is still listed, so not gone.
        try expect(!CallOutputs.gone(picked: 80, present: [55, 80]))
        try expect(CallOutputs.gone(picked: 80, present: [55]))
        try expect(!CallOutputs.gone(picked: 80, present: nil))
    },
]
