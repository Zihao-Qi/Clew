import ClewCore
import ClewDomain
import SwiftUI

/// Settings › History › Goals reached (SPEC 2026-12-09, *user*): each goal that reached
/// its total, the latest first, with how often and when; **Next round** brings one whose
/// current round is reached back to Goals & Later.
struct GoalsReachedSection: View {
    let model: AppModel
    /// Bumped by Settings when it reads the pane again.
    let reads: Int
    @State private var goals: [GoalReached] = []
    @State private var failure: String?

    var body: some View {
        Section {
            if goals.isEmpty && failure == nil {
                Text("No goal reached yet.")
                    .foregroundStyle(.secondary)
                    .debugFrame("goalsReachedEmpty")
            }
            ForEach(goals) { goal in
                HStack(spacing: 8) {
                    Image(systemName: "flag.checkered")
                        .foregroundStyle(.secondary)
                        .frame(width: 18)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: goal.title).lineLimit(1)
                        Text(Self.line(goal))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer()
                    if goal.canStartNextRound {
                        Button("Next round") { nextRound(goal) }
                            .accessibilityLabel(Text("Start a next round of \(goal.title)"))
                            .debugFrame("goalNextRound:\(goal.id)")
                    }
                }
                .debugFrame("goalReached:\(goal.id)")
            }
            if let failure {
                Text(verbatim: failure).font(.caption).foregroundStyle(.red)
            }
        } header: {
            Text("Goals reached")
        } footer: {
            Text("Next round starts the goal again from zero, back in Goals & Later.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .onAppear(perform: read)
        .onChange(of: reads) { _, _ in read() }
        // A goal reached or restarted while History stays open (Gemini review), as the month;
        // or deleted on the Board, which leaves Today as it was.
        .onChange(of: model.refreshGeneration) { _, _ in read() }
    }

    private func read() {
        if let read = model.goalsReached() {
            goals = read
            failure = nil
        } else {
            goals = []
            failure = String(localized: "Couldn't read your goals. Try again.")
        }
    }

    private func nextRound(_ goal: GoalReached) {
        let failed = model.startNextRound(goalId: goal.id)
        read()
        failure = failed ?? failure
    }

    /// "Total 30 · reached Sat, Dec 5", or with more rounds "Total 30 · reached 3 times, last Sat, Dec 5".
    static func line(_ goal: GoalReached) -> String {
        let day = SettingsView.dayText(goal.lastDay)
        return goal.times == 1
            ? String(localized: "Total \(goal.target) · reached \(day)")
            : String(localized: "Total \(goal.target) · reached \(goal.times) times, last \(day)")
    }
}
