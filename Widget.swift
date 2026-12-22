import AppIntents
import SwiftUI
import WidgetKit

struct Customize: WidgetConfigurationIntent {
  static var title: LocalizedStringResource = "Виджет Vicsap Studio"
  @Parameter(title: "Синяя тема", default: false) var blue: Bool
  @Parameter(title: "Показывать нагрузку", default: true) var showLoad: Bool
  @Parameter(title: "Показывать время работы", default: true) var showTime: Bool
  @Parameter(title: "Память в гигабайтах", default: false) var gb: Bool
}
struct Reading: TimelineEntry {
  let date = Date()
  let uptime: Int
  let ram: Int?
  let load: Double?
  let config: Customize
  init(_ config: Customize = Customize()) {
    self.config = config
    uptime = Int(ProcessInfo.processInfo.systemUptime / 60)
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }
    var vm = vm_statistics64()
    var n = mach_msg_type_number_t(MemoryLayout.size(ofValue: vm) / 4)
    let result = withUnsafeMutablePointer(to: &vm) { ptr in
      ptr.withMemoryRebound(to: integer_t.self, capacity: Int(n)) {
        host_statistics64(host, HOST_VM_INFO64, $0, &n)
      }
    }
    ram =
      result == 0
      ? Int(
        (UInt64(vm.active_count) + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count))
          * UInt64(vm_kernel_page_size) * 100 / ProcessInfo.processInfo.physicalMemory) : nil
    var value = 0.0
    load = getloadavg(&value, 1) == 1 ? value : nil
  }
}
struct Provider: AppIntentTimelineProvider {
  func placeholder(in context: Context) -> Reading { Reading() }
  func snapshot(for configuration: Customize, in context: Context) async -> Reading {
    Reading(configuration)
  }
  func timeline(for configuration: Customize, in context: Context) async -> Timeline<Reading> {
    Timeline(entries: [Reading(configuration)], policy: .after(Date().addingTimeInterval(900)))
  }
}
@main struct StatsWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "StudioSnapshot", intent: Customize.self, provider: Provider()) {
      r in
      let tint: Color = r.config.blue ? .cyan : .mint
      VStack(alignment: .leading, spacing: 7) {
        HStack {
          Text("VICSAP").bold().foregroundStyle(tint)
          Spacer()
          Text(r.date, style: .time).foregroundStyle(.secondary)
        }
        HStack {
          Text("RAM")
          Spacer()
          Text(
            r.ram.map {
              r.config.gb
                ? String(
                  format: "%.1f GB",
                  Double($0) * Double(ProcessInfo.processInfo.physicalMemory) / 107_374_182_400)
                : "\($0)%"
            } ?? "—"
          ).bold()
        }
        GeometryReader { g in
          ZStack(alignment: .leading) {
            Color.gray.opacity(0.35)
            tint.frame(width: g.size.width * CGFloat(r.ram ?? 0) / 100)
          }
        }.frame(height: 6)
        if r.config.showLoad {
          HStack {
            Text("За 1 мин")
            Spacer()
            Text(r.load.map { String(format: "%.2f", $0) } ?? "—")
          }
        }
        if r.config.showTime {
          HStack {
            Text("Время")
            Spacer()
            Text("\(r.uptime/1440)d \(r.uptime/60%24)h")
          }
        }
      }.font(.system(size: 12)).monospacedDigit().foregroundStyle(.white).containerBackground(
        for: .widget
      ) { Color(red: 0.09, green: 0.12, blue: 0.17) }
    }.configurationDisplayName("Vicsap Studio").description(
      "Память, средняя нагрузка за минуту и время работы. Вверху — время замера."
    ).supportedFamilies([.systemSmall])
  }
}
