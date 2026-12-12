import Foundation

@main
struct TodoQuickEntryTest {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 28_800)!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 16))!
        func parse(_ query: String) -> TodoQuickEntry? {
            TodoQuickEntry.query(query, now: now, calendar: calendar, projects: ["Work"])
        }
        let date = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 9))
        precondition(parse("明天 9 点交周报 #Work") == TodoQuickEntry(
            title: "交周报", reminder: date, plannedDay: "2027-01-01", project: "Work"))
        precondition(parse("明天9点半交周报")?.reminder == date?.addingTimeInterval(1800))
        precondition(parse("明天9点30分交周报")?.title == "交周报")
        precondition(parse("todo tomorrow 09:00 Report")?.reminder == date)
        precondition(parse("待办 今天 整理文档") == TodoQuickEntry(title: "整理文档", plannedDay: "2026-12-31"))
        precondition(parse("todo Buy milk #Unknown") == TodoQuickEntry(title: "Buy milk #Unknown"))
        precondition(parse("今天 9 点开会") == nil && parse("明天 26:00 开会") == nil)
        precondition(parse("todo 今天 9 点开会") == TodoQuickEntry(title: "今天 9 点开会"))
        precondition(parse("todo ") == nil && parse("today") == nil && parse("Tomorrowland") == nil)
        precondition(parse("todo abc\nxyz") == nil && parse("todo " + String(repeating: "x", count: 4100)) == nil)
        print("Quick tasks preview the date, time and known project without consuming unrelated queries.")
    }
}
