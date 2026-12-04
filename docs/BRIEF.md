# Barlist

Туду-лист для одного человека, который живёт только в меню-баре Mac: задачи разложены по дереву проектов, как папки в Finder, а всё выполненное и удалённое остаётся в истории.

Bundle id: `com.anton.barlist`. Исследование: [research/menubar-todo.md](research/menubar-todo.md).

## Replaces
Бумажные списки и текстовый файл с задачами.

## Main jobs
1. Быстро записать задачу: хоткей, текст, Return. Задача попадает в выбранный проект или во «Входящие».
2. Разобрать и выполнить: пройти по дереву проектов, отметить, отредактировать, удалить или перенести задачу. Переносят перетаскиванием или ⌘] и ⌘[.
3. Найти, что было: История выполненных и удалённых задач по датам, с поиском и восстановлением.

## Data
- Project: title, parent (Project?), children, sortIndex, isExpanded, createdAt, deletedAt?
- TaskItem: title, project (Project?, если nil, то «Входящие»), sortIndex, createdAt, completedAt?, deletedAt?, dueDate? (срок, только день; S-060)
- TaskEvent: kind (created / completed / uncompleted / deleted / restored / renamed), taskTitle, projectPath, date. Это журнал Истории.

Схема с первого дня готова к CloudKit: связи опциональны, у полей есть значения по умолчанию, нет `.unique`.

## Shape
Только меню-бар (LSUIElement, без Dock). NSStatusItem открывает NSPanel или NSPopover шириной ~360 pt. Внутри две страницы: «Задачи», то есть дерево проектов с задачами на NSOutlineView, и «История». Окно настроек открывается из панели.
macOS 26 or later. Local data (SwiftData). Works offline. No accounts.

## System hooks
- Status item со своим template-глифом фиксированной ширины: тот же рисунок, что у иконки приложения (полоска меню-бара и панель с галочкой).
- Глобальный хоткей открыть панель с фокусом в поле ввода, через KeyboardShortcuts. Переназначается в настройках, по умолчанию ⌃⌥Space (decided by the agent).
- Запуск при входе через SMAppService.
- Клавиатура как в Finder и OmniFocus: ↑↓ ←→, ⌥ для поддерева, Return, Space, ⌘⌫, ⌘] и ⌘[, ⌘↑ и ⌘↓, ⌘Z, Esc.

## Reference
Отдельного приложения-образца нет (decided by the agent). Поведение дерева берём у списка Finder и outline OmniFocus, Историю у Logbook в Things, быстрый ввод у Quick Entry в Things.

## Look
Нативный, как встроенное приложение macOS 26, с системным акцентным цветом. Свой стиль не нужен: вид Finder и привычные сочетания клавиш делают дерево понятным без обучения.

## Architecture decisions (2026-11-26)
- Распространение: сначала для себя (ad-hoc подпись, установка в ~/Applications), потом с сайта или GitHub (Developer ID и нотаризация). Mac App Store не нужен, но песочницу держим включённой: она ничему не мешает.
- Панель: NSPanel без стрелки, сразу под иконкой (non-activating, становится key-окном, закрывается по клику снаружи и Esc). NSPopover и MenuBarExtra не используем.
- Дерево: NSOutlineView через NSViewRepresentable. Остальной интерфейс на SwiftUI.
- Данные: SwiftData, схема совместима с CloudKit.
- Хоткей: пакет KeyboardShortcuts (sindresorhus).
- Процесс: работа идёт по вехам M1–M6 из STORIES.md, после каждой вехи пауза на просмотр пользователем.

## Not in version one
- Синхронизация с iCloud и приложение для iPhone (later: iCloud sync, схема уже готова).
- Дедлайны, напоминания, ввод естественным языком, теги, приоритеты, повторы.
- Заметки к задачам, экспорт, Shortcuts и CLI, счётчик на иконке.
