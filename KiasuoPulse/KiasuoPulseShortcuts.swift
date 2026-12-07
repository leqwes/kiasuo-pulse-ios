import AppIntents

struct KiasuoPulseShortcuts: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor = .red

    @AppShortcutsBuilder
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RefreshKiasuoIslandIntent(),
            phrases: [
                "Обнови островок \(.applicationName)",
                "Обнови уроки \(.applicationName)",
                "Обновить \(.applicationName)",
                "Проверь оценки в \(.applicationName)"
            ],
            shortTitle: "Обновить островок",
            systemImageName: "arrow.triangle.2.circlepath"
        )
    }
}
