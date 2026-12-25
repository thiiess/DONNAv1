import SwiftUI
import SwiftData

struct ContentView: View {
    @State private var router = AppRouter.shared

    var body: some View {
        #if os(iOS)
        // DONNA sits in the middle: she connects the lists instead of being one of them.
        TabView(selection: $router.tab) {
            CalendarView()
                .tabItem { Label("Kalender", systemImage: "calendar") }
                .modifier(HintBadge(tab: .calendar))
                .tag(AppTab.calendar)
            TaskListView()
                .tabItem { Label("Aufgaben", systemImage: "checkmark.circle") }
                .modifier(HintBadge(tab: .tasks))
                .tag(AppTab.tasks)
            ChatView()
                .tabItem { Label("DONNA", systemImage: "bubble.left.and.bubble.right.fill") }
                .modifier(UnreadTabBadge())
                .tag(AppTab.donna)
            RoutineListView()
                .tabItem { Label("Routinen", systemImage: "arrow.clockwise") }
                .modifier(HintBadge(tab: .routines))
                .tag(AppTab.routines)
            SettingsView()
                .tabItem { Label(AppTab.settings.title, systemImage: AppTab.settings.icon) }
                .tag(AppTab.settings)
        }
        .toolbarBackground(DS.Colors.backgroundSecondary, for: .tabBar)
        .tint(DS.Colors.warmAccent)
        .overlay(alignment: .bottom) { UndoToastView().padding(.bottom, router.tab == .donna ? 190 : 100) }
        #if DEBUG
        .modifier(DemoSheet())
        #endif
        #else
        NavigationSplitView {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    // Wordmark — DONNA's own signature instead of a stock title.
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("Donna")
                            .font(.system(size: 26, weight: .semibold, design: .serif))
                            .foregroundStyle(DS.Colors.textPrimary)
                        Circle()
                            .fill(DS.Colors.warmAccent)
                            .frame(width: 7, height: 7)
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                    .padding(.bottom, 14)

                    ForEach(AppTab.allCases, id: \.self) { tab in
                        Button {
                            router.tab = tab
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: tab.icon)
                                    .frame(width: 20)
                                Text(tab.title).modifier(HintBadge(tab: tab))
                                Spacer()
                                if tab == .donna {
                                    SidebarUnreadBadge()
                                }
                            }
                            .foregroundStyle(
                                router.tab == tab ? DS.Colors.warmAccent : DS.Colors.textSecondary
                            )
                            .font(.body.weight(router.tab == tab ? .medium : .regular))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                router.tab == tab
                                    ? DS.Colors.warmAccent.opacity(0.15)
                                    : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
            }
            .background(DS.Colors.backgroundSecondary)
            .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 280)
        } detail: {
            switch router.tab {
            case .calendar: CalendarView()
            case .tasks:    TaskListView()
            case .routines: RoutineListView()
            case .donna:    ChatView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .settings: SettingsView()
            }
        }
        // A view pushed inside a detail-column NavigationStack (RoutineDetailView) is
        // retained by the split view's own column state, so swapping the detail content
        // — even with a fresh .id — leaves the pushed view on screen. Re-creating the
        // split view per tab discards that column state along with it.
        .id(router.tab)
        .tint(DS.Colors.warmAccent)
        .overlay(alignment: .bottom) { UndoToastView().padding(.bottom, router.tab == .donna ? 170 : 24) }
        #if DEBUG
        .modifier(DemoSheet())
        #endif
        #endif
    }
}

// The unread count lives in these small leaf views so a ChatMessage insert only
// re-renders the badge, not the entire TabView / NavigationSplitView.
#if os(iOS)
private struct UnreadTabBadge: ViewModifier {
    @Query(filter: #Predicate<ChatMessage> { !$0.isRead })
    private var unreadMessages: [ChatMessage]

    func body(content: Content) -> some View {
        let count = unreadMessages.filter { $0.role == .assistant }.count
        content.badge(count > 0 ? count : 0)
    }
}
#else
private struct SidebarUnreadBadge: View {
    @Query(filter: #Predicate<ChatMessage> { !$0.isRead })
    private var unreadMessages: [ChatMessage]

    var body: some View {
        let count = unreadMessages.filter { $0.role == .assistant }.count
        if count > 0 {
            Text("\(count)")
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(DS.Colors.warmAccent, in: Capsule())
                .foregroundStyle(DS.Colors.onAccent)
        }
    }
}
#endif

#Preview {
    ContentView()
}
