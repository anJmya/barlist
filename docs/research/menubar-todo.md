# Menu bar todo list

Исследование для MenuBar Todo List. Выполнено 2026-11-26.
[V] подтверждено источником, [K] из знаний, [U] не подтверждено, сначала проверить.

**Вопрос:** каким должен быть лучший туду-лист на Mac, который живёт только в меню-баре (без Dock и главного окна): добавление и удаление задач, редактирование, история, дерево проектов как в Finder.
**Решение, которое оно определяет:** что входит в первую версию и на каком стеке её строить.

## Findings

### Рынок
- Ни одно найденное приложение не сочетает три вещи сразу: только меню-бар, вложенное дерево проектов и журнал выполненных/удалённых задач. Маленькие приложения для меню-бара плоские намеренно, большие менеджеры держат дерево и историю в полноценном окне. [V] сводка рынка ниже
- ToDoBar ($2.99) прямо рекламирует отсутствие «folders, sub-folders, notes, tags»; Check Check Check ($2.99) продаёт себя как «no projects». [V](https://apps.apple.com/us/app/todobar-tasks-on-your-menu-bar/id6470928617) [V](https://apps.apple.com/app/id6740460630)
- Ценовой коридор маленьких приложений для меню-бара: $3–7 разово. TodoBarPro стоит $6.99. [V](https://apps.apple.com/app/todobarpro/id6761502992)
- Глубина вложенности у лидеров: у Todoist до 3 уровней подпроектов [V](https://todoist.com/help/articles/115001862065); у TickTick папки в один уровень, folder > list [V](https://blog.ticktick.com/2015/04/11/ticktick-gets-a-brand-new-feature-list-folder/); у Things жёсткая схема Area > Project > Heading без подпроектов [V](https://sspai.com/post/39653); у OmniFocus папки без ограничения глубины [V](https://support.omnigroup.com/documentation/omnifocus/mac/4.3/en/the-outline).
- История: Logbook в Things хранит выполненное «indefinitely» [V](https://culturedcode.com/things/support/articles/4001304/); бесплатный Todoist показывает 7 дней истории, полная история только в Pro [V](https://todoist.com/help/articles/205847912); One Thing хранит последние 1000 записей с экспортом [V](https://sindresorhus.com/one-thing). Журнала удалённых задач нет ни у кого из найденных. [U]

### Дизайн
- HIG: для элемента меню-бара предпочтительно меню, а не поповер, если функция не слишком сложна. Дерево задач слишком сложно для меню, поэтому панель или поповер оправданы. [V](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar)
- HIG: система может скрыть элемент меню-бара, поэтому нужен второй способ входа, например глобальный хоткей. [V](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar)
- HIG для поповеров: работа сохраняется при автоматическом закрытии и отбрасывается только по явному Cancel. Вложенные поповеры запрещены. [V](https://developer.apple.com/design/human-interface-guidelines/popovers)
- Клавиши Finder в режиме списка: → и ← раскрывают и сворачивают; ⌥-клик или ⌥→ раскрывает всё поддерево; ⌘⌫ удаляет; Return переименовывает. [V](https://support.apple.com/en-us/102650) (Return из [K])
- OmniFocus: ⌘] и ⌘[ сдвигают вправо и влево по уровню, Space отмечает выполненным, ⌘9 и ⌘0 раскрывают и сворачивают. [V](https://support.omnigroup.com/documentation/omnifocus/universal/4.8.11/en/commands/)
- Things: Quick Entry по ⌃Space с переназначаемым хоткеем; Logbook сгруппирован по дате, перенос в него сразу, раз в день или вручную. [V](https://culturedcode.com/things/support/articles/2785159/) (группировка из [K])

### Платформа
- У MenuBarExtra нет программного открытия и закрытия и нет доступа к NSStatusItem и окну, так было и на Xcode 26. Есть обходной путь через MenuBarExtraAccess. [V](https://github.com/orchetect/MenuBarExtraAccess)
- Приложение-агент (LSUIElement) плохо выходит на передний план, и SettingsLink не выводит окно настроек вперёд. [V](https://developer.apple.com/forums/thread/836619) [V](https://www.hackingwithswift.com/forums/macos/how-to-open-settings-from-menu-bar-app-and-show-app-icon-in-dock/26267/26584)
- NSStatusItem + NSPopover (`.transient`) или NSPanel (`.nonactivatingPanel`) дают полный контроль над открытием, фокусом и закрытием по клику снаружи. [K]
- Пакет KeyboardShortcuts (Carbon hot keys) совместим с песочницей и Mac App Store и не требует разрешений. [V](https://github.com/sindresorhus/KeyboardShortcuts) С macOS 15 хоткеи только с ⌥ и/или ⇧ не регистрируются (ошибка -9868). [V](https://developer.apple.com/forums/thread/763878)
- В SwiftUI у OutlineGroup и `List(children:)` нет нативного переноса в другого родителя, а `.itemProvider` в OutlineGroup на macOS не работает. Надёжный путь: NSOutlineView через NSViewRepresentable. [V](https://developer.apple.com/forums/thread/835538) [V](https://developer.apple.com/forums/thread/694677)
- EventKit не даёт API ни для подзадач, ни для групп списков. Значит, Reminders не может хранить дерево проектов. [V](https://developer.apple.com/forums/thread/820848) [V](https://developer.apple.com/forums/thread/683611)
- SwiftData + CloudKit: нельзя `.unique`, все связи опциональны, нет `.deny`, а схему в продакшене можно только дополнять. [V](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices) Связи to-many не упорядочены, нужен явный `sortIndex`. [K] Предикаты по опциональным to-many связям у некоторых падают с CloudKit. [V](https://developer.apple.com/forums/thread/788624)
- На Tahoe пользователь может выключить элемент в System Settings > Menu Bar. Элементы, не поместившиеся справа от чёлки, скрываются без уведомления приложению. [V](https://developer.apple.com/forums/thread/794920) [V слабо](https://bjango.com/help/istatmenus7/hiddenitems/)
- Запуск при входе: `SMAppService.mainApp.register()`, возможен статус `.requiresApproval`. [K]

## Likes and dislikes
| App | People like | People dislike | Sources |
| --- | --- | --- | --- |
| Todoist | Глобальный Quick Add (⌥Space); ввод естественным языком; подпроекты и секции; кроссплатформенность и API | Не ощущается как Mac-приложение (⌘N не создаёт задачу, слабая клавиатура); бесплатная история только 7 дней; вложенность до 3 уровней, на бесплатном плане 5 проектов; Quick Add иногда не открывается или открывается не на том рабочем столе | [1](https://www.todoist.com/help/todoist/troubleshooting/troubleshoot-quick-add-issues-with-the-todoist-desktop-apps-KRZBCdvWO) [2](https://hulry.com/things-3-vs-todoist/) [3](https://talk.macpowerusers.com/t/comparing-things-3-and-todoist/32285) [4](https://todoist.com/help/articles/205847912) |
| TickTick | Панель в меню-баре по ⌘⇧O, полноценное приложение почти не нужно; дешевле Todoist; встроенный календарь; многоуровневые подзадачи | Перегружен функциями; папки только в один уровень; пробелы в клавиатуре (Delete не удаляет несколько выделенных); выполненное копится [U] | [1](https://ticktick.com/mac) [2](https://www.capterra.com/p/170641/TickTick/reviews/) [3](https://tidbits.com/2025/08/14/ticktick-provides-a-focused-daily-task-list-and-more/) [4](https://alternativeto.net/software/ticktick/reviews/) |
| Things 3 | Quick Entry, без него скучают после ухода; лучшая клавиатура; нативность и полировка [K]; Logbook | Нет подпроектов; нет совместной работы и Windows; регрессии Quick Entry; в меню-баре нет списка задач [K]; отдельная покупка на каждую платформу [K] | [1](https://talk.macpowerusers.com/t/apple-reminders-macos-quick-entry/36929) [2](https://sspai.com/post/39653) [3](https://culturedcode.com/things/releasenotes/) |
| OmniFocus 4 | Неограниченная вложенность папок и групп; Review; Perspectives и представление Completed; новые Quick Entry и Quick Open в 4.4 | Крутая кривая обучения; сырой релиз 4.0; «janky» дизайн, перенесённый с iOS; дорого ($74.99+); выполненное по умолчанию скрыто | [1](https://support.omnigroup.com/documentation/omnifocus/mac/4.3/en/the-outline) [2](https://mjtsai.com/blog/2024/02/12/omnifocus-4) [3](https://discourse.omnigroup.com/t/just-so-sad-about-how-janky-omnifocus-4-is/70915) [4](https://www.omnigroup.com/omnifocus/buy/) |
| Reminders MenuBar | Удобный UI поверх Apple Reminders с синхронизацией; задачи видны прямо в выпадающем окне; бесплатно и с открытым кодом; ввод естественным языком и хоткей | Падает при удалении задачи (#141); вложенные группы и подзадачи ограничены API Apple (#36); хоткей не задаётся (#215); поповер закрывается во время набора (#302); не работает запуск при входе (#321) | [1](https://github.com/DamascenoRafael/reminders-menubar) [2](https://github.com/DamascenoRafael/reminders-menubar/issues/36) [3](https://512pixels.net/?p=30452) [4](https://osxdaily.com/2024/10/04/get-reminders-in-your-mac-menu-bar-with-reminders-menubar/) |
| One Thing | Простота, одна задача всегда на виду; Shortcuts и CLI; Markdown-ссылки; история 1000 записей с экспортом | Только одна задача; длинный текст исчезает из меню-бара; нет синхронизации и iOS | [1](https://apps.apple.com/us/app/one-thing/id1604176982?see-all=reviews) [2](https://sindresorhus.com/one-thing) |
| ToDoBar | Предельно простой | Нет хоткея для открытия; иконка пропадает после отметки задачи; drag-to-reorder не работает; у каждой задачи обязательный дедлайн; выполненное копилось до версии 2.0 | [1](https://apps.apple.com/us/app/todobar-tasks-on-your-menu-bar/id6470928617?see-all=reviews) |
| TaskTab | Быстрый, без лишнего; можно сразу печатать в поповер; добавление, выполнение и удаление в один клик; счётчик на иконке | Нет сортировки (выполненное вниз, по алфавиту, по дате); нет группировки; нет синхронизации; иконка занимает много места | [1](https://apps.apple.com/app/id1395414535?see-all=reviews) |
| TodoBarPro | Отзывов слишком мало, чтобы показать рейтинг | Отзывов слишком мало | [1](https://apps.apple.com/app/todobarpro/id6761502992) |
| Check Check Check | Отзывов нет; продаёт себя как «no projects» | Отзывов нет | [1](https://apps.apple.com/app/id6740460630) |

Сводка по каналам: Reddit был заблокирован для инструментов, вместо него использованы Hacker News (Algolia), App Store, GitHub issues и форумы. Пожелания с HN: хоткей и управление стрелками и пробелом, синхронизация между Mac и с телефоном, локальные данные, продажа не только через Mac App Store. [V](https://hn.algolia.com/api/v1/search?tags=comment,story_23015872)

**Patterns**
- Обязательно (повторяется у разных приложений как достоинство): мгновенный ввод по глобальному хоткею (Todoist, Things, TickTick, Reminders MenuBar), простота и «без лишнего» (ToDoBar, TaskTab, One Thing), полная клавиатура (Things), видимая история (Things Logbook, One Thing).
- Наш шанс сделать лучше (повторяется как недостаток):
  1. Нет вложенности или она ограничена: Things, TickTick, все маленькие приложения, Reminders MenuBar (#36). Todoist ограничен 3 уровнями.
  2. Ненадёжный элемент меню-бара и поповер: пропадает иконка (ToDoBar, One Thing), поповер закрывается во время набора (#302), не работает запуск при входе (#321).
  3. Нет хоткея (ToDoBar, Reminders MenuBar #215).
  4. Неработающий drag-to-reorder (ToDoBar, Reminders MenuBar #200 — самая залайканная issue).
  5. История урезана (Todoist Free) или выполненное копится (TickTick, ToDoBar). Журнала удалений нет ни у кого.
  6. Сложность и перегруз: OmniFocus, TickTick.

## Feature matrix
| Feature | Things 3 | Todoist | TickTick | OmniFocus | Reminders MenuBar | ToDoBar | Version one? |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Живёт только в меню-баре, без Dock | — | — | частично (панель + приложение) | — | да | да | **Да** |
| Глобальный хоткей открыть панель / быстро добавить | Quick Entry | Quick Add | ⌘⇧O | Quick Entry | да (с багами) | нет | **Да** |
| Добавить задачу (Return) | да | да | да | да | да | да | **Да** |
| Удалить задачу (⌘⌫) с отменой ⌘Z | да | да | частично | да | падает | да | **Да** |
| Редактирование inline (Return / двойной клик) | да | да | да | да | частично | да | **Да** |
| Заметка к задаче | да | да | да | да | да | нет | Позже |
| Отметить выполненной (Space / клик) | да | да | да | да | да | да | **Да** |
| Дерево проектов неограниченной глубины | нет (фикс. 3 уровня) | 3 уровня | 1 уровень | да | нет | нет | **Да** |
| Раскрыть/свернуть ←/→, ⌥ для всего поддерева | — | частично | — | ⌘9/⌘0 | — | — | **Да** |
| Drag-and-drop: перенос в проект и порядок | да | да | да | да | нет (#200) | сломано | **Да** |
| ⌘] / ⌘[ сдвиг по уровню | — | ⌃] / ⌃[ | — | да | — | — | **Да** |
| Переименование и удаление проекта (каскад в историю) | да | да | да | да | — | — | **Да** |
| История выполненных, по датам | Logbook | Pro (7 дн. в Free) | да | Completed | нет | авто-скрытие | **Да** |
| История удалённых с восстановлением | нет | ? [U] | ? | нет | нет | нет | **Да** |
| Поиск по задачам и истории | да | да | да | да | да | нет | **Да** (простой фильтр) |
| Счётчик задач на иконке | бейдж | — | — | бейдж | да | — | Позже (настройка) |
| Запуск при входе | — | да | да | — | да (с багами) | ? | **Да** |
| Ввод естественным языком (даты, #проект) | частично | да | да | частично | да | нет | Позже |
| Дедлайны и напоминания | да | да | да | да | да | обязательны | Позже |
| Синхронизация iCloud / iPhone | да | да | да | да | через Reminders | нет | Позже (схема готова к CloudKit) |
| Экспорт (JSON/CSV) | — | да | да | да | — | CSV | Позже |
| Теги, приоритеты, повторы | да | да | да | да | частично | нет | Нет |
| Совместная работа | нет | да | да | нет | через iCloud | нет | Нет |

## Decisions
1. **Ниша v1: только меню-бар + дерево проектов неограниченной глубины + журнал выполненных и удалённых.** Найденные приложения не делают всё это вместе, а отсутствие вложенности — повторяющаяся жалоба. [V](https://github.com/DamascenoRafael/reminders-menubar/issues/36) [V](https://apps.apple.com/us/app/todobar-tasks-on-your-menu-bar/id6470928617) Planned test: на прототипе проверить, читается ли дерево глубиной 4+ в панели шириной ~360 pt.
2. **NSStatusItem + NSPanel или NSPopover, а не MenuBarExtra**, потому что хоткею нужно программное открытие, надёжный фокус в поле ввода и закрытие по клику снаружи. У MenuBarExtra этого нет. [V](https://github.com/orchetect/MenuBarExtraAccess) Planned test: self-test, где хоткей открывает панель, поле ввода сразу в фокусе и печать работает без клика (проверить и над полноэкранным приложением).
3. **Простота по умолчанию, хотя дерево есть:** открыт один уровень, плюс раздел «Входящие» для задач без проекта. Простоту хвалят чаще всего (ToDoBar, TaskTab, One Thing), а перегруз ругают (OmniFocus, TickTick). [V](https://apps.apple.com/app/id1395414535?see-all=reviews) [V](https://talk.tidbits.com/t/omnifocus-4-05/27019)
4. **Глобальный хоткей через KeyboardShortcuts, переназначаемый в настройках.** По умолчанию ⌃⌥Space или похожая комбинация, обязательно с ⌘ или ⌃. Отсутствие хоткея — повторяющаяся жалоба, разрешения не нужны, а хоткеи только с ⌥/⇧ на macOS 15+ не работают. [V](https://github.com/sindresorhus/KeyboardShortcuts) [V](https://developer.apple.com/forums/thread/763878)
5. **Клавиатура как в Finder и OmniFocus:** ↑↓ для навигации, ←→ для раскрытия и сворачивания, ⌥ для поддерева, Return для добавления и переименования, Space для выполнения, ⌘⌫ для удаления, ⌘] и ⌘[ для сдвига по уровню, ⌘↑ и ⌘↓ для порядка, ⌘Z для отмены, Esc для закрытия. [V](https://support.apple.com/en-us/102650) [V](https://support.omnigroup.com/documentation/omnifocus/universal/4.8.11/en/commands/)
6. **Дерево на NSOutlineView через NSViewRepresentable**, а не на OutlineGroup, потому что в SwiftUI нет переноса в другого родителя через drag. Бросок на строку переносит внутрь, бросок между строками меняет порядок. [V](https://developer.apple.com/forums/thread/835538) Planned test: прототип drag-and-drop внутри NSPanel, проверить, что панель не закрывается во время перетаскивания.
7. **Удаление без диалогов подтверждения: мягкое удаление (`deletedAt`) + ⌘Z + восстановление из истории.** Отмена после действия — повторяющийся запрос (Reminders MenuBar #184), а HIG требует не терять работу. [V](https://github.com/DamascenoRafael/reminders-menubar/issues?q=is%3Aissue+is%3Aopen+sort%3Acomments-desc) [V](https://developer.apple.com/design/human-interface-guidelines/popovers) Удалённый проект уводит в историю всё поддерево.
8. **История — один экран с фильтрами «Выполненные» / «Удалённые», сгруппированный по дате, с поиском и кнопкой «Восстановить».** Бесплатно и без ограничения срока, потому что Logbook в Things любят, а 7-дневный лимит Todoist ругают. [V](https://culturedcode.com/things/support/articles/4001304/) [V](https://todoist.com/help/articles/205847912) Выполненное уходит из списка с задержкой в пару секунд, чтобы можно было передумать. [K]
9. **Хранение: свой SwiftData, а не EventKit.** В EventKit нет подзадач и групп списков, так что дерево там не построить. [V](https://developer.apple.com/forums/thread/820848) Схема с первого дня готова к CloudKit: связи опциональны, у полей есть значения по умолчанию, нет `.unique`, есть `sortIndex`, `createdAt`, `completedAt`, `deletedAt`. [V](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices) Planned test: юнит-тест каскадного мягкого удаления и восстановления поддерева, плюс тест порядка после перезапуска.
10. **Синхронизация с iCloud и iPhone не входит в v1** (accepted gap). Её просят (TaskTab, HN), но для неё нужен платный аккаунт разработчика и замороженная схема. [V](https://apps.apple.com/app/id1395414535?see-all=reviews) [V](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices) В v1 данные только локальные, и это пункт для страницы приложения. [V](https://hn.algolia.com/api/v1/search?tags=comment,story_22534524)
11. **Надёжность иконки и панели — отдельный критерий приёмки.** Иконка фиксированной ширины (template SF Symbol), панель не закрывается во время ввода и drag, запуск при входе через SMAppService с обработкой `.requiresApproval`. Всё это главные баги категории. [V](https://apps.apple.com/us/app/todobar-tasks-on-your-menu-bar/id6470928617?see-all=reviews) [V](https://github.com/DamascenoRafael/reminders-menubar/issues?q=is%3Aissue+is%3Aopen+sort%3Acomments-desc) Planned test: self-test после sleep/wake и смены дисплея, что status item на месте; проверка `.requiresApproval`.
12. **Настройки открываются из панели**, с явной активацией приложения, иначе окно уходит за другие приложения. [V](https://developer.apple.com/forums/thread/836619) Planned test: открыть Settings из панели над другим активным приложением и проверить, что окно впереди.
13. **Accepted gaps, отложены после v1:** ввод естественным языком (любят в Todoist), дедлайны и напоминания, заметки, теги, CLI и Shortcuts (любят в One Thing), экспорт, счётчик на иконке, встроенный календарь (любят в TickTick), Review (OmniFocus), Autofill (Things), совместная работа и кроссплатформенность (Todoist).

## Open questions
- [U] Читается ли дерево глубиной 4+ в панели ~360 pt? Нужны ли хлебные крошки или «фокус на проекте» (drill-in, как в Finder)? Проверка: прототип с тестовыми данными, snapshot.
- [U] Получает ли поле ввода фокус сразу после хоткея, когда активно другое приложение, в том числе полноэкранное? Проверка: self-test step.
- [U] Работает ли drag-and-drop NSOutlineView внутри `.transient` поповера, или нужен NSPanel? Проверка: probe-прототип.
- [U] Не скрывается ли status item после sleep/wake, при смене дисплея и рядом с чёлкой? Можно ли это обнаружить? Проверка: ручной тест плюс проверка `statusItem.button?.window?.occlusionState`.
- [U] Нужна ли пользователям история правок задачи, а не только выполнения и удаления? Проверка: спросить пользователя; в v1 хранить только события complete/delete/restore.
- [U] Позволяет ли Todoist восстанавливать удалённые задачи? Это влияет только на позиционирование. Проверка: справка Todoist.
- [U] Сколько ждать, прежде чем выполненная задача уйдёт в историю (мгновенно, 2 секунды или по настройке)? Проверка: попробовать в прототипе.
