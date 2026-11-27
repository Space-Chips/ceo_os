import DeviceActivity
import Foundation
import FamilyControls
import ManagedSettings
import UserNotifications

/// Classic daily-limit and pause enforcement.
///
/// The host app schedules, per blocked entry, a `DeviceActivityEvent` whose
/// threshold is that entry's daily minute limit (see AppDelegate
/// `startClassicDailyLimitMonitoring`). When usage reaches the threshold iOS
/// runs `eventDidReachThreshold` here — and this callback must actually apply
/// the shield. It was previously empty, so classic daily limits never blocked
/// anything.
///
/// We mirror the host's shared storage EXACTLY (same app group + keys + entry
/// shape + selection decoding), so the two stay consistent: we persist the
/// triggered id and apply the shield immediately (the app may not be running);
/// the host's `applyEffectiveShield()` also unions triggered entries, so it
/// re-asserts the full shield on its next sync.
///
/// Pauses are scheduled by the host as `classic_rest_activity_*`. Their shield
/// lives in its own store (see AppDelegate `applyPauseShield`), so starting and
/// lifting it here never rebuilds the classic rules, the daily limits or Blackout.
final class FocusActivityMonitorExtension: DeviceActivityMonitor {
    private let store = ManagedSettingsStore()
    private let appGroupId = "group.com.wakeapp.ceoos"
    private let eventPrefix = "classic_daily_limit_event_"
    private let warnPrefix = "classic_daily_limit_warn_"
    private let activityPrefix = "classic_daily_limit_activity_"
    private let entriesKey = "classic_daily_limit_entries_v1"
    private let triggeredIdsKey = "classic_daily_limit_triggered_ids_v1"
    private let consumedKey = "classic_daily_limit_consumed_v1"
    private let copyKey = "classic_daily_limit_copy_v1"
    /// Mirrors AppDelegate: Blackout's restrictions live in this named store, so
    /// clearing it lifts Blackout and leaves the classic shield untouched.
    private let ceoBlackoutStoreName = "ceo_blackout"
    private let ceoBlackoutActivityName = "ceo_blackout_activity"
    private let ceoEnabledKey = "ceo_shield_enabled_v1"
    private let ceoBlackoutEndedAtKey = "ceo_blackout_ended_at_v1"
    /// Mirror AppDelegate's names for the pause. The two targets share no Swift
    /// file, so each name is written once here and once in AppDelegate.
    private let pauseStoreName = "classic_pause"
    private let pauseActivityPrefix = "classic_rest_activity_"
    private let pausePayloadsKey = "classic_pause_selection_payloads_v1"
    private let pauseDomainsKey = "classic_pause_website_domains_v1"
    private let pausePeriodsKey = "classic_rest_periods_v1"
    private let pauseEnabledKey = "classic_pause_enabled_v1"

    private struct ClassicDailyLimitEntry: Codable {
        let id: String
        let selector: String
        let kind: String
        let limitMinutes: Int
        /// App name or domain, shown in the limit notifications. Optional so
        /// entries persisted before this field still decode.
        let label: String?
    }

