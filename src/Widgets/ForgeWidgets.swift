import SwiftUI
import WidgetKit
import ActivityKit

struct ForgeEntry: TimelineEntry { let date:Date; let snapshot:ForgeSnapshot }
struct ForgeProvider: TimelineProvider {
    func placeholder(in context:Context)->ForgeEntry { ForgeEntry(date:Date(),snapshot:.empty) }
    func getSnapshot(in context:Context,completion:@escaping(ForgeEntry)->Void) {completion(ForgeEntry(date:Date(),snapshot:.read()))}
    func getTimeline(in context:Context,completion:@escaping(Timeline<ForgeEntry>)->Void) {
        let now = Date()
        let midnight = Calendar.current.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(86400)
        let entries = [ForgeEntry(date:now,snapshot:.read()), ForgeEntry(date:midnight,snapshot:.empty)]
        completion(Timeline(entries:entries,policy:.after(midnight)))
    }
}
struct ForgeTodayView: View {
    let entry: ForgeEntry
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            Label("AuraForge",systemImage:"bolt.fill").font(.headline).foregroundStyle(.red)
            if entry.snapshot.date == .distantPast {
                Text("Apri l'app per aggiornare").font(.caption)
            } else {
                Label(entry.snapshot.workouts ? "Workout fatto" : "Workout da fare",systemImage:entry.snapshot.workouts ? "checkmark.circle.fill":"dumbbell").font(.caption)
                Label("\(entry.snapshot.steps) passi",systemImage:"figure.walk").font(.caption)
                Label("\(entry.snapshot.tasks) impegni · \(entry.snapshot.studied) min studio",systemImage:"book.closed").font(.caption).lineLimit(2)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading).padding(8).foregroundStyle(.white).privacySensitive()
    }
}
struct ForgeToday: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind:"ForgeToday",provider:ForgeProvider()) { entry in
            if #available(iOS 17.0, *) { ForgeTodayView(entry:entry).containerBackground(.black,for:.widget) }
            else { ForgeTodayView(entry:entry).background(Color.black) }
        }.configurationDisplayName("AuraForge Oggi").description("Attività e impegni della giornata.").supportedFamilies([.systemSmall,.systemMedium])
    }
}
@available(iOS 16.2, *)
struct ForgeTimerView:View {
    let end:Date
    var body:some View {
        let now = Date()
        if end > now {Text(timerInterval:now...end,countsDown:true).monospacedDigit()}
        else {Text("00:00").monospacedDigit()}
    }
}
@available(iOS 16.2, *)
struct ForgeLive:Widget {
    var body:some WidgetConfiguration {
        ActivityConfiguration(for:ForgeTimerAttributes.self) { context in
            HStack {Label(context.attributes.title,systemImage:"timer"); Spacer(); ForgeTimerView(end:context.state.end).font(.title2.bold())}
            .padding().foregroundStyle(.white).privacySensitive().activityBackgroundTint(.black).activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading){Image(systemName:"bolt.fill").foregroundStyle(.red)}
                DynamicIslandExpandedRegion(.center){Text(context.attributes.title).font(.caption)}
                DynamicIslandExpandedRegion(.trailing){ForgeTimerView(end:context.state.end).font(.headline)}
            } compactLeading:{Image(systemName:"timer").foregroundStyle(.red)}
            compactTrailing:{ForgeTimerView(end:context.state.end).font(.caption2).frame(maxWidth:55)}
            minimal:{Image(systemName:"timer").foregroundStyle(.red)}
        }
    }
}
@main struct ForgeWidgets:WidgetBundle {
    var body:some Widget {ForgeToday();ForgeLive()}
}
