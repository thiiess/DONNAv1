import SwiftUI

struct ProposalFeedView: View {
    let orchestrator: InteractionOrchestrator

    var body: some View {
        ScrollView {
            ProposalCard(orchestrator: orchestrator)
                .padding(.vertical, 8)
        }
    }
}
