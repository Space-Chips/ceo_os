import DeviceActivity
import ExtensionKit
import SwiftUI

struct WeeklyAverageScreenTimeReport: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context = .ceoosWeeklyAverageScreenTime
    let content: (ScreenTimeMetricConfiguration) -> ScreenTimeMetricView

    func makeConfiguration(
        representing data: DeviceActivityResults<DeviceActivityData>
    ) async -> ScreenTimeMetricConfiguration {
        let french = ScreenTimeLanguage.isFrench()
        // One total per calendar day, summed across the devices that reported it.
        let secondsByDay = await data
            .flatMap { $0.activitySegments }
            .reduce(into: [Date: TimeInterval]()) { totals, segment in
                let day = Calendar.current.startOfDay(for: segment.dateInterval.start)
                totals[day, default: 0] += segment.totalActivityDuration
            }
        // The average is over the days that had activity, not over a fixed seven:
        // a new install has fewer days of data, and dividing by seven under-reports it.
        let activeDays = secondsByDay.values.filter { $0 > 0 }.count
        let totalSeconds = secondsByDay.values.reduce(0, +)
        let averageSeconds = totalSeconds / Double(max(activeDays, 1))

        return ScreenTimeMetricConfiguration(
            title: french ? "MOY. 7 J" : "7D AVG",
            value: ScreenTimeMetricFormatter.string(from: averageSeconds, french: french),
            subtitle: french ? "7 derniers jours" : "last 7 days"
        )
    }
}
