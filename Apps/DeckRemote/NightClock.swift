import SwiftUI
import UIKit

/// Night clock (Dashboard item 5): between 22:00 and 07:00, after 2 minutes without a touch, the
/// deck gives way to a dim clock like the Lock Screen / StandBy night view. A tap wakes the
/// deck and is not passed to the key below. Display only, nothing is sent to the Mac (K1).
/// The Mac still changes pages under it (protocol.md 7.3); a Claude prompt card hides it.
struct NightClockOverlay: View {
    /// False hides the clock (a prompt card is shown, or no pairing yet).
    let allowed: Bool
    @Binding var lastTouch: Date

    static let idleSeconds: TimeInterval = 120
    static let nightStartHour = 22
    static let nightEndHour = 7

    var body: some View {
        // A fixed start: `.now` would move the schedule on every redraw of the deck.
        TimelineView(.periodic(from: .distantPast, by: 15)) { context in
            if allowed, Self.isNight(context.date), context.date.timeIntervalSince(lastTouch) >= Self.idleSeconds {
                clock(context.date)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.6), value: lastTouch)
    }

    static func isNight(_ date: Date) -> Bool {
        let hour = Calendar.current.component(.hour, from: date)
        return hour >= nightStartHour || hour < nightEndHour
    }

    private func clock(_ date: Date) -> some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                Text(date, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.title2.weight(.semibold))
                Text(date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                    .font(.system(size: 168, weight: .semibold))
                    .monospacedDigit()
            }
            // Night: dim red-tinted like StandBy's night mode, so the room stays dark.
            .foregroundStyle(Color(red: 1, green: 0.27, blue: 0.23).opacity(0.75))
            // Moves a little each minute so no pixel stays lit (burn-in).
            .offset(Self.drift(date))
            .accessibilityElement(children: .combine)
        }
        .contentShape(Rectangle())
        .onTapGesture { lastTouch = Date() }
        .accessibilityAddTraits([.isButton, .isModal])
        .accessibilityHint("Tap to show the deck")
    }

    /// A fixed small offset per minute, within ±16 points.
    static func drift(_ date: Date) -> CGSize {
        let minute = Int(date.timeIntervalSince1970 / 60)
        let x = Double((minute * 37) % 33 - 16)
        let y = Double((minute * 53) % 33 - 16)
        return CGSize(width: x, height: y)
    }
}

/// Keeps the screen on while the deck is connected and the iPad charges, so it can stand as a
/// night clock; on battery the system's Auto-Lock applies as usual.
enum ScreenAwake {
    static func update(connected: Bool) {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let state = UIDevice.current.batteryState
        UIApplication.shared.isIdleTimerDisabled = connected && (state == .charging || state == .full)
    }
}
