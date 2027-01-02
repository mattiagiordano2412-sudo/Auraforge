import SwiftUI
import UIKit
import Foundation
import UniformTypeIdentifiers

@MainActor final class ForgeStore: ObservableObject {
    @Published private(set) var data = ForgeState()
    @Published private(set) var runtime = ForgeRuntimePolicy.baseline
    @Published private(set) var runtimeMedia: [String:Data] = [:]
    @Published private(set) var runtimeVideos: [String:Data] = [:]
    @Published private(set) var runtimeFeatures: [ForgeFeaturePage] = []
    func reloadUpdate() {
        let installed = forgeInstalledUpdate(refresh: true)
        runtime = installed?.policy ?? .baseline
        runtimeFeatures = installed?.features?.pages ?? []
        runtimeVideos = Dictionary(uniqueKeysWithValues: (installed?.videos ?? []).map { ($0.asset, $0.mp4) })
        runtimeMedia = Dictionary(uniqueKeysWithValues: (installed?.media ?? []).map { ($0.asset, $0.gif) })
    }
    @Published var error: String? = nil
    @Published private(set) var canWrite = true
    private let folder:URL = {
        let base=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        #if DEBUG
        if ProcessInfo.processInfo.environment["FORGE_UI_TEST"]=="1" {return base.appendingPathComponent("AuraForge-UITest-"+UUID().uuidString,isDirectory:true)}
        #endif
        return base.appendingPathComponent("AuraForge",isDirectory:true)
    }()
    lazy var sync=ForgeSyncController(folder:folder)
    private var archive:ForgeArchive { .init(folder:folder) }
    init() {
        reloadUpdate()
        do {data=try archive.load();RestNotifications.sync(end:data.draft?.restEndsAt);if FileManager.default.fileExists(atPath:archive.current.path){sync.recordSaved(data)}}
        catch {canWrite=false;self.error=ForgeError.archive.localizedDescription}
    }
    private func write(_ value:ForgeState)throws {try archive.save(value)}
    @discardableResult func change(_ update:(inout ForgeState)->Void)->Bool {
        guard canWrite else {error=ForgeError.archive.localizedDescription;return false}
        var next=data;update(&next)
        do {let oldRest=data.draft?.restEndsAt;try write(next);sync.recordSaved(next);if oldRest != next.draft?.restEndsAt{RestNotifications.sync(end:next.draft?.restEndsAt)};withAnimation(UIAccessibility.isReduceMotionEnabled ? nil:.easeOut(duration:0.24)){data=next};return true}
        catch {self.error=error.localizedDescription;return false}
    }
    @discardableResult func restore(_ value:ForgeState)->Bool {
        do {if canWrite{try sync.preserveBeforeRestore(data)}else{let original=FileManager.default.fileExists(atPath:archive.current.path) ? archive.current:archive.legacy;try sync.preserveUnreadableArchive(original)};try write(value);sync.recordSaved(value);RestNotifications.sync(end:value.draft?.restEndsAt);data=value;canWrite=true;return true} catch {self.error=error.localizedDescription;return false}
    }
    func save(_ meal:Meal)->Bool {change{d in if let i=d.meals.firstIndex(where:{$0.id==meal.id}){d.meals[i]=meal}else{d.meals.append(meal)}} }
    func save(_ money:Money)->Bool {change{d in if let i=d.money.firstIndex(where:{$0.id==money.id}){d.money[i]=money}else{d.money.append(money)}} }
    func save(_ goal:Goal)->Bool {change{d in if let i=d.ideas.firstIndex(where:{$0.id==goal.id}){d.ideas[i]=goal}else{d.ideas.append(goal)}} }
    func save(_ weight:Weight)->Bool {change{d in if let i=d.weights.firstIndex(where:{$0.id==weight.id}){d.weights[i]=weight}else{d.weights.append(weight)}} }
    func save(_ plan:CustomPlan)->Bool {
        guard !(data.customPlans ?? []).contains(where:{$0.id != plan.id && $0.name.caseInsensitiveCompare(plan.name) == .orderedSame}) else{error="Nome scheda già usato.";return false}
        return change {d in var rows=d.customPlans ?? [];if let i=rows.firstIndex(where:{$0.id==plan.id}){rows[i]=plan}else{rows.append(plan)};d.customPlans=rows}
    }
    func start(_ routine:String,estimate:WorkoutProposal?=nil)->Bool {
        guard data.draft==nil else{return true}
        var w=Workout(routine:routine); w.started=Date().timeIntervalSince1970*1000;w.estimated=estimate != nil;w.goalSets=estimate?.sets ?? 0;w.goalReps=estimate?.reps ?? 0
        w.exerciseSnapshot=estimate.map{defaultExercises(routine,sets:$0.sets,reps:$0.reps)} ?? data.planExercises(routine)
        w.selectedExerciseID=w.exercises.first?.id;guard !w.exercises.isEmpty else{error=ForgeError.invalid.localizedDescription;return false};return change{$0.draft=w}
    }
    func selectExercise(_ id:String){guard data.draft?.exercises.contains(where:{$0.id==id})==true,data.draft?.selectedExerciseID != id else{return};change{$0.draft?.selectedExerciseID=id}}
    func substituteExercise(_ id:String,with alternative:PlannedExercise)->Bool {
        guard let updated=data.draft?.substituting(id,with:alternative) else{error=ForgeError.invalid.localizedDescription;return false}
        return change{$0.draft=updated}
    }
    func logSet(_ set:TrainingSet,rest:Int)->Bool {guard data.draft != nil,(15...600).contains(rest) else{return false};return change{$0.draft?.sets.append(set);$0.draft?.restEndsAt=Date().timeIntervalSince1970+Double(rest)}}
    func extendRest(){guard let current=data.draft?.restEndsAt else{return};change{$0.draft?.restEndsAt=min(Date().timeIntervalSince1970+600,max(Date().timeIntervalSince1970,current)+Double(runtime.restExtension))}}
    func clearRest(){change{$0.draft?.restEndsAt=nil}}
    func finish()->Bool {
        guard var w=data.draft,!w.sets.isEmpty else {return false};w.restEndsAt=nil;w.minutes=max(1,((Date().timeIntervalSince1970*1000-(w.started ?? Date().timeIntervalSince1970*1000))/60000).rounded());return change{$0.workouts.append(w);$0.draft=nil}
    }
}
struct ForgeBackup:FileDocument {
    static var readableContentTypes:[UTType]{[.json]}
    var data:Data
    init(_ data:Data){self.data=data}
    init(configuration:ReadConfiguration)throws{guard let bytes=configuration.file.regularFileContents else{throw ForgeError.invalid};self.data=bytes}
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper{.init(regularFileWithContents:data)}
}
