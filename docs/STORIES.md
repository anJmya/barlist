# Barlist stories

Источник: [BRIEF.md](BRIEF.md), [research/menubar-todo.md](research/menubar-todo.md). Приложения-образца нет. Колонка `Screens:` называет страницы snapshot-режима:
`panel-tasks`, `panel-tasks-empty`, `panel-tasks-deep` (дерево 5 уровней), `panel-tasks-search` (поиск в задачах), `panel-edit`, `panel-edit-project` (новый подпроект с полем названия), `panel-tasks-long` (длинная задача в 2 строки и выделенная целиком), `panel-edit-long` (переименование длинной задачи), `panel-footer-menu` (меню «…» открыто), `panel-shortcuts` (список сочетаний клавиш), `panel-icon-hidden` (панель открыта хоткеем, пока macOS прячет иконку), `panel-history`, `panel-history-search`, `panel-history-clear` (диалог «Очистить Историю?»), `panel-menu` (контекстное меню проекта), `panel-menu-task` (контекстное меню задачи), `settings`, `settings-done-never`, `panel-tasks-done`.

Метки проверки: `[snap]` снимок, `[unit]` юнит-тест, `[self]` self-test, `[manual]` человек должен попробовать сам.

## M1 Core loop
Итог: иконка в меню-баре открывает панель, в ней можно добавить, выполнить, переименовать и удалить задачу во «Входящих». Данные переживают перезапуск.

### S-001 Открыть панель кликом по иконке в меню-баре
As the user, I click the Barlist icon in the menu bar and a panel with my tasks opens under it; clicking elsewhere closes it.
Screens: panel-tasks
Acceptance:
- [x] [self] Приложение запускается без иконки в Dock и без главного окна (LSUIElement).
- [x] [snap] Иконка — свой template-глиф фиксированной ширины (рисунок иконки приложения: полоска меню-бара и панель с галочкой), в светлой и тёмной теме. (status-item-light/-dark: шаблон на подложке меню-бара; status-item-menubar: настоящий меню-бар в текущей теме)
- [x] [self] Клик по иконке открывает панель шириной 360 pt под ней, повторный клик закрывает. (клик через performClick кнопки)
- [ ] [manual] Клик в другое приложение закрывает панель, Esc тоже закрывает. (unverified by hand; self-test covers Esc and loss of key status)
- [ ] [self] Иконка на месте после sleep/wake и смены основного дисплея. (unverified: self-test only posts the wake and screen-change notifications)
- [x] [self] Панель всегда целиком на экране: если рамка иконки за краем экрана, панель прижимается к нему. (bug fix with S-030)
UX:
- Flow: клик по иконке в меню-баре -> панель под иконкой, фокус в поле «Новая задача» -> Esc, клик снаружи или повторный клик закрывают; ничего не теряется
- Surface: панель NSPanel из меню-бара (инструмент, к которому возвращаются и смотрят на результат); меню из иконки не подходит, потому что дерево слишком сложно для меню (HIG)
- States: первый запуск открывает «Входящие» с пустым состоянием из S-003; если данные не загрузились, внутри панели показан текст «Не удалось загрузить задачи. Перезапустите Barlist.» и кнопка «Завершить Barlist»
- Words: подсказка иконки «Открыть Barlist (⌃⌥Пробел)»
- Access: VoiceOver называет иконку «Barlist»; Esc закрывает; при Reduce Motion панель появляется без анимации сдвига
Status: in progress (manual and sleep/wake lines unverified; the tooltip names the shortcut since S-030; the load-error state is built but not exercised by a test; since the S-030 hidden-icon fix the panel is clamped to the screen)

### S-002 Хранить задачи локально между запусками
As the user, I quit and relaunch Barlist and all my tasks are still there in the same order.
Depends: S-001
Acceptance:
- [x] [unit] Модели Project, TaskItem, TaskEvent в SwiftData: связи опциональны, у полей есть значения по умолчанию, нет `.unique`.
- [x] [unit] Порядок задаётся `sortIndex` и сохраняется после перезапуска контейнера.
- [x] [self] Snapshot-режим заполняет хранилище seed-данными (только title, project, порядок, completedAt, deletedAt).
Status: done

### S-003 Добавить задачу из поля ввода
As the user, I type a title in the field at the top of the panel and press Return; the task appears at the top of the current list.
Screens: panel-tasks, panel-tasks-empty
Depends: S-002
Acceptance:
- [x] [self] При открытии панели фокус сразу в поле ввода, печатать можно без клика. (настоящие нажатия клавиш через NSApp.sendEvent)
- [x] [self] Return добавляет задачу и очищает поле, фокус остаётся в нём для следующей.
- [x] [unit] Пустая строка или одни пробелы задачу не создают.
- [x] [unit] Создание пишет TaskEvent `created`.
- [x] [snap] Пустой список показывает пустое состояние с подсказкой, как добавить первую задачу. (panel-tasks-empty)
UX:
- Flow: открыть панель (клик или хоткей) -> поле «Новая задача» уже в фокусе -> ввести текст -> Return добавляет задачу сверху, поле очищено, фокус остаётся -> Esc очищает поле, второй Esc закрывает панель; ⌘Z отменяет добавление
- Surface: поле в строке над списком (inline, добавляет одну строку в список на экране)
- States: пусто: значок галочки, «Задач нет» и «Напишите задачу в поле выше и нажмите Return»; пустой ввод: Return ничего не делает и не показывает ошибку; длинное название обрезается в строке, полный текст в подсказке
- Words: плейсхолдер «Новая задача»; пункт меню «Отменить добавление задачи»
- Access: VoiceOver «Новая задача, текстовое поле»; после добавления объявляется «Задача добавлена»
Status: done (self-test also covers Esc clearing the field and the second Esc closing the panel; unverified by hand: the VoiceOver announcement and the tooltip on a long title)

### S-004 Отметить задачу выполненной
As the user, I click the circle next to a task (or press Space on a selected task) and it is marked done.
Screens: panel-tasks
Depends: S-003
Acceptance:
- [x] [snap] Кружок заполняется акцентным цветом, название зачёркнуто. (panel-tasks, вторая строка)
- [x] [self] Через 2 секунды строка уходит из списка, повторный клик за это время снимает отметку. (Space и действие кружка; клик мышью по кружку не проверен)
- [x] [unit] Ставится `completedAt` и пишется TaskEvent `completed`; снятие пишет `uncompleted`.
UX:
- Flow: клик по кружку или Space на выделенной задаче -> кружок заполнен, название зачёркнуто -> через 2 с строка уходит -> до этого повторный клик или Space возвращает в работу; после ухода ⌘Z
- Surface: inline, кружок в строке (одно значение на экране)
- States: выполнена: заполненный кружок с галочкой и зачёркнутое название (не только цвет); последняя задача ушла: пустое состояние из S-003
- Words: подсказка кружка «Выполнить задачу (Пробел)»; пункт меню «Отменить выполнение»
- Access: кружок — кнопка с меткой «Выполнить» и значением «выполнена»/«не выполнена»; при Reduce Motion строка исчезает через затухание
Status: done (unverified by hand: a real mouse click on the circle, VoiceOver, Reduce Motion)

### S-005 Переименовать задачу на месте
As the user, I select a task and press Return (or double-click it) to edit its title inline; Return saves, Esc cancels.
Screens: panel-edit
Depends: S-003
Acceptance:
- [x] [snap] Строка превращается в поле с выделенным текстом. (panel-edit)
- [x] [self] Return сохраняет, Esc возвращает старое название.
- [x] [self] Если панель закрылась во время правки, изменение сохраняется (правило HIG).
- [x] [unit] Сохранение нового названия пишет TaskEvent `renamed`; пустое название не сохраняется.
UX:
- Flow: выделить задачу -> Return или двойной клик -> поле с выделенным названием -> Return сохраняет, Esc возвращает старое, клик снаружи или закрытие панели сохраняют -> ⌘Z отменяет переименование
- Surface: inline, поле прямо в строке, как в Finder (одно значение на экране)
- States: пустое название при Return: поле остаётся открытым, под строкой «Введите название задачи»; длинное название в поле прокручивается
- Words: пункт меню «Отменить переименование»
- Access: VoiceOver «Название задачи, текстовое поле»; Return и Esc работают как в Finder
Status: done (self-test also covers Return on an empty title; unverified by hand: double-click to rename, click outside the field)

