import Foundation
import Observation

@MainActor
@Observable
final class WorkflowDraft: Identifiable {
    let id: UUID
    var workflow: Workflow
    private(set) var saved: Workflow?

    init(_ workflow: Workflow, saved: Bool) {
        id = workflow.id
        self.workflow = workflow
        self.saved = saved ? workflow : nil
    }

    var isChanged: Bool { workflow != saved }

    func markSaved(_ workflow: Workflow) {
        self.workflow = workflow
        saved = workflow
    }

    func moveStep(at index: Int, by offset: Int) {
        let target = index + offset
        guard workflow.steps.indices.contains(index), workflow.steps.indices.contains(target) else { return }
        workflow.steps.swapAt(index, target)
    }
}
