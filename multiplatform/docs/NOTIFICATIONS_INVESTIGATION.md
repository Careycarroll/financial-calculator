# Local OS Notifications Investigation (`#302`)

This document records the platform trade-offs evaluated before deciding whether to add native local OS notifications alongside the foreground opt-in `AlertsDigestCard` on `HomeStudiosScreen`.

## Current Shipped Approach (Zero New Plugins)
- Opt-in **Proactive Alerts Digest** (`AlertsDigestCard` + `AlertsDigestService`) evaluates:
  1. Active `PortfolioDriftMonitor` breaches when `WorkspaceContext.basePortfolioId` matches a saved portfolio.
  2. Due/overdue thesis reviews from `HypothesisStore.instance.dueForReview()`.
- User controls (`alertsDigestEnabled`, `alertsDigestSnoozedUntil`) persist in `WorkspaceContext` and are included in `WorkspaceBackupService` JSON exports.
- Zero background timers, zero battery drain, zero new native permissions or pub dependencies.

## Option A — macOS (`UNUserNotificationCenter`)
- **Plugin option:** `flutter_local_notifications` (macOS + Android) or a small `MethodChannel` inside `macos/Runner/AppDelegate.swift` calling `UNUserNotificationCenter`.
- **Sandbox constraints:** Both `DebugProfile.entitlements` and `Release.entitlements` have `com.apple.security.app-sandbox = true`. Local notifications work inside the App Sandbox, but require explicit user permission (`requestAuthorization`).
- **Scheduling model:** Best triggered via `UNCalendarNotificationTrigger` (e.g., once daily/weekly digest at a user-chosen hour) or queued on app exit after computing upcoming `approximateDueDate` values. Cannot evaluate live Market DB drift while the app is closed without a helper daemon or launchd agent.
- **Recommendation:** If requested later, schedule only **deterministic future hypothesis review dates** via a lightweight Swift `MethodChannel` (avoiding heavy plugin upgrades), and keep drift checks on app launch/focus.

## Option B — Android (`NotificationManager` / `WorkManager`)
- **Permissions:** Android 13+ (API 33) requires runtime `POST_NOTIFICATIONS` permission; exact alarms (`SCHEDULE_EXACT_ALARM`) are restricted and unnecessary for daily research digests.
- **Battery impact:** Use `WorkManager` periodic work (12–24h flex window, `NetworkType.NOT_REQUIRED`) or `flutter_local_notifications` inexact scheduling. Never poll market prices in the background.
- **Web:** Browser `Notification` API only fires while a tab/service worker is active and requires HTTPS + explicit user grant; leave disabled on Web in favor of the Home digest card.

## Decision
Ship the opt-in foreground digest card first. Defer `flutter_local_notifications` and native notification channels until users explicitly ask for OS-level alerts outside the app window.