    /// Usage reached the daily limit for one entry → block it now.
    override func eventDidReachThreshold(
        _ event: DeviceActivityEvent.Name,
        activity: DeviceActivityName
    ) {
        super.eventDidReachThreshold(event, activity: activity)
        NSLog("🟠CLASSICLIMIT ext threshold FIRED event=%@ activity=%@", event.rawValue, activity.rawValue)
        sharedDefaults()?.set(
            "event=\(event.rawValue) at=\(Date())",
            forKey: "classic_limit_debug_last_event"
        )

        let raw = event.rawValue

        // The last-minutes warning: say how long is left and stop there. No
        // shield — that is the job of the full-limit event below.
        if raw.hasPrefix(warnPrefix) {
            let entryId = String(raw.dropFirst(warnPrefix.count))
            guard !entryId.isEmpty,
                  !loadTriggeredIds().contains(entryId),
                  let entry = loadEntries().first(where: { $0.id == entryId })
            else { return }
            // Read, never recomputed. The app decided where to put the threshold
            // and wrote the lead time here; deriving it a second time from the
            // limit is how the notification ends up announcing a number that
            // does not match the moment it fired.
            let stored = sharedDefaults()?.integer(forKey: "classic_daily_limit_warn_lead_minutes") ?? 0
            let remaining = stored > 0
                ? stored
                : max(1, entry.limitMinutes - (entry.limitMinutes * 4 / 5))
            postNotification(
                id: "limit-warn-\(entryId)",
                titleTemplate: copy("warnTitle", "{label}"),
                bodyTemplate: copy("warnBody", "{minutes} minutes left today."),
                label: entry.label ?? copy("fallbackLabel", "This app"),
                minutes: remaining
            )
            return
        }

        guard raw.hasPrefix(eventPrefix) else {
            NSLog("🟠CLASSICLIMIT ext ignored (unexpected prefix)")
            return
        }
        let entryId = String(raw.dropFirst(eventPrefix.count))
        guard !entryId.isEmpty else { return }

        // Persist as triggered so the host keeps it blocked on its next sync.
        var triggered = loadTriggeredIds()
        triggered.insert(entryId)
        saveTriggeredIds(triggered)

        // Apply the shield immediately — the host app may be backgrounded/killed.
        guard let entry = loadEntries().first(where: { $0.id == entryId }),
              let selection = decodeSelection(entry.selector) else {
            NSLog("🟠CLASSICLIMIT ext FAILED load/decode id=%@ entries=%d", entryId, loadEntries().count)
            return
        }

        // Lock in the full daily allowance as consumed today, so that if the user
        // later changes the limit the host recomputes remaining = newLimit − limit
        // instead of granting a fresh full budget.
        var consumed = loadConsumed()
        consumed[entryId] = entry.limitMinutes
        saveConsumed(consumed)

        let beforeCount = store.shield.applications?.count ?? 0
        addToShield(selection)
        let afterCount = store.shield.applications?.count ?? 0
        NSLog(
            "🟠CLASSICLIMIT ext shield APPLIED id=%@ before=%d after=%d web=%d",
            entryId,
            beforeCount,
            afterCount,
            selection.webDomainTokens.count
        )
        sharedDefaults()?.set(
            "FIRED id=\(entryId) before=\(beforeCount) after=\(afterCount) at=\(Date())",
            forKey: "classic_limit_debug_last_fire"
        )

        postNotification(
            id: "limit-reached-\(entryId)",
            titleTemplate: copy("reachedTitle", "Limit reached"),
            bodyTemplate: copy("reachedBody", "{label} is blocked until tomorrow."),
            label: entry.label ?? copy("fallbackLabel", "This app"),
            minutes: 0
        )
    }

    // MARK: - Notifications

    /// Copy is translated by the host app and mirrored into the app group, since
    /// an extension has no access to the app's translation table. The English
    /// fallbacks only apply before the host has ever synced.
    private func copy(_ key: String, _ fallback: String) -> String {
        guard let table = sharedDefaults()?.dictionary(forKey: copyKey) as? [String: String],
              let value = table[key], !value.isEmpty
        else { return fallback }
        return value
    }

