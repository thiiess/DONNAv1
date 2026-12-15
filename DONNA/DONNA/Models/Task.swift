import Foundation
import SwiftData

@Model class DONNATask {
    @Attribute(.unique) var id: UUID
    var title: String
    var notes: String?
    var status: TaskStatus
    var dueDate: Date?
    var dueTimeIncluded: Bool
    var priority: Priority
    var createdAt: Date
    var completedAt: Date?
    var dataLayer: DataLayer
    /// Another task that has to be done first (V2-S6), one level deep.
    var blockedByTaskId: UUID?

    init(id: UUID = UUID(), title: String, notes: String? = nil, status: TaskStatus = .open, dueDate: Date? = nil, dueTimeIncluded: Bool = false, priority: Priority = .none, createdAt: Date = Date(), completedAt: Date? = nil, dataLayer: DataLayer = .hot) {
        self.id = id
        self.title = title
        self.notes = notes
        self.status = status
        self.dueDate = dueDate
        self.dueTimeIncluded = dueTimeIncluded
        self.priority = priority
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.dataLayer = dataLayer
    }

    /// The task this one is waiting for, as long as that one is open.
    func blocker(in tasks: [DONNATask]) -> DONNATask? {
        guard let blockedByTaskId else { return nil }
        return tasks.first { $0.id == blockedByTaskId && $0.status == .open }
    }

    /// One level only: not itself, nothing that waits itself, and nothing if others wait for this task.
    static func possibleBlockers(for id: UUID?, in tasks: [DONNATask]) -> [DONNATask] {
        if let id, tasks.contains(where: { $0.status == .open && $0.blockedByTaskId == id }) { return [] }
        return tasks.filter { $0.status == .open && $0.id != id && $0.blocker(in: tasks) == nil }
            .sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
    }
}
