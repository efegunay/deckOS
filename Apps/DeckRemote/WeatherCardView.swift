import DeckCore
import SwiftUI

/// The weather tile (protocol.md 7.6 `weather`), drawn like the iPadOS Weather widget: city,
/// temperature, condition, high and low; when tall, an hourly strip and the week with range
/// bars. Display only: a weather tile has no action (K1).
struct WeatherCardView: View {
    let weather: WeatherCard
    /// The tile's cells (config.md): 2 rows add the hourly strip, 3 rows the week; a tile one
    /// cell wide stays one line.
    let colSpan: Int
    let rowSpan: Int
    let connected: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                background
                // The cells allow a size (2 rows: hourly strip, 3: the week); the real height
                // then decides: the largest that fits, never past the cell (seen on an iPhone,
                // where a 4 x 3 stack slot was too short for the week).
                let roomy = colSpan >= 2 && geo.size.width >= 260
                Group {
                    if roomy && rowSpan >= 3 {
                        ViewThatFits(in: .vertical) {
                            large
                            medium
                            headerOnly
                            compact
                        }
                    } else if roomy && rowSpan == 2 {
                        ViewThatFits(in: .vertical) {
                            medium
                            headerOnly
                            compact
                        }
                    } else {
                        compact
                    }
                }
                .padding(roomy && rowSpan >= 2 && geo.size.height >= 240 ? 20 : 14)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                .opacity(connected ? 1 : 0.5)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipShape(RoundedRectangle(cornerRadius: DeckStyle.keyRadius, style: .continuous))
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .combine)
    }

    /// Clear night or day sky, like the Weather app's backgrounds.
    private var background: some View {
        let night = [WeatherSymbol.clearNight, .partlyCloudyNight].contains(weather.symbol)
        let top = night ? Color(red: 0.11, green: 0.16, blue: 0.31) : Color(red: 0.22, green: 0.45, blue: 0.78)
        let bottom = night ? Color(red: 0.16, green: 0.24, blue: 0.42) : Color(red: 0.38, green: 0.6, blue: 0.86)
        return LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
    }

    private func symbol(_ s: WeatherSymbol, size: CGFloat) -> some View {
        Image(systemName: s.rawValue)
            .symbolRenderingMode(.multicolor)
            .font(.system(size: size))
            .frame(height: size * 1.1)
    }

    // MARK: Sizes

    /// One row: symbol, "9° · Partly cloudy", "Istanbul · H:12° L:6°".
    private var compact: some View {
        HStack(spacing: 12) {
            symbol(weather.symbol, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(weather.temperature)° · \(weather.condition)")
                    .font(.headline)
                Text("\(weather.city) · H:\(weather.high)° L:\(weather.low)°")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .foregroundStyle(.white)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 0) {
                Text(weather.city).font(.headline)
                Text("\(weather.temperature)°")
                    .font(.system(size: 52, weight: .thin))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                symbol(weather.symbol, size: 22)
                Text(weather.condition).font(.subheadline.weight(.semibold))
                Text("H:\(weather.high)° L:\(weather.low)°").font(.subheadline.weight(.semibold))
            }
        }
        .foregroundStyle(.white)
    }

    private var hourly: some View {
        HStack(spacing: 0) {
            ForEach(Array(weather.hours.prefix(WeatherCard.maxHours).enumerated()), id: \.offset) { _, hour in
                VStack(spacing: 6) {
                    Text(hour.label).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                    symbol(hour.symbol, size: 20)
                    Text("\(hour.temperature)°").font(.headline).foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// Between medium and one line (an iPhone landscape 2 x 2 stack): city, temperature,
    /// condition, high and low, without the hourly strip.
    private var headerOnly: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Spacer(minLength: 0)
        }
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Spacer(minLength: 0)
            hourly
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            hourly
            Divider().overlay(.white.opacity(0.25))
            daily
            Spacer(minLength: 0)
        }
    }

    /// The week with a range bar per day on one shared scale, like the Weather app.
    private var daily: some View {
        let days = Array(weather.days.prefix(WeatherCard.maxDays))
        let low = days.map(\.low).min() ?? 0, high = days.map(\.high).max() ?? 1
        let span = Double(max(high - low, 1))
        return VStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.offset) { i, day in
                HStack(spacing: 10) {
                    Text(day.label).font(.headline).frame(width: 56, alignment: .leading)
                    symbol(day.symbol, size: 18).frame(width: 28)
                    Text("\(day.low)°").font(.headline).foregroundStyle(.white.opacity(0.6))
                        .frame(width: 36, alignment: .trailing)
                    GeometryReader { bar in
                        let from = Double(day.low - low) / span, to = Double(day.high - low) / span
                        ZStack(alignment: .leading) {
                            Capsule().fill(.black.opacity(0.2))
                            Capsule()
                                .fill(LinearGradient(colors: [.cyan, .yellow, .orange],
                                                     startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(bar.size.width * (to - from), 6))
                                .offset(x: bar.size.width * from)
                        }
                    }
                    .frame(height: 5)
                    Text("\(day.high)°").font(.headline).frame(width: 36, alignment: .trailing)
                }
                .foregroundStyle(.white)
                .frame(maxHeight: .infinity)
                if i < days.count - 1 { Divider().overlay(.white.opacity(0.2)) }
            }
        }
    }
}
