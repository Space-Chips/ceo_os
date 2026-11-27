// CeoOsSessionLiveActivity.swift
//
// Widget SwiftUI rendu sur l'écran verrouillé, en bannière et dans la Dynamic
// Island tant qu'une session Blackout tourne. Comme Spotify pendant une
// lecture : le téléphone verrouillé montre qu'il se passe quelque chose.
//
// La session est lue depuis l'App Group (voir `SessionSnapshot`), pas depuis le
// ContentState — le plugin laisse ce dernier vide. Le compte à rebours utilise
// `Text(timerInterval:)`, qui égrène les secondes sur l'appareil : aucune mise
// à jour poussée n'est nécessaire, et donc aucun APNs.

import ActivityKit
import WidgetKit
import SwiftUI

/// Orange primaire de l'app.
private let sessionAccent = Color(red: 1.0, green: 0.62, blue: 0.04)
private let sessionIcon = "moon.fill"

@available(iOS 16.1, *)
struct CeoOsSessionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveActivitiesAppAttributes.self) { context in
            let session = SessionSnapshot(context.attributes)
            // ── Écran verrouillé / bannière ──
            LockScreenView(session: session)
                .activityBackgroundTint(Color.black.opacity(0.85))
                .activitySystemActionForegroundColor(Color.white)
        } dynamicIsland: { context in
            let session = SessionSnapshot(context.attributes)
            // ── Dynamic Island ──
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: sessionIcon)
                            .foregroundColor(sessionAccent)
                        Text(session.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: session.countdownRange, countsDown: true)
                        .font(.title3.monospacedDigit().weight(.semibold))
                        .foregroundColor(sessionAccent)
                        .frame(maxWidth: 90)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressView(timerInterval: session.progressRange, countsDown: false)
                        .tint(sessionAccent)
                        .padding(.top, 2)
                }
            } compactLeading: {
                Image(systemName: sessionIcon)
                    .foregroundColor(sessionAccent)
            } compactTrailing: {
                Text(timerInterval: session.countdownRange, countsDown: true)
                    .font(.caption.monospacedDigit())
                    .frame(maxWidth: 50)
                    .foregroundColor(sessionAccent)
            } minimal: {
                Image(systemName: sessionIcon)
                    .foregroundColor(sessionAccent)
            }
            .keylineTint(sessionAccent)
        }
    }
}

@available(iOS 16.1, *)
private struct LockScreenView: View {
    let session: SessionSnapshot

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(sessionAccent.opacity(0.18))
                    .frame(width: 52, height: 52)
                Image(systemName: sessionIcon)
                    .font(.title3.weight(.semibold))
                    .foregroundColor(sessionAccent)
            }

            VStack(alignment: .leading, spacing: 4) {
                // Le nom de l'app en surtitre, le nom de la session en dessous :
                // même lecture qu'un lecteur de musique sur l'écran verrouillé.
                Text("WAKEAPP")
                    .font(.caption2.weight(.bold))
                    .tracking(1.2)
                    .foregroundColor(Color.white.opacity(0.6))
                Text(session.title)
                    .font(.headline.weight(.semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                ProgressView(
                    timerInterval: session.progressRange,
                    countsDown: false,
                    label: { EmptyView() },
                    currentValueLabel: { EmptyView() }
                )
                .tint(sessionAccent)
            }

            Spacer(minLength: 0)

            Text(timerInterval: session.countdownRange, countsDown: true)
                .font(.title2.monospacedDigit().weight(.semibold))
                .foregroundColor(sessionAccent)
                .frame(minWidth: 78, alignment: .trailing)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }
}
