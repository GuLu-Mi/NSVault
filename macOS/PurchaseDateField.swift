import SwiftUI

struct PurchaseDateField: View {
  @Binding var hasDate: Bool
  @Binding var date: Date
  let language: GameTitleLanguage
  var label = "购买日期"
  var timeZone = TimeZone.current
  @State private var open = false

  var body: some View {
    HStack(spacing: 8) {
      Text(language.text(label))
      Button { open = true } label: {
        HStack(spacing: 7) {
          Image(systemName: "calendar")
          Text(hasDate ? display(date, language, timeZone) : language.text("选择日期")).lineLimit(1)
          Image(systemName: "chevron.down").font(.caption2)
        }.padding(.horizontal, 10).frame(height: 29)
          .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
      }.buttonStyle(.plain).accessibilityLabel(language.text("选择日期"))
        .accessibilityValue(hasDate ? display(date, language, timeZone) : "")
        .popover(isPresented: $open, arrowEdge: .bottom) {
          PurchaseCalendar(date: hasDate ? date : Date(), hasDate: hasDate, language: language, timeZone: timeZone, cancel: { open = false }) { value in
            date = value
            hasDate = true
            open = false
          }
        }
      if hasDate {
        Button { hasDate = false } label: { Image(systemName: "xmark.circle.fill") }
          .buttonStyle(.plain).foregroundStyle(.secondary)
          .accessibilityLabel(language.text("清除日期")).help(language.text("清除日期"))
      }
    }
  }
}

private func display(_ date: Date, _ language: GameTitleLanguage, _ timeZone: TimeZone) -> String {
  date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: language.rawValue), timeZone: timeZone))
}

struct PurchaseCalendar: View {
  let language: GameTitleLanguage
  let pick: (Date) -> Void
  let cancel: () -> Void
  @State private var month: Date
  @State private var draft: Date?
  private let calendar: Calendar

  init(date: Date, hasDate: Bool, language: GameTitleLanguage, timeZone: TimeZone,
       cancel: @escaping () -> Void, pick: @escaping (Date) -> Void) {
    self.language = language
    self.pick = pick
    self.cancel = cancel
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = Locale(identifier: language.rawValue)
    calendar.timeZone = timeZone
    self.calendar = calendar
    _month = State(initialValue: calendar.dateInterval(of: .month, for: date)!.start)
    _draft = State(initialValue: hasDate ? date : nil)
  }

  private var year: Int { calendar.component(.year, from: month) }
  private var number: Int { calendar.component(.month, from: month) }
  private var startOffset: Int { (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7 }

  var body: some View {
    VStack(spacing: 8) {
      HStack(spacing: 4) {
        Menu {
          ForEach((year - 15)...(year + 15), id: \.self) { y in
            Button(String(y)) { move(.year, by: y - year) }
          }
        } label: { Text(verbatim: String(year)) }
        .menuStyle(.borderlessButton).fixedSize().accessibilityLabel(language.text("年份"))
        Menu {
          ForEach(1...12, id: \.self) { m in
            Button(calendar.standaloneMonthSymbols[m - 1]) { move(.month, by: m - number) }
          }
        } label: { Text(calendar.standaloneMonthSymbols[number - 1]) }
        .menuStyle(.borderlessButton).fixedSize().accessibilityLabel(language.text("月份"))
        Spacer()
        monthButton("chevron.left", label: "上个月", step: -1)
        monthButton("chevron.right", label: "下个月", step: 1)
      }.font(.headline)
      Divider()
      let symbols = calendar.shortStandaloneWeekdaySymbols
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 3) {
        ForEach(0..<7, id: \.self) { i in
          Text(symbols[(calendar.firstWeekday - 1 + i) % 7]).font(.caption2)
            .foregroundStyle(.secondary).frame(height: 19)
        }
        let count = calendar.range(of: .day, in: .month, for: month)!.count
        ForEach(0..<(startOffset + count), id: \.self) { cell in
          if cell < startOffset { Color.clear.frame(height: 27).accessibilityHidden(true) }
          else {
            let d = calendar.date(byAdding: .day, value: cell - startOffset, to: month)!
            let selected = draft.map { calendar.isDate(d, inSameDayAs: $0) } ?? false
            Button { draft = d } label: {
              Text(verbatim: String(cell - startOffset + 1)).font(.callout.monospacedDigit())
                .frame(width: 29, height: 27)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7)
                  .strokeBorder(calendar.isDateInToday(d) && !selected ? Color.accentColor : .clear))
                .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(display(d, language, calendar.timeZone))
              .accessibilityAddTraits(selected ? .isSelected : [])
          }
        }
      }
      Divider()
      HStack {
        Spacer()
        Button(language.text("取消"), action: cancel)
        Button(language.text("确认")) { if let draft { pick(draft) } }
          .buttonStyle(.borderedProminent).disabled(draft == nil)
      }.controlSize(.small)
    }.padding(14).frame(width: 270)
  }

  private func move(_ component: Calendar.Component, by change: Int) {
    if let value = calendar.date(byAdding: component, value: change, to: month) { month = value }
  }
  private func monthButton(_ symbol: String, label: String, step: Int) -> some View {
    Button { move(.month, by: step) } label: { Image(systemName: symbol).frame(width: 22, height: 22) }
      .buttonStyle(.plain).accessibilityLabel(language.text(label))
  }
}