### S-006 Удалить задачу без подтверждения
As the user, I select a task and press Command-Delete; it disappears and I can bring it back with Command-Z.
Screens: panel-tasks
Depends: S-003
Acceptance:
- [x] [unit] Удаление мягкое: ставится `deletedAt`, пишется TaskEvent `deleted`, запись остаётся в базе.
- [x] [self] ⌘Z сразу после удаления возвращает задачу на прежнее место.
- [x] [self] Нет диалога подтверждения.
UX:
- Flow: выделить задачу -> ⌘⌫ -> строка исчезает, выделение на соседней задаче -> ⌘Z возвращает; позже: «Восстановить» в Истории
- Surface: inline, строка уходит из списка (диалог не нужен, удаление обратимо)
- States: удалена последняя задача: пустое состояние из S-003
- Words: «Удалить» (⌘⌫); пункт меню «Отменить удаление»
- Access: VoiceOver объявляет «Задача удалена»; выделение не пропадает, следующий ⌘⌫ работает сразу
Status: done (self-test checks the selection moves to the neighbor; unverified by hand: VoiceOver)

### S-007 Отменить и повторить последнее действие
As the user, I press Command-Z / Shift-Command-Z in the panel to undo or redo add, complete, rename, delete and move.
Depends: S-004, S-005, S-006
Acceptance:
- [x] [self] Каждое из пяти действий отменяется ⌘Z и повторяется ⇧⌘Z. (also project rename, project delete, ⌘↑/⌘↓ and ⌘]/⌘[)
- [x] [self] Стек отмены не теряется при закрытии и открытии панели в течение сессии.
UX:
- Flow: ⌘Z или «Отменить …» в меню «…» -> последнее действие отменено, затронутая строка выделена и видна -> ⇧⌘Z повторяет
- Surface: без своего интерфейса; системный UndoManager, пункты «Отменить» и «Повторить» в меню «…»
- States: нечего отменять: пункт недоступен (серый) и называется просто «Отменить»
- Words: «Отменить добавление задачи», «Отменить выполнение», «Отменить переименование», «Отменить удаление», «Отменить перемещение», то же с «Повторить …»
- Access: VoiceOver объявляет отменённое действие («Удаление отменено»)
Status: done (names: «Отменить перемещение», «Отменить удаление проекта», «Отменить переименование» for tasks and projects. Undo removes the History event the action wrote, so History shows only what really happened. Unverified by hand: VoiceOver)

### S-008 Выйти из приложения из панели
As the user, I open the "…" menu in the panel footer and choose Quit Barlist (or press Command-Q while the panel is open).
Screens: panel-tasks, panel-footer-menu
Depends: S-001
Acceptance:
- [x] [snap] В нижней строке панели есть кнопка-меню с пунктами «Отменить», «Повторить», «Настройки…» и «Завершить Barlist». (panel-footer-menu; self-test reads the same NSMenu)
- [x] [self] ⌘Q при открытой панели завершает приложение. (the self-test ends by quitting with ⌘Q)
UX:
- Flow: клик по «…» внизу панели -> меню -> «Завершить Barlist» или ⌘Q -> приложение закрывается, иконка исчезает; Esc закрывает меню
- Surface: меню из кнопки (несколько действий у одного элемента)
- States: в меню показаны сочетания клавиш; «Настройки…» до S-040 скрыт
- Words: подсказка кнопки «Ещё действия»; «Настройки…» (⌘,), «Завершить Barlist» (⌘Q)
- Access: VoiceOver «Ещё действия, меню»; кнопка доступна по Tab
Status: done («Настройки…» is shown now, as the orchestrator asked, and opens the existing Settings window; unverified by hand: a real click on «…», Esc closing the menu, Tab to the button, VoiceOver)

## M2 Project tree
Итог: задачи разложены по дереву проектов любой глубины, оно раскрывается как в Finder.

### S-010 Показать дерево проектов с задачами
As the user, I see «Входящие» first, then my projects as folders with disclosure triangles, with tasks inside them.
Screens: panel-tasks, panel-tasks-deep
Depends: S-002
Acceptance:
- [x] [self] Дерево построено на NSOutlineView через NSViewRepresentable.
- [x] [snap] У проекта иконка папки, треугольник и счётчик открытых задач справа. (panel-tasks; счётчик считает открытые задачи всего поддерева, ноль не показывается)
- [x] [snap] Дерево глубиной 5 уровней читается в 360 pt: отступ 16 pt на уровень, длинные названия обрезаются многоточием посередине. (panel-tasks-deep)
- [x] [unit] Выполненные и удалённые задачи в дереве не показываются.
Status: done (a cut title shows the whole title in a tooltip, only when cut; the panel allows tooltips although Barlist is never the active app. «Входящие» is a row with its own triangle; inside a project subprojects come first, then tasks. All M1 checks pass on the tree. Unverified by hand: real mouse clicks on rows and the circle inside outline cells, double-click to rename, VoiceOver reading the tree)

### S-011 Создать проект
As the user, I press Shift-Command-N (or "New Project" in the footer menu) and a new project appears with its name ready to type.
Screens: panel-edit
Depends: S-010
Acceptance:
- [x] [self] Если выбран проект, новый создаётся внутри него, иначе на верхнем уровне.
- [x] [self] Название сразу в режиме редактирования; Return сохраняет, Esc при пустом имени отменяет создание. (panel-edit-project; Return на пустом имени оставляет поле и пишет «Введите название проекта»)
Status: done (Esc cancels the new project even after typing, since there is no old name to go back to; closing the panel or clicking away saves a typed name and drops an empty one. ⌘Z undoes it: «Отменить добавление проекта». Unverified by hand: a real ⇧⌘N from the keyboard)

