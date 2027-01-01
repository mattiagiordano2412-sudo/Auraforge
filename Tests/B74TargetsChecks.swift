import Foundation

@main struct B74TargetsChecks {
    static func main() throws {
        assert(planNames==["Upper","Push","Pull","Legs"])
        assert(routineTitle("Push")=="Petto, spalle e tricipiti")
        assert(routineTitle("Pull")=="Schiena e bicipiti")
        assert(routineTitle("Legs")=="Gambe")
        assert(routineTitle("Upper")=="Parte superiore")
        assert(routineTitle("Personalizzata")=="Personalizzata")
        let reference=Nutrition(kcal:1850,protein:180,carbs:220,fat:70)
        for kcal in stride(from:1200.0,through:6000.0,by:25) {
            let n=ForgeDailyTargets.rebalanced(calories:kcal,preserving:reference)!
            assert(n.valid && n.kcal==kcal)
            assert(abs(ForgeDailyTargets.macroEnergy(n)-kcal)<=0.5)
            let refEnergy=ForgeDailyTargets.macroEnergy(reference)
            assert(abs(n.protein-reference.protein*kcal/refEnergy)<=0.05+1e-8)
            assert(abs(n.carbs-reference.carbs*kcal/refEnergy)<=0.05+1e-8)
        }
        assert(ForgeDailyTargets.rebalanced(calories:1000,preserving:reference)==nil)
        assert(ForgeDailyTargets.rebalanced(calories:7000,preserving:reference)==nil)
        assert(ForgeDailyTargets.rebalanced(calories:.infinity,preserving:reference)==nil)
        let zero=ForgeDailyTargets.rebalanced(calories:2000,preserving:.zero)!
        assert(abs(ForgeDailyTargets.macroEnergy(zero)-2000)<=0.5)
        let former=Data("{\"focus\":\"Palestra\",\"trainingGoal\":\"Forza\",\"preferredPlan\":\"Push\"}".utf8)
        let decoded=try JSONDecoder().decode(ForgePreferences.self,from:former)
        assert(decoded.preferredPlan=="Push" && decoded.trainingGoal == .strength)
        var new=decoded;new.trainingGoal = .weightLoss;new.preferredPlan="Legs"
        let roundTrip=try JSONDecoder().decode(ForgePreferences.self,from:JSONEncoder().encode(new))
        assert(roundTrip==new)
        print("B74 target/routine checks passed: 193 slider values, stable IDs, migrated preferences.")
    }
}
