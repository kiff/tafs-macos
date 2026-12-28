import SwiftUI

/// Lists take the window's width and begin beside the sidebar; what's read keeps a line that can be read, in the middle.
let shellPageWidthMacTests: [Test] = [
    Test("lists begin beside the sidebar and take a large window's width; a reading column keeps its line, in the middle") {
        try expect(PageColumn.lists.rawValue > 1600, "a list ends somewhere past 1600")
        try expect(PageColumn.lists.startsBesideSidebar, "a list begins beside the sidebar")
        try expect(!PageColumn.reading.startsBesideSidebar && PageColumn.reading.rawValue <= 720, "a reading column stays a line that can be read")
        for file in ["overview/OverviewView.swift", "approvals/NeedsYou.swift", "connections/ConnectAppsView.swift",
                     "calendar/CalendarView.swift", "usage/UsageView.swift"] {
            let text = try String(contentsOfFile: "Sources/App/" + file, encoding: .utf8)
            try expect(text.contains(".pageColumn(.lists)"), "\(file) takes the window's width")
        }
    },
]
