import BarlistKit
import Foundation
import SwiftData

/// Sample data for snapshots: APP_SEED=1 with APP_STORE set fills an empty
/// store. Only what a person can make in the app (S-002): titles, the
/// project a task is in, order, completedAt, deletedAt, due dates (S-060), plus the History
/// events those actions write. Nothing the stories do not let people create.
@MainActor
enum SeedData {
    static func insertIfRequested(into model: AppModel) {
        guard ProcessInfo.processInfo.environment["APP_SEED"] == "1" else { return }
        guard Store.isOverridden else {
            print("APP_SEED ignored: APP_STORE must point to a test store")
            return
        }
        guard let context = model.container?.mainContext,
              ((try? context.fetchCount(FetchDescriptor<TaskItem>())) ?? 0) == 0 else { return }
        insert(into: context, now: .now)
        try? context.save()
    }

    /// The task S-053 and S-060 are about, as «20 декабря созвониться…» leaves it: due 20 December.
    static let longExample = "Созвониться с директором Симплекс - Дмитрием Владимировичем. +79264265555"

    static func insert(into context: ModelContext, now: Date) {
        func ago(_ hours: Double) -> Date { now.addingTimeInterval(-hours * 3_600) }
        func event(_ kind: TaskEventKind, _ task: TaskItem, _ date: Date) {
            context.insert(TaskEvent(kind: kind, taskUID: task.uid, taskTitle: task.title, projectPath: Queries.path(of: task.project), date: date))
        }
        let calendar = DueDateParser.calendar
        let today = calendar.startOfDay(for: now)
        func inDays(_ days: Int) -> Date? { calendar.date(byAdding: .day, value: days, to: today) }
        func task(_ title: String, in project: Project? = nil, at index: Int, created hours: Double, due: Date? = nil) -> TaskItem {
            let task = TaskItem(title: title, project: project, sortIndex: Double(index), createdAt: ago(hours), dueDate: due)
            context.insert(task)
            event(.created, task, task.createdAt)
            return task
        }

        // «Входящие»: short and long titles; due today, next year, this year (S-061).
        _ = task("Позвонить Анне", at: 0, created: 1, due: today)
        let nextYear = calendar.component(.year, from: today) + 1
        _ = task("Записаться к стоматологу", at: 1, created: 3, due: DueDateParser.date(day: 15, month: 1, year: nextYear, today: today))
        _ = task("Прочитать статью про local-first и выписать три идеи, которые стоит попробовать в Barlist", at: 2, created: 5, due: inDays(5))
        // S-053: a long one that takes 3 lines in the panel; S-060: typed as «20 декабря созвониться…».
        _ = task(longExample, at: 3, created: 20, due: DueDateParser.date(day: 20, month: 12, year: nil, today: today))
        // Overdue (S-061).
        _ = task("Продлить паспорт", at: 4, created: 26, due: inDays(-3))
        _ = task("Купить батарейки для мыши", at: 5, created: 30)

        // Projects, five levels deep under Работа (S-010, panel-tasks-deep), all
        // closed: opening a project is something people do, not seed data.
        func project(_ title: String, in parent: Project? = nil, at index: Int, created hours: Double) -> Project {
            let project = Project(title: title, sortIndex: Double(index), createdAt: ago(hours))
            context.insert(project)
            project.parent = parent
            return project
        }
        let work = project("Работа", at: 0, created: 200)
        let site = project("Сайт", in: work, at: 0, created: 190)
        let design = project("Дизайн", in: site, at: 0, created: 170)
        let icons = project("Иконки", in: design, at: 0, created: 160)
        let variants = project("Варианты для тёмной темы и высокого контраста", in: icons, at: 0, created: 150)
        let hiring = project("Найм", in: work, at: 1, created: 140)
        let home = project("Дом", at: 1, created: 180)
        let repair = project("Ремонт ванной", in: home, at: 0, created: 120)
        _ = project("Путешествие в Грузию осенью: билеты, жильё и маршрут по горам", at: 2, created: 110)
        _ = task("Подготовить квартальный отчёт", in: work, at: 0, created: 48)
        _ = task("Обновить главную страницу", in: site, at: 0, created: 40)
        _ = task("Собрать отзывы клиентов для раздела «О нас»", in: site, at: 1, created: 39)
        _ = task("Выбрать шрифт для заголовков", in: design, at: 0, created: 38)
        _ = task("Нарисовать иконку корзины", in: icons, at: 0, created: 37)
        _ = task("Проверить контраст иконок на тёмном фоне в режиме повышенной контрастности", in: variants, at: 0, created: 36)
        _ = task("Сделать вариант для меню-бара", in: variants, at: 1, created: 35)
        _ = task("Написать вакансию дизайнера", in: hiring, at: 0, created: 34)
        _ = task("Поменять фильтр в вытяжке", in: home, at: 0, created: 72)
        _ = task("Выбрать плитку", in: repair, at: 0, created: 70)

        // Done and deleted: they live in History.
        let done = task("Оплатить интернет", at: 6, created: 50, due: inDays(-1))
        done.completedAt = ago(20)
        event(.completed, done, ago(20))
        let doneWork = task("Отправить счёт клиенту", in: work, at: 1, created: 60)
        doneWork.completedAt = ago(2)
        event(.completed, doneWork, ago(2))
        let gone = task("Старая идея для блога", in: site, at: 2, created: 100)
        gone.deletedAt = ago(30)
        event(.deleted, gone, ago(30))

        // More History (S-020): today, yesterday and earlier days, done and deleted.
        let gift = task("Купить подарок коллеге", at: 7, created: 8)
        gift.deletedAt = ago(1.5)
        event(.deleted, gift, ago(1.5))
        let tiles = task("Заказать образцы плитки", in: repair, at: 1, created: 90)
        tiles.completedAt = ago(0.5)
        event(.completed, tiles, ago(0.5))
        let parcel = task("Забрать посылку на почте", at: 8, created: 120)
        parcel.completedAt = ago(75)
        event(.completed, parcel, ago(75))
        let draft = task("Черновик письма о переезде офиса и новых пропусках для всей команды", in: work, at: 2, created: 150)
        draft.deletedAt = ago(100)
        event(.deleted, draft, ago(100))
        // S-062: a phone number to copy, short enough to show whole.
        _ = task("Уточнить адрес у курьера 8 (926) 426-55-55", at: 10, created: 32)
        let visa = task("Проверить, нужна ли виза", at: 9, created: 300)
        visa.completedAt = ago(250)
        event(.completed, visa, ago(250))
    }
}