    /// Limit notifications are the product doing its job, so they are
    /// time-sensitive and deliberately ignore quiet hours and the daily cap.
    private func postNotification(
        id: String,
        titleTemplate: String,
        bodyTemplate: String,
        label: String,
        minutes: Int
    ) {
        func fill(_ template: String) -> String {
            template
                .replacingOccurrences(of: "{label}", with: label)
                .replacingOccurrences(of: "{minutes}", with: "\(minutes)")
        }

        let content = UNMutableNotificationContent()
        content.title = fill(titleTemplate)
        content.body = fill(bodyTemplate)
        content.sound = .default
        content.threadIdentifier = "blocking"
        if #available(iOS 15.0, *) {
            content.interruptionLevel = .timeSensitive
        }
        // Matches the payload the Dart NotificationRouter decodes.
        content.userInfo = ["payload": #"{"route":"/screen-time-manager/blocking"}"#]

        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: id, content: content, trigger: nil)
        ) { error in
            if let error {
                NSLog("🟠CLASSICLIMIT ext notification FAILED %@", String(describing: error))
            }
        }
    }

    /// A new day's interval started for this entry → reset its daily limit:
    /// clear the "reached" flag and lift the shield tokens it uniquely
    /// contributed, so the app is usable again until today's limit is hit.
    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        NSLog("🟠CLASSICLIMIT ext intervalDidStart activity=%@", activity.rawValue)

        let raw = activity.rawValue
        if raw.hasPrefix(pauseActivityPrefix) {
            syncPauseShield()
            return
        }
        guard raw.hasPrefix(activityPrefix) else { return }
        let entryId = String(raw.dropFirst(activityPrefix.count))
        guard !entryId.isEmpty else { return }

        // Midnight reset for this entry: clear today's consumed minutes so the
        // full daily allowance is available again (independent of the shield state).
        var consumed = loadConsumed()
        if consumed.removeValue(forKey: entryId) != nil {
            saveConsumed(consumed)
        }

        var triggered = loadTriggeredIds()
        // If it wasn't triggered (e.g. monitoring just started mid-day), nothing
        // to reset.
        guard triggered.remove(entryId) != nil else { return }
        saveTriggeredIds(triggered)

        let entries = loadEntries()
        guard let entry = entries.first(where: { $0.id == entryId }),
              let selection = decodeSelection(entry.selector) else { return }

        // Only lift tokens that no OTHER still-triggered entry also needs, so we
        // don't unblock something another active daily limit is still shielding.
        var stillBlockedApps = Set<ApplicationToken>()
        var stillBlockedWeb = Set<WebDomainToken>()
        for other in entries where other.id != entryId && triggered.contains(other.id) {
            if let otherSelection = decodeSelection(other.selector) {
                stillBlockedApps.formUnion(otherSelection.applicationTokens)
                stillBlockedWeb.formUnion(otherSelection.webDomainTokens)
            }
        }
        removeFromShield(
            apps: selection.applicationTokens.subtracting(stillBlockedApps),
            web: selection.webDomainTokens.subtracting(stillBlockedWeb)
        )
    }

    /// The Blackout schedule ran out: lift Blackout even if the app is never
    /// reopened. If the app already ended the session (early exit), the flag is
    /// down and there is nothing left to lift.
    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        if activity.rawValue.hasPrefix(pauseActivityPrefix) {
            syncPauseShield()
            return
        }
        guard activity.rawValue == ceoBlackoutActivityName else { return }
        guard sharedDefaults()?.bool(forKey: ceoEnabledKey) == true else { return }

        ManagedSettingsStore(named: ManagedSettingsStore.Name(ceoBlackoutStoreName)).clearAllSettings()
        // While Blackout ran, the classic category rule was narrowed to exempt
        // Phone, Messages and Calendar. Drop that exemption now so the classic rule
        // covers them again. Apps picked one by one and exempted then are not put
        // back here: the app recomposes the whole shield the next time it opens.
        if case .specific(let categories, _)? = store.shield.applicationCategories {
            store.shield.applicationCategories = .specific(categories)
        }
        sharedDefaults()?.set(false, forKey: ceoEnabledKey)
        sharedDefaults()?.set(Date().timeIntervalSince1970, forKey: ceoBlackoutEndedAtKey)
        // A pause that started during the Blackout was held back by it; it applies
        // now if it is still running.
        syncPauseShield()
        NSLog("CEOBLACKOUT ext lifted activity=%@", activity.rawValue)
    }

    // MARK: - Pause

    /// The pause shield, decided exactly as AppDelegate `applyPauseShield` decides
    /// it, from the same stored values: whichever side ran last leaves the same
    /// shield. Held back during Blackout, which already blocks what a pause would.
    private func syncPauseShield(now: Date = Date()) {
        let defaults = sharedDefaults()
        let pauseStore = ManagedSettingsStore(named: ManagedSettingsStore.Name(pauseStoreName))
        let payloads = defaults?.stringArray(forKey: pausePayloadsKey) ?? []
        let domains = defaults?.stringArray(forKey: pauseDomainsKey) ?? []
        let blackoutOn = defaults?.bool(forKey: ceoEnabledKey) == true
        let inForce = !blackoutOn && !payloads.isEmpty && pauseInForce(at: now)
        defaults?.set(inForce, forKey: pauseEnabledKey)
        guard inForce else {
            pauseStore.clearAllSettings()
            return
        }

        var merged = FamilyActivitySelection()
        for payload in payloads {
            guard let selection = decodeSelection(payload) else { continue }
            merged.applicationTokens.formUnion(selection.applicationTokens)
            merged.categoryTokens.formUnion(selection.categoryTokens)
            merged.webDomainTokens.formUnion(selection.webDomainTokens)
        }
        let webTokens = merged.webDomainTokens.union(webDomainTokens(for: domains))
        pauseStore.shield.applications = merged.applicationTokens.isEmpty ? nil : merged.applicationTokens
        pauseStore.shield.applicationCategories = merged.categoryTokens.isEmpty
            ? nil
            : ShieldSettings.ActivityCategoryPolicy.specific(merged.categoryTokens, except: Set<ApplicationToken>())
        pauseStore.shield.webDomains = webTokens.isEmpty ? nil : webTokens
        if #available(iOS 16.0, *) {
            var filtered = webDomains(fromTokens: merged.webDomainTokens)
            filtered.formUnion(webDomains(for: domains))
            if filtered.isEmpty {
                pauseStore.webContent.blockedByFilter = nil
            } else {
                pauseStore.webContent.blockedByFilter = .specific(filtered)
            }
        }
    }

    /// Whole minutes, as DeviceActivity counts them: a pause is in force from the
    /// minute its schedule starts to the minute it ends. Judging by the same minutes
    /// keeps the shield and the schedule in agreement at the boundary, where the
    /// start and end callbacks of two neighbouring pauses can arrive in either order.
    private func pauseInForce(at now: Date) -> Bool {
        let nowMinute = Int64(now.timeIntervalSince1970) / 60
        return loadPausePeriods().contains { period in
            period.startMillis / 60_000 <= nowMinute && nowMinute < period.endMillis / 60_000
        }
    }

    /// Domains are already normalized by the host when it stores them.
    private func domainCandidates(for domain: String) -> [String] {
        [domain, "www.\(domain)", "m.\(domain)"]
    }

    private func webDomainTokens(for domains: [String]) -> Set<WebDomainToken> {
        var tokens = Set<WebDomainToken>()
        for domain in domains {
            for candidate in domainCandidates(for: domain) {
                if let token = WebDomain(domain: candidate).token {
                    tokens.insert(token)
                    break
                }
            }
        }
        return tokens
    }

    private func webDomains(for domains: [String]) -> Set<WebDomain> {
        var resolved = Set<WebDomain>()
        for domain in domains {
            for candidate in domainCandidates(for: domain) {
                resolved.insert(WebDomain(domain: candidate))
            }
        }
        return resolved
    }

    private func webDomains(fromTokens tokens: Set<WebDomainToken>) -> Set<WebDomain> {
        Set(tokens.map { WebDomain(token: $0) })
    }

    // MARK: - Shield

    private func addToShield(_ selection: FamilyActivitySelection) {
        if !selection.applicationTokens.isEmpty {
            var apps = store.shield.applications ?? Set<ApplicationToken>()
            apps.formUnion(selection.applicationTokens)
            store.shield.applications = apps.isEmpty ? nil : apps
        }
        if !selection.webDomainTokens.isEmpty {
            var web = store.shield.webDomains ?? Set<WebDomainToken>()
            web.formUnion(selection.webDomainTokens)
            store.shield.webDomains = web.isEmpty ? nil : web
        }
    }

    private func removeFromShield(apps: Set<ApplicationToken>, web: Set<WebDomainToken>) {
        if !apps.isEmpty, var current = store.shield.applications {
            current.subtract(apps)
            store.shield.applications = current.isEmpty ? nil : current
        }
        if !web.isEmpty, var current = store.shield.webDomains {
            current.subtract(web)
            store.shield.webDomains = current.isEmpty ? nil : current
        }
    }

    // MARK: - Shared storage (mirrors AppDelegate)

    private func sharedDefaults() -> UserDefaults? { UserDefaults(suiteName: appGroupId) }

    private func loadEntries() -> [ClassicDailyLimitEntry] {
        guard let data = sharedDefaults()?.data(forKey: entriesKey),
              let entries = try? JSONDecoder().decode([ClassicDailyLimitEntry].self, from: data)
        else { return [] }
        return entries
    }

    /// The host's pause schedule, as it stores it (`PlannedClassicRest`).
    private struct PausePeriod: Codable {
        let startMillis: Int64
        let endMillis: Int64
    }

    private func loadPausePeriods() -> [PausePeriod] {
        guard let data = sharedDefaults()?.data(forKey: pausePeriodsKey),
              let periods = try? JSONDecoder().decode([PausePeriod].self, from: data)
        else { return [] }
        return periods
    }

    private func loadTriggeredIds() -> Set<String> {
        Set(sharedDefaults()?.stringArray(forKey: triggeredIdsKey) ?? [])
    }

    private func saveTriggeredIds(_ ids: Set<String>) {
        sharedDefaults()?.set(Array(ids), forKey: triggeredIdsKey)
    }

    /// Minutes consumed TODAY per entry id (mirrors the host). Written to the
    /// entry's full limit when its threshold fires, cleared at midnight.
    private func loadConsumed() -> [String: Int] {
        guard let raw = sharedDefaults()?.dictionary(forKey: consumedKey) else { return [:] }
        var out: [String: Int] = [:]
        for (key, value) in raw { if let minutes = value as? Int { out[key] = minutes } }
        return out
    }

    private func saveConsumed(_ map: [String: Int]) {
        sharedDefaults()?.set(map, forKey: consumedKey)
    }

    /// Same decoding as AppDelegate `decodeFamilyActivitySelectionPayload`:
    /// UTF-8 JSON first, then legacy URL-safe base64.
    private func decodeSelection(_ payload: String) -> FamilyActivitySelection? {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let utf8 = trimmed.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(FamilyActivitySelection.self, from: utf8) {
            return decoded
        }

        var base64 = trimmed
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder > 0 { base64 += String(repeating: "=", count: 4 - remainder) }
        if let data = Data(base64Encoded: base64, options: .ignoreUnknownCharacters),
           let decoded = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) {
            return decoded
        }
        return nil
    }
}
