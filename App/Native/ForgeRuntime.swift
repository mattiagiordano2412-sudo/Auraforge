import Foundation
import ImageIO
import CoreFoundation

// A versioned, bounded native UI and workflow description. No downloaded
// executable code, arbitrary destinations, scripts, or access to personal data.
enum ForgeHomeBlock: String, Codable, CaseIterable, Hashable {
    case energy, actions, training, balance
}
enum ForgeMealBlock: String, Codable, CaseIterable, Hashable { case day, nutrition, actions, recipe, history }
enum ForgeMoneyBlock: String, Codable, CaseIterable, Hashable { case business, month, balance, add, expenses, goals, history }
enum ForgeNavTab: String, Codable, CaseIterable, Hashable { case today, money, gym, meals, profile }
enum ForgeRecipeStyle: String, Codable, Equatable { case balanced, quick, simple }
struct ForgeRuntimePolicy: Codable, Equatable {
    var homeOrder: [ForgeHomeBlock] = [.energy, .actions, .training, .balance]
    var mealOrder: [ForgeMealBlock] = [.day, .nutrition, .actions, .recipe, .history]
    var moneyOrder: [ForgeMoneyBlock] = [.business, .month, .balance, .add, .expenses, .goals, .history]
    var navOrder: [ForgeNavTab] = [.today, .money, .gym, .meals, .profile]
    var headerSize: Double = 31
    var headingSize: Double = 38
    var calorieSize: Double = 38
    var ringSize: Double = 46
    var spacing: Double = 13
    var homeSpacing: Double = 17
    var cardRadius: Double = 20
    var cardPadding: Double = 16
    var buttonHeight: Double = 52
    var workoutTitleSize: Double = 29
    var demoHeight: Double = 150
    var showPreviousSet: Bool = true
    var autoAdvance: Bool = false
    var weightStep: Double = 2.5
    var restExtension: Int = 15
    var recipeServings: Int = 2
    var recipeStyle: ForgeRecipeStyle = .balanced
    var photoAction: String = "Scatta pasto"
    var addAction: String = "Aggiungi"
    var techniqueAction: String = "Tecnica"
    var alternativeAction: String = "Macchina occupata?"
    var recipeAction: String = "Genera ricetta"
    static let baseline = Self()
    var valid: Bool {
        guard homeOrder.count == ForgeHomeBlock.allCases.count,
              Set(homeOrder) == Set(ForgeHomeBlock.allCases),
              mealOrder.count == ForgeMealBlock.allCases.count, Set(mealOrder) == Set(ForgeMealBlock.allCases),
              moneyOrder.count == ForgeMoneyBlock.allCases.count, Set(moneyOrder) == Set(ForgeMoneyBlock.allCases),
              navOrder.count == ForgeNavTab.allCases.count, Set(navOrder) == Set(ForgeNavTab.allCases) else { return false }
        let limits: [(Double, ClosedRange<Double>)] = [
            (headerSize, 25...40), (headingSize, 28...44), (calorieSize, 30...48),
            (ringSize, 36...56), (spacing, 8...22), (homeSpacing, 10...24),
            (cardRadius, 10...28), (cardPadding, 12...22), (buttonHeight, 48...64),
            (workoutTitleSize, 24...36), (demoHeight, 120...240)
        ]
        return limits.allSatisfy { $0.0.isFinite && $0.1.contains($0.0) }
            && [0.5, 1, 1.25, 2, 2.5, 5].contains(weightStep)
            && (5...60).contains(restExtension) && (1...8).contains(recipeServings)
            && [photoAction, addAction, techniqueAction, alternativeAction, recipeAction].allSatisfy(Self.validLabel)
    }
    static func validLabel(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 32 && s == s.trimmingCharacters(in: .whitespacesAndNewlines)
            && s.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
            && !s.lowercased().contains("gsk_") && !s.contains("://")
    }
}

// Replacement exercise images are data, not code. Validate dimensions, frame
// count and decoded pixel budget before committing the package.
struct ForgeExerciseMedia: Codable {
    let asset: String
    let gif: Data
    var valid: Bool {
        guard catalogue.contains(where: { $0.asset == asset }),
              gif.count <= 2_000_000, gif.count > 6,
              gif.prefix(6) == Data("GIF89a".utf8) || gif.prefix(6) == Data("GIF87a".utf8),
              let src = CGImageSourceCreateWithData(gif as CFData, nil) else { return false }
        let count = CGImageSourceGetCount(src)
        guard (1...100).contains(count) else { return false }
        var pixels = 0
        for index in 0..<count {
            guard let props = CGImageSourceCopyPropertiesAtIndex(src, index, nil) as? [CFString: Any],
                  let w = props[kCGImagePropertyPixelWidth] as? Int,
                  let h = props[kCGImagePropertyPixelHeight] as? Int,
                  (1...768).contains(w), (1...768).contains(h) else { return false }
            pixels += w * h
            guard pixels <= 24_000_000 else { return false }
            if index == 0 || index == count-1 {
                guard CGImageSourceCreateImageAtIndex(src, index, nil) != nil else { return false }
            }
        }
        return true
    }
}
#if os(iOS)
import SwiftUI
private struct ForgePolicyKey: EnvironmentKey {
    static let defaultValue = ForgeRuntimePolicy.baseline
}
private struct ForgeMediaKey: EnvironmentKey {
    static let defaultValue: [String: Data] = [:]
}
extension EnvironmentValues {
    var forgeRuntime: ForgeRuntimePolicy {
        get { self[ForgePolicyKey.self] }
        set { self[ForgePolicyKey.self] = newValue }
    }
    var forgeMedia: [String: Data] {
        get { self[ForgeMediaKey.self] }
        set { self[ForgeMediaKey.self] = newValue }
    }
}
#endif
