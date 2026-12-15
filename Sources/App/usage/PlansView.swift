import AppKit
import SwiftUI

/// The plans, on their own screen, opened from Plan & usage's one row, for whoever manages billing: what kiff.dev sells
/// this account as one column of full-width cards, in KIFF's order, as Windows and Linux draw them (kiff/tafs
/// `vectors/plan-cards.json`, its kiff.dev cases). A card's button is "Get {plan} on kiff.dev", under KIFF's price, and
/// KIFF's checkout opens in the browser; otherwise its place says Current plan, KIFF's own line, or that it isn't sold here
/// (`Offering.webSlot`). Under the cards, KIFF's line on how the plans renew and cancel.
struct PlansView: View {
    @Environment(\.words) private var words
    @ObservedObject var model: UsageModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(words.line("usage.choose_plan")).font(.system(size: 17, weight: .semibold)).foregroundColor(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(words.line("common.done"), action: close).keyboardShortcut(.defaultAction)
            }
            .padding(16)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let why = model.offeringError {
                        Text(verbatim: why).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
                    }
                    if let offering = model.offering {
                        let plans = offering.plans
                        if plans.isEmpty {
                            if let none = offering.noneWords {
                                Text(verbatim: none).font(.system(size: 14)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
                            }
                        } else {
                            ForEach(Array(plans.enumerated()), id: \.element.id) { i, plan in
                                card(plan, in: offering, before: i > 0 ? plans[i - 1] : nil)
                            }
                        }
                        if let renews = offering.renews {
                            Text(verbatim: renews).font(.system(size: 13)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
                        }
                    } else if model.offeringError != nil {
                        Button(words.line("usage.read_again")) { Task { await model.loadOffering() } }
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .frame(minWidth: 440, idealWidth: 520, minHeight: 480)
        .background(Theme.background)
        .task { await model.loadOffering() }
    }

    /// One plan, full width: its name and who it's for, KIFF's price with its period, its button's place
    /// (`Offering.webSlot`), then its lines, under "Everything in {before}, plus:" where it builds on the plan before.
    private func card(_ plan: Offering.Item, in offering: Offering, before: Offering.Item?) -> some View {
        let listed = Offering.lines(plan, after: before)
        return VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: plan.name).font(.system(size: 18, weight: .bold, design: .rounded)).foregroundColor(Theme.ink)
            if let who = plan.who {
                Text(verbatim: who).font(.system(size: 14)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
            }
            if let price = offering.webPrice(plan), let period = offering.perMonth {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: price).font(.system(size: 24, weight: .bold, design: .rounded)).foregroundColor(Theme.ink)
                    Text(verbatim: period).font(.system(size: 13)).foregroundColor(Theme.soft)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("plans.price.\(plan.id)")
            }
            slot(plan, in: offering)
            if !listed.lines.isEmpty {
                if let everything = listed.everythingIn {
                    Eyebrow(text: words.line("plans.everything_in", ["plan": everything.name]))
                }
                ForEach(Array(listed.lines.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "checkmark").foregroundColor(Theme.ok).accessibilityHidden(true)
                        Text(verbatim: line).font(.system(size: 14)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).stroke(Theme.line))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plans.card.\(plan.id)")
    }

    @ViewBuilder private func slot(_ plan: Offering.Item, in offering: Offering) -> some View {
        switch offering.webSlot(plan) {
        case .choose:
            // KIFF's checkout, in the browser; never while the offering's last read failed, as on the iPhone.
            Button(words.line("billing.tier_on_web", ["plan": plan.name])) {
                if let url = model.upgradeURL(.plan(plan.id)) { NSWorkspace.shared.open(url) }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .frame(maxWidth: .infinity, alignment: .leading)
            .disabled(model.offeringError != nil)
            .accessibilityIdentifier("plans.buy.\(plan.id)")
        case .current:
            Text(words.line("plans.current")).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ok)
                .accessibilityIdentifier("plans.current.\(plan.id)")
        case .scheduled:
            line(plan.scheduledLine).accessibilityIdentifier("plans.scheduled.\(plan.id)")
        case .billedElsewhere:
            line(offering.billedElsewhere)
        case .cancelFirst:
            line(offering.cancelFirst)
        case .notPriced, .notAvailable:
            Text(words.line("plans.not_available")).font(.system(size: 13)).foregroundColor(Theme.soft)
                .accessibilityIdentifier("plans.unavailable.\(plan.id)")
        }
    }

    private func line(_ text: String?) -> some View {
        Text(verbatim: text ?? "").font(.system(size: 13)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
    }
}