### S-012 Создать подпроект внутри проекта
As the user, I right-click a project and choose "New Subproject" to add a folder inside it.
Screens: panel-menu
Depends: S-011
Acceptance:
- [x] [unit] У подпроекта `parent` указывает на родителя; глубина не ограничена (тест на 10 уровней).
- [x] [self] Родитель раскрывается, новый подпроект в режиме редактирования названия. (panel-menu; self-test builds 5 levels through the row menu)
Status: done (right-click selects the row first, so the item shows ⇧⌘N truthfully; other rows offer «Новый проект». Unverified by hand: a real right-click, the self-test calls the outline's menu for the row)

### S-013 Добавить задачу в выбранный проект
As the user, I select a project (or a task in it) and type in the top field; the task is added to that project.
Screens: panel-tasks
Depends: S-003, S-010
Acceptance:
- [x] [snap] Подсказка в поле ввода называет проект, куда попадёт задача («Добавить в Работа › Сайт»). (panel-tasks; panel-tasks-deep shows a long path cut in the middle)
- [x] [unit] Без выбора задача попадает во «Входящие» (`project == nil`).
Status: done (the self-test also adds into a selected project through Tab and the field. A click into the field keeps the selection as the target; opening the panel clears it, so a fresh open adds to «Входящие». Unverified by hand: a real click into the field)

### S-014 Раскрыть и свернуть проект
As the user, I click a triangle or press Right / Left to expand or collapse a project; Option expands or collapses the whole subtree.
Screens: panel-tasks-deep
Depends: S-010
Acceptance:
- [x] [self] → раскрывает, ← сворачивает; ← на задаче или свёрнутом проекте переходит к родителю.
- [x] [self] ⌥→ / ⌥← и ⌥-клик по треугольнику действуют на всё поддерево. (the ⌥-click is a mouse down and up with Option sent to the triangle button itself; a synthetic click through NSApp is dropped as a first click in a background app)
- [x] [unit] `isExpanded` сохраняется и восстанавливается после перезапуска.
Status: done («Входящие» remembers its triangle in UserDefaults. Since S-015 a double-click on a project renames it, as the orchestrator asked; on «Входящие» it still opens or closes. Unverified by hand: a real ⌥-click with the mouse)

### S-015 Переименовать проект
As the user, I select a project and press Return to rename it inline.
Screens: panel-edit
Depends: S-010
Acceptance:
- [x] [self] Работает как S-005: Return сохраняет, Esc отменяет, закрытие панели сохраняет.
- [x] [unit] Пустое название не сохраняется.
Status: done (also a double-click on the project and «Переименовать» in the row menu of tasks and projects, shown with Return; Return on an empty name keeps the field and says «Введите название проекта». No History event: History lines keep the old path as text. Unverified by hand: a real double-click with the mouse, the self-test sends a clickCount 2 mouse down to the outline)

### S-016 Удалить проект вместе с содержимым
As the user, I select a project and press Command-Delete; the project, its subprojects and tasks go to History and can be restored.
Depends: S-010, S-006
Acceptance:
- [x] [unit] `deletedAt` ставится на проект, все подпроекты и все открытые задачи поддерева; на каждую задачу пишется TaskEvent `deleted`.
- [x] [self] ⌘Z возвращает всё поддерево на прежнее место.
- [x] [self] Нет диалога подтверждения.
Status: done (one undo step, «Отменить удаление проекта»; «Удалить» (⌘⌫) is in the row menu. Done tasks inside keep their `completed` line and are not deleted again; a task deleted earlier stays deleted after ⌘Z. Unverified by hand: VoiceOver «Проект удалён»)

### S-017 Сдвинуть задачу или проект по уровню клавишами
As the user, I press Command-] to move the selected item into the item above it, and Command-[ to move it out to the parent's level.
Depends: S-010
Acceptance:
- [x] [unit] ⌘] на задаче под проектом переносит её в этот проект; на проекте делает его подпроектом проекта выше.
- [x] [unit] ⌘[ переносит элемент на уровень родителя сразу после родителя.
- [x] [unit] Проект нельзя перенести внутрь собственного потомка.
Status: done (rules: ⌘] puts the row at the bottom of the project above it and opens that project; for a task that is the last subproject of its list, since subprojects always come first. ⌘[ puts a project right after its old parent; a task, which cannot sit between projects, goes to the top of the grandparent's tasks, or of «Входящие» from a top-level project. Nothing happens in «Входящие» or on the first project. Keys work by position, so ⌘] and ⌘[ also work in the Russian layout. Also in the «…» menu: «Переместить в проект выше», «Вынести из проекта». Self-test covers it with keys and undo)

### S-018 Изменить порядок клавишами
As the user, I press Command-Up / Command-Down to move the selected task or project up or down among its siblings.
Depends: S-010
Acceptance:
- [x] [unit] `sortIndex` соседей меняется местами, порядок сохраняется после перезапуска.
- [x] [self] Выделение остаётся на перемещённом элементе.
Status: done (tasks move among tasks and projects among projects, so subprojects stay first; equal `sortIndex` values are numbered again so the move still happens. Also «Переместить вверх» and «Переместить вниз» in the «…» menu)

## M3 History
Итог: всё выполненное и удалённое видно на странице «История», и его можно вернуть.

### S-020 Открыть Историю
As the user, I click "History" in the panel's top switcher (or press Command-2) and see completed and deleted tasks grouped by day.
Screens: panel-history
Depends: S-004, S-006
Acceptance:
- [x] [snap] Переключатель «Задачи / История» сверху панели; ⌘1 и ⌘2 переключают. (panel-history, panel-tasks; self-test sends ⌘1 and ⌘2 by key position)
- [x] [snap] Группы «Сегодня», «Вчера», затем даты; в строке название, путь проекта серым и время. (panel-history)
- [x] [snap] Выполненное с заполненным кружком, удалённое со значком корзины. (panel-history)
- [x] [unit] Записи берутся из TaskEvent, новые сверху; хранятся бессрочно.
UX:
- Flow: клик по «История» в переключателе сверху или ⌘2 -> список по дням, ничего не выделено -> ↓ выделяет первую строку, ↑↓ ходят по строкам -> «Задачи» или ⌘1 возвращают дерево; панель всегда открывается на «Задачах» (быстрый ввод первым)
- Surface: страница той же панели, переключатель «Задачи / История» (segmented control) над содержимым (место, куда возвращаются: список)
- States: пусто: значок часов, «История пуста» и «Здесь появятся выполненные и удалённые задачи»; много: список прокручивается; длинное название и путь обрезаются посередине, полный текст в подсказке
- Words: «Задачи», «История»; заголовки «Сегодня», «Вчера», затем «24 ноября» (и год, если не текущий); путь «Работа › Сайт», для задач без проекта «Входящие»; время «14:05»
- Access: переключатель — системный segmented control, VoiceOver «Задачи / История»; строка читается «Выполнена: Оплатить интернет, Входящие, 14:05» (значок и слово, не только цвет); подсказки сегментов «Показать задачи (⌘1)», «Показать Историю (⌘2)»
Status: done (one line per task that is done or deleted now, from its latest `completed` or `deleted` event; a task put back in work or restored has no line, as in Logbook. The panel always opens on «Задачи». Unverified by hand: real clicks on the switcher and rows, VoiceOver reading a line)

### S-021 Отфильтровать Историю по типу
As the user, I pick "All", "Completed" or "Deleted" above the History list.
Screens: panel-history
Depends: S-020
Acceptance:
- [x] [unit] Фильтр «Удалённые» показывает только события `deleted` задач, которые сейчас удалены.
- [x] [self] Выбор фильтра запоминается до следующего открытия. (the self-test picks «Удалённые» through the control's action, closes and opens the panel)
UX:
- Flow: на странице «История» клик по «Все», «Выполненные» или «Удалённые» над списком -> список сразу сужается, выделение снимается -> фильтр остаётся тем же при следующем открытии Истории и после перезапуска
- Surface: inline, второй segmented control под переключателем страниц, маленький размер (одно значение на экране)
- States: «Выполненные» без строк: значок галочки, «Выполненных задач нет»; «Удалённые» без строк: значок корзины, «Удалённых задач нет»; «Все» без строк: «История пуста» из S-020
- Words: «Все», «Выполненные», «Удалённые»; подсказки «Показать всё», «Показать только выполненные», «Показать только удалённые»
- Access: системный segmented control, VoiceOver «Фильтр Истории»; выбор доступен по Tab
Status: done (also kept in UserDefaults for the next launch; test runs keep it in memory. Unverified by hand: a real click on a segment, Tab to the control, VoiceOver)

### S-022 Вернуть задачу из Истории
As the user, I click "Restore" on a History row (or press Command-R) and the task returns to its project as open.
Screens: panel-history
Depends: S-020
Acceptance:
- [x] [unit] Снимаются `completedAt` и `deletedAt`, пишется TaskEvent `restored`.
- [x] [unit] Если проект удалён, он восстанавливается вместе с цепочкой родителей; если удалён навсегда, задача уходит во «Входящие».
- [x] [self] Восстановленная задача видна в дереве на прежнем месте. (⌘R and the «…» menu item; the projects above it open)
UX:
- Flow: выделить строку в Истории -> ⌘R, кнопка «Восстановить» в строке под мышью, «Восстановить» в контекстном меню строки или в меню «…» -> строка уходит из Истории, выделение на соседней -> задача открыта в своём проекте, проекты над ней раскрыты -> ⌘Z возвращает её в Историю
- Surface: inline, кнопка в строке при наведении (одно действие над одной строкой); диалог не нужен, действие обратимо
- States: ничего не выделено: «Восстановить» в меню «…» недоступен; проект удалён: возвращается вместе с цепочкой родителей; проект стёрт навсегда: задача во «Входящих»
- Words: «Восстановить» (⌘R); подсказка кнопки «Вернуть задачу в её проект (⌘R)»; пункт меню «Отменить восстановление»
- Access: VoiceOver объявляет «Задача восстановлена»; у строки действие «Восстановить»; всё доступно с клавиатуры (↑↓ и ⌘R)
Status: done (one undo step, «Отменить восстановление»; only the projects above the task come back, their other deleted tasks stay in History. A task whose project was erased has no project left (S-024 moves it out first) and lands in «Входящие» at its old sortIndex. Unverified by hand: the «Восстановить» button that shows under the mouse, the row's context menu, VoiceOver «Задача восстановлена» and the row's VoiceOver action)

### S-023 Найти задачу в Истории
As the user, I type in the History search field and the list narrows to matching titles and project names.
Screens: panel-history-search
Depends: S-020
Acceptance:
- [x] [unit] Поиск без учёта регистра и диакритики, по названию задачи и пути проекта.
- [x] [snap] Пустой результат показывает «Ничего не найдено» с текстом запроса. (panel-history-search)
UX:
- Flow: ⌘2 или «История» -> фокус сразу в поле «Поиск в Истории» -> печатать: список сужается с каждой буквой, в пределах выбранного фильтра -> ↑↓ из поля выделяют строки, ⌘R восстанавливает -> Esc очищает поле, второй Esc закрывает панель; при следующем открытии поле пустое
- Surface: inline, системное поле поиска над фильтром (страница, на которой печатают, получает фокус)
- States: пустой результат: значок лупы, «Ничего не найдено» и «Нет задач по запросу «…»»; пустое поле: весь список
- Words: плейсхолдер «Поиск в Истории»; «Ничего не найдено»
- Access: VoiceOver «Поиск в Истории, поле поиска»; поиск не различает регистр и «ё/е», «é/e»
Status: done (every word of the query must match, in any order; the search works inside the chosen filter and starts empty on each open. Self-test types into the field and checks ↓, Esc and the second Esc. Unverified by hand: the field's clear button, VoiceOver)

### S-024 Очистить Историю навсегда
As the user, I choose "Clear History…" in the footer menu on the History page and confirm; deleted tasks are erased for good.
Screens: panel-history-clear
Depends: S-020
Acceptance:
- [x] [self] Диалог подтверждения называет число записей и говорит, что это нельзя отменить (это единственное необратимое действие). (panel-history-clear; the self-test opens the real sheet, ticks «И выполненные», cancels, then clears)
- [x] [unit] Удаляются записи с `deletedAt` и их события; выполненные остаются, если не выбран пункт «и выполненные».
UX:
- Flow: страница «История» -> меню «…» -> «Очистить Историю…» -> диалог на панели: «Очистить Историю?», сколько задач будет стёрто и «Это нельзя отменить.», флажок «И выполненные (N)» меняет число -> «Очистить» стирает, «Отменить» или Esc закрывают диалог без изменений -> список пустеет или остаются выполненные; ⌘Z после этого ничего не возвращает
- Surface: диалог подтверждения на панели (sheet) — единственное необратимое действие в приложении (строка «редкое действие, которое стирает данные навсегда»)
- States: нечего стирать: пункт меню недоступен; удалённых нет, но есть выполненные: «Очистить» недоступна, пока не отмечен флажок; выполненная задача в стёртом проекте остаётся и при восстановлении попадает во «Входящие»
- Words: пункт «Очистить Историю…»; заголовок «Очистить Историю?»; текст «3 задачи будут стёрты навсегда. Это нельзя отменить.» (1 задача будет стёрта, 5 задач будут стёрты); флажок «И выполненные (5)»; кнопки «Очистить» и «Отменить»; VoiceOver после очистки «История очищена»
- Access: Esc отменяет; у «Очистить» нет Return по умолчанию, чтобы необратимое действие не случилось от лишнего нажатия; кнопка «Очистить» помечена как разрушительная (красная)
Status: done (deleted projects are erased too; a done task left in one moves to «Входящие» first, so the cascade cannot take it. Clearing empties the undo stack, since no step in it could bring the erased tasks back. The panel stays open under the sheet: `BarlistPanel.resignKey` ignores the key change while a sheet is attached. «Очистить Историю…» had no shortcut at first; S-031 gave it ⇧⌘⌫, as Finder's «Очистить Корзину», since the dialog still asks and Return does not confirm. Unverified by hand: real clicks in the sheet, Esc on the sheet from the keyboard, VoiceOver «История очищена»)

## M4 Speed
Итог: всё делается с клавиатуры, а панель открывается хоткеем из любого приложения.

### S-030 Открыть панель глобальным хоткеем
As the user, I press Control-Option-Space in any app and the panel opens with the cursor in the add field.
Depends: S-003
Acceptance:
- [self] Хоткей зарегистрирован через KeyboardShortcuts, разрешения не запрашиваются.
- [self] Поле ввода в фокусе, даже если активно другое приложение, в том числе полноэкранное.
- [self] Повторное нажатие закрывает панель; фокус возвращается в прежнее приложение.
- [self] Если macOS прячет иконку (нет места справа от выреза или она выключена в Системных настройках > Строка меню), хоткей открывает панель под строкой меню у правого края экрана с указателем, целиком на экране, со строкой «Значок Barlist скрыт.» и кнопкой «Настройки строки меню…». (bug: панель открывалась под скрытой иконкой, за нижним краем экрана)
- [snap] Строка-подсказка в светлой и тёмной теме. (panel-icon-hidden)
- [manual] «Настройки строки меню…» открывает Системные настройки > Строка меню. (checked by hand on macOS 26 by opening the URL)
UX:
- Flow: в любом приложении ⌃⌥Space -> панель под иконкой в меню-баре, курсор в поле «Новая задача», прежнее приложение остаётся активным -> ввести название, Return -> ⌃⌥Space ещё раз, Esc или клик снаружи закрывают панель, клавиатура снова у прежнего приложения
- Surface: та же панель NSPanel, что открывается кликом по иконке (S-001); своего интерфейса у хоткея нет
- States: панель открыта: хоткей закрывает её; иконка скрыта macOS: панель у правого края под строкой меню, над подвалом строка «Значок Barlist скрыт.» с кнопкой «Настройки строки меню…» и ✕ «Скрыть подсказку» (до выхода из Barlist), пропадает, когда иконка снова видна; полноэкранное приложение: панель появляется поверх него; сочетание не задано (стёрто в Настройках): хоткея нет, подсказка иконки просто «Открыть Barlist»
- Words: подсказка иконки «Открыть Barlist (⌃⌥Пробел)», в скобках всегда текущее сочетание
- Access: разрешений не нужно (Carbon hot key через KeyboardShortcuts); VoiceOver после открытия читает «Новая задача, текстовое поле»
Screens: panel-icon-hidden
Status: done (hidden-icon fix: macOS 26 keeps a hidden status item's window, but moves it below the screen (y -38) or to y 0 with no height and drops `.visible` from its occlusion state, so the panel hung from it landed off screen; Barlist now checks the icon's frame is in the menu bar strip of a screen and its window is visible (or the menu bar itself is hidden), else opens at the fallback place; the self-test hides the real item with `isVisible = false`. Unverified by hand: the icon turned off in Системные настройки > Строка меню. Before: all S-030 self-test steps pass in the release build, with a real ⌃⌥Space posted as key events (they fall back to the shortcut's handler when macOS does not let Barlist post events); the full-screen line is checked through the panel's collection behavior. Unverified by hand: a press inside a full-screen app)

### S-031 Ходить по дереву стрелками
As the user, I press Down from the add field to move into the list and Up / Down to move between rows. (Typing a letter used to jump to a matching row; S-034 replaced that: typing now starts a new task.)
Depends: S-010
Acceptance:
- [x] [self] ↓ из поля ввода выделяет первую строку; ↑ на первой строке возвращает в поле.
- [x] [self] ~~Поиск по набору (type-select) работает в дереве.~~ Removed by S-034 (user decision 2026-11-26): letters in the tree go to «Новая задача»; to find a row, ⌘F (S-032).
- [ ] [manual] Все действия M1–M3 выполнимы без мыши. (unverified by hand; every action now has a key, the self-test presses the new ones)
UX:
- Flow: панель открыта, курсор в «Новая задача» -> ↓ выделяет первую строку («Входящие») -> ↑↓ ходят по строкам, ←→ закрывают и открывают проекты -> буквы на клавиатуре уходят в поле «Новая задача» (S-034; раньше здесь был поиск по первым буквам) -> ↑ на первой строке или Tab возвращают в поле; Esc закрывает панель
- Surface: без своего интерфейса; выделение в дереве (inline)
- States: ничего не начинается с набранного: выделение остаётся на месте, без звука и сообщений; Space всегда отмечает задачу и в поиск по набору не входит; набор не различает регистр и «ё/е»
- Words: новых слов нет. Чего не хватало без мыши: фильтр Истории теперь в меню «…» на странице «История» («Все» ⌥⌘1, «Выполненные» ⌥⌘2, «Удалённые» ⌥⌘3), «Очистить Историю…» получает ⇧⌘⌫, как «Очистить Корзину» в Finder (диалог всё равно спрашивает, и Return его не подтверждает)
- Access: VoiceOver читает строку, на которую перешло выделение (выделение NSOutlineView); в диалоге «Очистить Историю?» флажок и «Очистить» достижимы по Tab при включённом «Полном доступе с клавиатуры» (системная настройка), Esc отменяет
Status: done (type-select, first built here like Finder's, was removed by S-034: letters in the tree now start a new task. Space always completes. The gaps found without a mouse were the History filter, now ⌥⌘1 to ⌥⌘3 and ticked items in the History «…» menu, and «Очистить Историю…», now ⇧⌘⌫ as «Очистить Корзину» in Finder. Self-test presses ↓, ↑, Space, Tab, ⌥⌘2, ⌥⌘3 and ⇧⌘⌫. Unverified by hand: the full keyboard-only walk through M1 to M3, VoiceOver following the selection, Tab in the «Очистить Историю?» dialog with Full Keyboard Access)

### S-032 Отфильтровать задачи поиском
As the user, I press Command-F on the Tasks page and type; the tree shows only matching tasks with their parent projects expanded.
Screens: panel-tasks-search
Depends: S-010
Acceptance:
- [x] [unit] Совпадения по названию задачи и проекта; родительские проекты остаются видны.
- [x] [self] Esc очищает поиск и возвращает прежнее состояние раскрытия. (Esc in the field and in the rows)
- [x] [snap] Найденное с проектами над ним. (panel-tasks-search, «икон»)
UX:
- Flow: страница «Задачи» -> ⌘F или «…» > «Найти…» -> на месте поля «Новая задача» поле «Поиск в задачах», курсор в нём -> печатать: дерево сужается с каждой буквой до подходящих задач и проектов, проекты над ними видны и открыты -> ↓ уходит в строки, там Space, Return, ⌘⌫, ←→ работают как обычно -> Esc (в поле или в строках) очищает поиск: дерево снова целиком, проекты открыты и закрыты как до поиска, курсор в «Новая задача»; закрытие панели, ⌘1/⌘2 и ⇧⌘N тоже заканчивают поиск
- Surface: inline, системное поле поиска вместо поля добавления (та же строка над деревом, раскладка не прыгает; как поиск в Истории)
- States: совпадение: каждое слово запроса есть в названии задачи или проекта либо в пути проектов над ней, поэтому найденный проект показывает всё, что в нём; «Входящие» видны, только если в них есть совпадения; ничего нет: значок лупы, «Ничего не найдено» и «Нет задач по запросу «…»»; пустое поле: всё дерево; во время поиска ←→ открывают и закрывают проекты только на время поиска, а ⌘↑ ⌘↓ ⌘] ⌘[ недоступны (соседи строки скрыты, перемещение было бы вслепую); счётчики проектов показывают все открытые задачи, а не только найденные
- Words: пункт меню «Найти…» (⌘F); плейсхолдер «Поиск в задачах»; «Ничего не найдено»
- Access: VoiceOver «Поиск в задачах, поле поиска»; поиск не различает регистр и «ё/е», как в Истории; на странице «История» ⌘F ставит курсор в «Поиск в Истории»
Status: done (the filter lives in BarlistKit, `TaskTree.filtered(matching:)`, with History's matching moved to `Search`. ← and → during a search change only a set kept for the search, never `isExpanded` in the store, which is why Esc can put everything back. Self-test presses ⌘F, types, ↓, ←, Esc in the rows and in the field, and checks the «…» item and ⌘F on History. Unverified by hand: the field's clear button, VoiceOver, a real click into the search field)

### S-033 Показать список сочетаний клавиш
As the user, I press Command-/ (or open the footer menu) and see all Barlist shortcuts.
Screens: panel-shortcuts
Depends: S-031
Acceptance:
- [x] [snap] Список из исследования: ↑↓ ←→, ⌥, Return, Space, ⌘⌫, ⌘] ⌘[, ⌘↑ ⌘↓, ⌘Z, ⌘F, ⌘1 ⌘2, Esc. (panel-shortcuts shows the top; the self-test reads the whole list for these keys)
UX:
- Flow: ⌘/ или «…» > «Сочетания клавиш» (на обеих страницах) -> содержимое Barlist сменяется списком «Сочетания клавиш» (переключатель страниц и поле уходят, нижняя строка с «…» остаётся) -> прочитать, прокрутить колесом или ↑↓ -> Esc, Return, ⌘/ ещё раз или «Готово» возвращают ту же страницу, курсор где был до этого (поле «Новая задача» или «Поиск в Истории»); ⌘1/⌘2 закрывают список и открывают страницу
- Surface: страница внутри Barlist, без поповера и без отдельного окна (поповер из панели запрещён, sheet для чтения без действия тяжёл; таблица: «место, куда смотрят и возвращаются» в миниатюре, как Историю). Только чтение, ничего не меняет
- States: сочетание для открытия Barlist стёрто в Настройках: «Не задано»; оно всегда текущее из Настроек, с пометкой «меняется в Настройках»; длинный список прокручивается, заголовок и «Готово» остаются наверху
- Words: заголовок и пункт меню «Сочетания клавиш» (⌘/); кнопка «Готово»; разделы «Barlist», «Задачи», «История»; строки названы как пункты меню («Новый проект», «Переместить в проект выше», «Восстановить», …) или как действие («Перейти к строке по первым буквам», «Открыть или закрыть проект вместе с подпроектами»)
- Access: VoiceOver читает строку целиком: «Удалить, ⌘⌫»; заголовок «Сочетания клавиш» помечен как заголовок, разделы тоже; Esc и Return закрывают
Status: done (a page inside Barlist, `ShortcutsView`, built from `ShortcutList`, which the self-test reads; the first line reads the current global shortcut from KeyboardShortcuts. Any other ⌘ command closes the list first, so it acts on the page it names. Self-test covers ⌘/, the «…» item on both pages, Esc, ⌘/ again, ⌘1 and a fresh open. Unverified by hand: «Готово» with a real click, scrolling with the wheel, VoiceOver reading the rows)

### S-034 Начать печатать в дереве, и текст уйдёт в поле ввода
As the user, I open Barlist with the hotkey, move with the arrows to a project, and just start typing; the letters go into the «Новая задача» field and Return adds the task into that project.
Screens: panel-tasks
Depends: S-013, S-031
Acceptance:
- [x] [unit] Печатаемый символ при выделенной строке в дереве — сигнал «начать задачу»; Space, Return, Tab, Esc, стрелки и сочетания с ⌘/⌃ — нет.
- [x] [self] Хоткей -> ↓↓ до проекта «Работа» -> напечатать «Позвонить»: курсор в поле, в поле «Позвонить» (первая буква не потерялась), выделение в дереве осталось на «Работа», подсказка поля называет «Работа». (the self-test opens with the status item click, the same open as the hotkey; ↓ until «Работа»)
- [x] [self] Return добавляет задачу в «Работа», курсор остаётся в поле, цель та же.
- [x] [self] Выделена задача: печать уходит в поле, а задача попадёт в проект этой задачи (как S-013); Space на задаче по-прежнему отмечает её.
- [x] [self] Русская и английская раскладки: первая буква та, что на клавише, с учётом Shift. (self-test: key events built from the Russian and US layouts' key maps, Shift on and off; a real keyboard with each layout is manual, unverified by hand)
- [x] [self] Поиск по первым буквам (type-select из S-031) отключён: буквы больше не прыгают по строкам. Для поиска строки — ⌘F.
- [x] [self] Во время поиска ⌘F (S-032) и в Истории печать уходит в поле поиска, а не в «Новая задача».
UX:
- Flow: ⌃⌥Space -> курсор в «Новая задача» -> ↓/↑ по дереву до проекта -> любая буква или цифра: курсор возвращается в поле вместе с этой буквой, выделение и цель («Добавить в Работа › Сайт») остаются -> Return добавляет туда -> Esc очищает поле, второй Esc закрывает панель
- Surface: inline, то же поле ввода над деревом (решение пользователя 2026-11-26: печать в дереве = новая задача, вместо type-select)
- States: строка не выделена: цель «Входящие»; выделен проект во время переименования: буквы идут в поле переименования, как раньше
- Words: новых слов нет; в «Сочетаниях клавиш» строка «Перейти к строке по первым буквам» заменяется на «Начать новую задачу в выделенном проекте — печатать»
- Access: VoiceOver после перехода объявляет «Новая задача, текстовое поле»; нажатия без печатаемого символа работают как раньше
Status: done (`TypeToAdd.startsTyping` in BarlistKit decides which keys start a task, `TypeToAddTests`. In the rows such a key focuses the field above the tree, «Новая задача» or, during ⌘F, «Поиск в задачах», with the caret after what it holds, and the panel hands the same NSEvent to the field editor, so the characters are the ones the keyboard layout and Shift give, as in any field; the selection stays, so the target does too. On History the same goes to «Поиск в Истории». Type-select (`TypeSelect`) is gone. Unverified by hand: typing on a real keyboard in the Russian and English layouts, dead keys and input methods, VoiceOver announcing «Новая задача, текстовое поле»)

## M5 System
Итог: Barlist сам запускается, его хоткей настраивается, иконка не теряется.

### S-040 Открыть настройки
As the user, I choose "Settings…" in the footer menu (or press Command-,) and the Settings window opens in front of other apps.
Screens: settings
Depends: S-008
Acceptance:
- [self] Окно настроек выходит на передний план над активным приложением.
- [snap] Один экран: хоткей, запуск при входе, задержка ухода выполненных.
UX:
- Flow: «…» > «Настройки…» или ⌘, в панели -> панель закрывается, окно настроек выходит поверх активного приложения на последней открытой вкладке -> изменения применяются сразу, кнопок «Сохранить» нет -> ⌘W или красная кнопка закрывают окно, фокус возвращается в прежнее приложение
- Surface: системное окно Settings (сцена `Settings`): редкие постоянные настройки, к которым не возвращаются каждый день (HIG); всё на вкладке «Основные», цвет на «Оформление»
- States: окно уже открыто: выходит вперёд, второе не открывается; при открытии ничего не в фокусе
- Words: вкладки «Основные» и «Оформление» (заголовок окна идёт за вкладкой); строка «Версия»; пункт меню «Настройки…» (⌘,)
- Access: ⌘W закрывает, Tab ходит по элементам; VoiceOver читает вкладки по названиям
Status: done (cause of the old failures: since macOS 14 activation is cooperative, and `NSApp.activate()` from the accessory app behind a non-activating panel is only a request that macOS declined, so Barlist never became active and the window never key. `SettingsWindow` now calls `NSRunningApplication.current.activate(from: <the app in front>)`, which macOS honors, and on close hands the keyboard back with `previous.activate(from: .current)`; Barlist stays `.accessory`, no Dock icon. This does not depend on the event being a real one, so the synthetic ⌘, in the self-test exercises the same path. Self-test: the window opens key with Barlist active, above every other app's windows, with nothing focused (the recorder is no longer selected: `noInitialFocus` clears the first responder again when the window first turns key), closes the panel, stays one window, and closing gives the keyboard back to the app before. The `settings` snapshots are looked at, light and dark. Unverified by hand: a real ⌘, and a real click on «Настройки…», ⌘W, Tab order, VoiceOver. The completed-task row came with S-043)

### S-041 Сменить глобальный хоткей
As the user, I record a new shortcut in Settings and it opens the panel from then on.
Screens: settings
Depends: S-030, S-040
Acceptance:
- [self] Новый хоткей работает сразу и после перезапуска.
- [snap] Сочетание только с ⌥ и/или ⇧ отклоняется с пояснением (ограничение macOS 15+).
UX:
- Flow: Настройки > Основные > «Сочетание клавиш» -> клик по полю «Открыть Barlist» -> нажать новое сочетание -> оно сразу работает, подсказка иконки показывает его -> × в поле убирает сочетание; Esc отменяет запись
- Surface: поле записи сочетания KeyboardShortcuts.Recorder в строке настроек (одно значение)
- States: запись идёт: поле просит нажать сочетание, старое сочетание на это время не срабатывает; только ⌥ и/или ⇧: окно «Это сочетание не подойдёт: macOS 15 и новее не даёт приложениям из песочницы сочетания только с ⌥ и ⇧. Добавьте ⌘ или ⌃.», сочетание не меняется; занято системой или меню: предупреждение KeyboardShortcuts; сочетания нет: хоткей выключен
- Words: раздел «Сочетание клавиш», строка «Открыть Barlist», подпись под разделом «Работает в любом приложении. Нужна клавиша ⌘ или ⌃: сочетания только с ⌥ и ⇧ macOS не пропускает.»
- Access: поле доступно по Tab, VoiceOver читает «Открыть Barlist» и текущее сочетание
Status: done (all S-041 self-test steps pass: they store the shortcut the way the recorder does, check the hot key, the hint, UserDefaults and a real press, then put the person's shortcut back. The recorder's placeholder is KeyboardShortcuts' Russian «Добавить», since Info.plist declares Russian as the app's language; the recorder shows «⌃⌥Пробел». The `settings` snapshot shows the explanation in the section footer; the refusal alert itself is not captured. The recorder no longer opens selected (fixed with S-040). Unverified by hand: recording with the mouse and keyboard, Esc while recording, VoiceOver)

### S-042 Включить запуск при входе
As the user, I turn on "Open at Login" in Settings and Barlist starts with my Mac.
Screens: settings
Depends: S-040
Acceptance:
- [self] Используется `SMAppService.mainApp`; переключатель отражает реальный статус.
- [snap] При статусе `.requiresApproval` показан текст и кнопка, открывающая System Settings > Login Items.
UX:
- Flow: Настройки > Основные > «Открывать при входе» -> переключатель включён, Barlist запустится при следующем входе (macOS может показать своё уведомление об объекте входа) -> выключение убирает Barlist из объектов входа
- Surface: строка-переключатель в разделе «Запуск» окна настроек (одно значение вкл/выкл)
- States: ждёт разрешения (`.requiresApproval`): переключатель включён, под ним «Включите Barlist в Системных настройках > Основные > Объекты входа и расширения.» и кнопка «Открыть Объекты входа…»; ошибка: «Не удалось изменить запуск при входе: <причина>» под переключателем; статус перечитывается при открытии окна и каждые 2 с, пока оно открыто, так что разрешение из Системных настроек видно сразу
- Words: «Запуск» (раздел), «Открывать при входе», «Открыть Объекты входа…»
- Access: VoiceOver «Открывать при входе, переключатель»; текст о разрешении и кнопка идут сразу за переключателем по Tab
Status: done (all S-042 self-test steps pass and the `settings-login-approval` snapshot shows the text and «Открыть Объекты входа…». The self-test simulates statuses and never registers for real. Unverified: whether `register()` works for the ad-hoc signed copy in ~/Applications, and whether it survives a rebuild that changes the signature)

### S-043 Настроить, когда выполненное уходит из списка
As the user, I choose "Immediately", "After 2 seconds" or "Never (move to bottom)" for completed tasks in Settings.
Screens: settings, settings-done-never, panel-tasks-done
Depends: S-004, S-040
Acceptance:
- [x] [unit] «Никогда» оставляет выполненные внизу своего проекта до ухода в Историю вручную. (KeepDoneTests)
- [x] [self] «Сразу», «Никогда», «Убрать выполненные» (⌘K) с ⌘Z, выход из «Никогда».
- [x] [snap] Строка настроек и подпись при «Никогда»; выполненные внизу «Входящих». (settings, settings-done-never, panel-tasks-done)
UX:
- Flow: Настройки > Основные > «Выполненные задачи» > «Уходят из списка»: «Сразу», «Через 2 секунды» (по умолчанию), «Никогда (вниз списка)» -> применяется сразу. «Сразу»: Space или кружок, строка уходит в тот же миг, ⌘Z возвращает. «Через 2 секунды»: как в S-004. «Никогда»: строка 2 с стоит на месте (можно передумать), потом опускается вниз своего проекта, зачёркнутая, с заполненным кружком; Space или кружок на ней возвращают в работу, на прежнее место -> когда нужно, «…» > «Убрать выполненные» (⌘K) уносит все выполненные строки в Историю разом, ⌘Z возвращает их в список
- Surface: строка-меню (Picker) в окне настроек, раздел «Выполненные задачи» (одно значение из трёх); «Убрать выполненные» — пункт меню «…» на странице «Задачи», без диалога (обратимо через ⌘Z)
- States: «Никогда»: выполненная задача находится в одном месте — в списке; в Историю (и в «Очистить Историю…») она попадает только после «Убрать выполненные», с датой, когда её выполнили; внизу проекта выполненные идут в порядке выполнения, последняя ниже всех; ⌘↑ ⌘↓ ⌘] ⌘[ на выполненной строке недоступны; счётчик проекта считает только открытые; переход на «Никогда» не поднимает в список то, что уже в Истории; уход с «Никогда» уносит оставшиеся выполненные в Историю; «Убрать выполненные» недоступен, когда выполненных строк в списке нет, и скрыт в других режимах
- Words: раздел «Выполненные задачи», строка «Уходят из списка», варианты «Сразу», «Через 2 секунды», «Никогда (вниз списка)»; подпись при «Никогда»: «Выполненные остаются внизу проекта, пока вы не выберете «Убрать выполненные» в меню «…» (⌘K).»; пункт меню «Убрать выполненные» (⌘K); в меню отмены «Отменить уборку выполненных»; VoiceOver «Выполненные убраны в Историю»
- Access: VoiceOver «Уходят из списка, всплывающее меню, Через 2 секунды»; выполненная строка отличается не только цветом: заполненный кружок с галочкой и зачёркнутое название; при Reduce Motion строка не едет вниз, а появляется внизу через затухание
Status: done (`TaskStore.keepsDoneSince` holds the date from which done tasks stay; the tree, History and «Очистить Историю…» all read it, so a task is in exactly one place. «Убрать выполненные» only moves that date, which makes it one undo step without touching the tasks; the date lives in UserDefaults, not in the database (no schema change; it would not sync over iCloud later). The mode is a real setting the self-test changes and puts back; snapshots keep it at the default. Self-test: the Picker itself is not read (SwiftUI builds its accessibility only for a real client), the snapshots show it. Unverified by hand: choosing in the real pop-up, a mouse click on the circle of a done row, the fade under Reduce Motion, VoiceOver)

## M6 Polish
Итог: мышью работает так же удобно, как клавиатурой.

### S-050 Перетащить задачу или проект в другой проект
As the user, I drag a row onto a project to move it inside, or between rows to reorder.
Screens: panel-tasks-deep
Depends: S-017, S-018
Acceptance:
- [x] [self] Бросок на проект переносит внутрь, между строками меняет порядок; индикатор показывает, что произойдёт.
- [x] [self] Свёрнутый проект раскрывается при наведении на него во время перетаскивания.
- [ ] [manual] Панель не закрывается во время перетаскивания. (построено: `BarlistPanel.isDraggingRow`; рукой не проверено)
- [x] [unit] Бросок проекта в собственного потомка запрещён. (DropTests)
UX:
- Flow: взять строку задачи или проекта мышью -> над проектом он подсвечивается (строка ляжет внутрь, вниз своего вида); между строками линия показывает место; над задачей линия встаёт выше или ниже неё по половине строки -> свёрнутый проект раскрывается, если задержаться над ним 0,7 с -> отпустить: строка на новом месте и выделена, ⌘Z «Отменить перемещение».
- States: задача встаёт только среди открытых задач (после подпроектов), проект только среди проектов и никогда выше «Входящих» или внутрь них; задача между проектами верхнего уровня идёт во «Входящие»; «Входящие» и выполненные строки не перетаскиваются; во время поиска перетаскивания нет (как ⌘↑ ⌘↓); проект в себя или в своего потомка не бросается (нет индикатора).
Status: done (`TaskTree.dropTarget` переводит предложение NSOutlineView в место той же логики, что ⌘] и ⌘↑ (`TaskStore.move(_:into:at:)`). Клики по строке теперь идут в NSOutlineView (ячейка пропускает их, кроме кружка и поля переименования), поэтому выделение, двойной клик и перетаскивание делает сам outline; подсказка с полным названием висит на строке. Self-test вызывает обработчики броска напрямую: настоящий drag мышью рукой не проверен, как и то, что панель не закрывается)

### S-051 Контекстное меню строки
As the user, I right-click a task or project and pick Rename, Complete, New Subproject, Move to…, or Delete.
Screens: panel-menu, panel-menu-task
Depends: S-012, S-016
Acceptance:
- [x] [snap] Пункты меню показывают свои сочетания клавиш. (panel-menu, panel-menu-task)
- [x] [self] «Переместить в» открывает подменю с деревом проектов.
UX:
- Flow: правый клик по задаче -> «Переименовать» (Return), «Выполнить» (Пробел; на выполненной «Вернуть в работу»), «Переместить в» ›, «Удалить» (⌘⌫), «Новый проект» (⇧⌘N). По проекту -> «Новый подпроект» (⇧⌘N), «Переименовать», «Переместить в» ›, «Удалить». В подменю «Входящие» (для задачи) или «Верхний уровень» (для проекта), затем все проекты деревом с отступами; выбор кладёт строку вниз выбранного места, раскрывает его и выделяет строку; ⌘Z «Отменить перемещение».
- States: текущее место отмечено галочкой и недоступно; проект не выбирается в себя и своих потомков; «Переместить в» недоступно для выполненной задачи, для «Входящих» и во время поиска; длинное название проекта в подменю обрезается посередине (полное в подсказке). То же подменю есть в меню «…» для выделенной строки.
- Words: «Переместить в» без многоточия (это подменю); «Верхний уровень».
Status: done (also unified the spelling of Space: the global shortcut in «Сочетания клавиш» and the icon's tooltip now read «⌃⌥Пробел», as the recorder in Settings and the menus write it, and the list and the circle's tooltip say «Пробел». Snapshots show the menus closed; the submenu was looked at once with the pointer moved over it (not kept: it would move the person's pointer). Unverified by hand: a real right-click and choosing in the submenu with the mouse)

### S-052 Иконка приложения
As the user, I see a proper Barlist icon in Settings, Finder and Login Items.
Screens: settings
Acceptance:
- [x] [snap] Иконка Liquid Glass, читается в светлой, тёмной и tinted версиях. (tools/icon_review.sh: Default, Dark, TintedDark, ClearLight, 32 и 16 pt; отдельно TintedLight и ClearDark; settings)
Status: done (the icon from commit 1cf6718 reads in every look, no change to it. Settings had no place that showed it: the last row of «Основные» is now the icon, «Barlist» and «Версия 0.1» instead of the bare «Версия» row. Self-test checks the compiled icon is in the bundle. Unverified by hand: Finder and Системные настройки > Объекты входа)

### S-053 Видеть длинную задачу целиком
As the user, I read a long task like «20 декабря созвониться с директором Симплекс - Дмитрием Владимировичем. +79264265555» without hovering over it.
Screens: panel-tasks-long, panel-edit-long
Depends: S-010, S-005
UX:
- Название задачи переносится максимум на 2 строки, длиннее обрезается многоточием в конце (не посередине). Высота строки подстраивается под текст.
- Выделенная задача показывает весь текст, без ограничения строк; при уходе выделения строка снова сворачивается до 2 строк.
- Поле переименования задачи тоже переносит строки и растёт по высоте; Return сохраняет, как раньше (перенос строки в названии не вводится).
- Проекты остаются в одну строку с обрезкой посередине.
- Подсказка с полным текстом при наведении остаётся только для обрезанных строк.
Acceptance:
- [x] [snap] Длинная задача в 2 строки с многоточием в конце; выделенная видна целиком; светлая и тёмная темы. (panel-tasks-long)
- [x] [self] Выделение длинной задачи меняет высоту строки, уход выделения возвращает её; ↑↓ проходят по строкам без прыжков.
- [x] [snap] Переименование длинной задачи показывает весь текст в несколько строк. (panel-edit-long)
Status: done (the title is an AppKit wrapping label and the same kind of field measures it (`TitleMetrics`), so the outline's `heightOfRowByItem` matches what the row draws; heights are noted again without animation when the width, the selection, the edited row or the tree change, and on every keystroke in the rename field. Titles use the plain system font at the body size: with the text-style font macOS 26 hyphenates Russian words in labels, and the rename field would wrap differently. A pasted line break becomes a space; ⌥Return and ⌃Return do nothing. Seed data has the example task. Unverified by hand: hovering for the tooltip, typing in the field with a real keyboard, VoiceOver reading a wrapped row)

## M7 Recognition
Итог: из текста задачи Barlist сам видит срок и телефон. Решения пользователя (2026-12-04): дата становится сроком задачи, только если указана явно; без даты задача остаётся просто текстом; телефон по клику копируется; распознанная дата убирается из названия.

### S-060 Срок из даты в тексте задачи
As the user, I type «20 декабря созвониться с директором Симплекс +79264265555» and get the task «Созвониться с директором Симплекс +79264265555» due 20 December.
Screens: panel-tasks-due
Depends: S-003, S-005
UX:
- Явная дата — это день с месяцем: «20 декабря», «20 дек», «20 дек.», «20.12», «20.12.2026», «20.12.26». Слова «сегодня», «завтра», дни недели и время не распознаются: они остаются текстом.
- Без года берётся ближайшая такая дата начиная с сегодня (21 января, набранное 4 декабря, это следующий год). Невозможная дата («31.02») не распознаётся и остаётся текстом.
- Распознаётся первая явная дата; она уходит из названия вместе с лишними пробелами и знаком перед ней («, », « - »). Если дата стояла в начале, первая буква названия становится заглавной.
- Задача только из даты («20 декабря») не распознаётся: название не может стать пустым, текст остаётся как есть.
- Переименование работает так же: новая дата в тексте ставит новый срок и уходит из названия; без даты срок не меняется.
- «Убрать срок» в контекстном меню строки и в меню «…» (⇧⌘D, если свободно); одно действие отмены: «Отменить изменение срока».
- Срок не меняет порядок задач: порядок задаёт пользователь.
- Модель: `TaskItem.dueDate: Date?` (только день, без времени), необязательное поле, совместимо с CloudKit.
Acceptance:
- [unit] Парсер дат в BarlistKit: все форматы выше, год по умолчанию, невозможные даты, дата в начале, середине и конце, задача только из даты, слова «завтра» и «понедельник» не трогаются, телефон и числа вроде «3 шт» и «v2.1» не принимаются за дату.
- [self] Ввод «20 декабря созвониться…» создаёт задачу без даты в названии и со сроком; переименование с новой датой меняет срок; «Убрать срок» и ⌘Z.
Status: done

### S-061 Срок в строке задачи
As the user, I see each task's due date at the right of its row and notice overdue tasks at once.
Screens: panel-tasks-due
Depends: S-060
UX:
- Справа в строке задачи короткая дата: «20 дек»; в другом году «20 дек 2027». Сегодня: «Сегодня» цветом акцента. Прошедший срок: дата красным (системный красный). Вторичным цветом в остальных случаях.
- Строка задачи с длинным названием переносится, не залезая под дату (S-053).
- Выполненные задачи показывают срок вторичным цветом, без красного.
- Подсказка на дате: полная дата («Срок: 20 декабря 2026»). VoiceOver читает «срок 20 декабря» или «просрочено, срок 20 декабря».
- В Истории строка тоже показывает срок вторичным цветом, если он был.
- Смена дня (полночь, пробуждение Mac) обновляет «Сегодня» и красный цвет без перезапуска.
Acceptance:
- [snap] panel-tasks-due: задачи со сроком в прошлом, сегодня, в этом году и в следующем; длинная задача со сроком; светлая и тёмная темы.
- [unit] Форматирование и состояние срока (прошёл, сегодня, будущий) от заданной «сегодняшней» даты.
- [self] Смена дня пересчитывает состояние без перезапуска.
Status: todo

### S-062 Скопировать телефон из задачи кликом
As the user, I click the phone number in a task and it is copied, ready to paste into my phone or a messenger.
Screens: panel-tasks-due
Depends: S-010
UX:
- Телефон в названии находит `NSDataDetector` (`.phoneNumber`) и показывает цветом акцента; курсор над ним — рука.
- Клик по номеру копирует его в буфер обмена в том виде, как он набран; выделение строки не меняется, переименование не начинается. Рядом коротко показывается «Номер скопирован» и VoiceOver говорит то же.
- С клавиатуры: «Скопировать номер» в контекстном меню строки и в меню «…» (⇧⌘C), только когда в задаче есть номер; если номеров несколько, подменю с каждым.
- Номер остаётся в названии; в поле переименования он обычный текст.
Acceptance:
- [unit] Поиск номеров: «+79264265555», «8 (926) 426-55-55», «+7 926 426 55 55»; дата «20.12.2026» и «3 шт» не номера.
- [self] Клик по номеру кладёт его в буфер (проверка через `NSPasteboard`) и не начинает переименование; пункт меню появляется только при номере.
- [snap] Номер выделен цветом акцента в светлой и тёмной темах.
Status: todo

## Later
- Синхронизация с iCloud и приложение для iPhone (схема уже готова к CloudKit).
- Дедлайны, напоминания, ввод естественным языком (`#проект`, даты).
- Заметки к задаче.
- Экспорт JSON/CSV, Shortcuts, CLI и MCP для агентов.
- Счётчик открытых задач на иконке.
- Режим «фокус на проекте» (drill-in) или хлебные крошки, если дерево в 360 pt окажется тесным (проверка в S-010).
- Отделение панели в отдельное окно (detachable popover).

## Dropped
- Аккаунты и вход: одно приложение для одного человека.
- Совместные проекты и общий доступ: пользователь один.
- Теги, приоритеты, повторы: противоречат простоте, за которую хвалят маленькие приложения для меню-бара.
- Импорт из Apple Reminders: EventKit не отдаёт подзадачи и группы, дерево не перенести.
- Календарь, Review, Perspectives: это функции больших менеджеров, они вне ниши.
- Стрики, достижения, геймификация.
