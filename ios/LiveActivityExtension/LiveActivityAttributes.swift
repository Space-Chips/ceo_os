// LiveActivityAttributes.swift
//
// Le contrat entre l'app et cette extension.
//
// Le plugin `live_activities` demande, côté app, un
// `Activity<LiveActivitiesAppAttributes>`. ActivityKit apparie une activité à
// son widget par le *nom* de ce type : le type déclaré ici doit donc porter
// exactement ce nom. L'ancien `CeoOsSessionAttributes` ne correspondait à rien
// de ce que l'app demande — c'est pour ça qu'aucune session n'est jamais
// apparue sur l'écran verrouillé.
//
// Le plugin ne met pas non plus les données de session dans le ContentState :
// il recopie chaque entrée du payload Dart dans les UserDefaults de l'App Group
// sous la clé "<uuid de l'activité>_<clé>", et laisse l'état vide.
// `SessionSnapshot` relit ces clés, pour que le widget continue de travailler
// sur une valeur typée.

import Foundation
import ActivityKit

struct LiveActivitiesAppAttributes: ActivityAttributes, Identifiable {
    public typealias LiveDeliveryData = ContentState

    public struct ContentState: Codable, Hashable {}

    var id = UUID()
}

extension LiveActivitiesAppAttributes {
    /// Espace de noms utilisé par le plugin quand il recopie le payload Dart.
    func prefixedKey(_ key: String) -> String { "\(id)_\(key)" }
}

/// Partagé avec Runner. Doit rester synchronisé avec `_appGroupId` dans
/// `lib/core/services/live_activity_service.dart`.
let sessionAppGroupId = "group.com.wakeapp.ceoos.liveactivity"
let sessionSharedDefaults = UserDefaults(suiteName: sessionAppGroupId) ?? .standard

/// Une session Blackout en cours, telle qu'écrite par
/// `LiveActivityService.start()`.
struct SessionSnapshot {
    let title: String
    let startDate: Date
    let endDate: Date

    init(_ attributes: LiveActivitiesAppAttributes) {
        let rawTitle = sessionSharedDefaults
            .string(forKey: attributes.prefixedKey("title")) ?? ""
        title = rawTitle.isEmpty ? "Blackout Mode" : rawTitle

        let startMs = sessionSharedDefaults.double(forKey: attributes.prefixedKey("startAtMs"))
        let endMs = sessionSharedDefaults.double(forKey: attributes.prefixedKey("endAtMs"))
        let start = startMs > 0 ? Date(timeIntervalSince1970: startMs / 1000) : Date()
        startDate = start
        endDate = endMs > 0 ? Date(timeIntervalSince1970: endMs / 1000) : start
    }

    /// `Text(timerInterval:)` exige une plage non inversée : si la fin est déjà
    /// passée (activité qui traîne après la session), la borner sur maintenant
    /// évite un crash du widget.
    var countdownRange: ClosedRange<Date> {
        let now = Date()
        return now...max(endDate, now)
    }

    /// Même précaution pour la barre de progression, qui doit en plus rester
    /// non vide sinon SwiftUI la rend figée.
    var progressRange: ClosedRange<Date> {
        startDate...max(endDate, startDate.addingTimeInterval(1))
    }
}
