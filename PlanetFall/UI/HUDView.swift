import SwiftUI

struct HUDView: View {
    @ObservedObject var game: GameController

    var body: some View {
        let h = game.hud
        ZStack {
        if game.firstPerson {
            HelmetOverlay(heat: h.heat, temperature: h.temperature, pressure: h.pressure, shake: h.shake)
                .allowsHitTesting(false)
                .ignoresSafeArea()
        }
        VStack(spacing: 0) {
            header(h)
            Spacer()
            if let note = game.thunderNote {
                Text(note)
                    .font(.caption2.monospacedDigit())
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Capsule().fill(.black.opacity(0.45)))
                    .transition(.opacity)
                    .padding(.bottom, 6)
            }
            if let f = game.fact {
                FactView(card: f)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }
            controls
        }
        }
    }

    // MARK: الرأس (تمويه متدرج)

    private func header(_ h: HUDState) -> some View {
        VStack(spacing: 6) {
            HStack {
                Button { game.pause() } label: {
                    Image(systemName: "pause.fill").font(.system(size: 15, weight: .bold))
                        .frame(width: 34, height: 34).background(Circle().fill(.white.opacity(0.12)))
                }
                Spacer()
                Text(Content.zones[min(h.zone, Content.zones.count - 1)].title)
                    .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
                Spacer()
                VStack(spacing: 0) {
                    Text(Format.warp(h.warp)).font(.caption.bold().monospacedDigit())
                    Text("تسريع الزمن").font(.system(size: 8))
                }
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(h.warp > 1.5 ? Color.orange.opacity(0.35) : Color.white.opacity(0.12)))
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                stat(h.altitudeM >= 0 ? "الارتفاع" : "العمق", Format.km(abs(h.altitudeM)))
                stat("السرعة", "\(Format.num(h.speed)) م/ث")
                stat("ماخ", h.mach > 0 ? String(format: "%.2f", h.mach) : "—")
                stat("الجاذبية", String(format: "%.2f م/ث²", h.gravity))
                stat("الضغط", Format.pressure(h.pressure))
                stat("الحرارة", "\(Format.num(h.temperature)) K")
                stat("الكثافة", h.density < 0.001 ? String(format: "%.1e", h.density) : "\(Format.num(h.density, h.density < 10 ? 3 : 0)) كغ/م³")
                stat("سرعة الصوت", "\(Format.num(h.soundSpeed)) م/ث")
                stat("الرياح", "\(Format.num(h.wind * 3.6)) كم/س")
            }
            HStack(spacing: 8) {
                Text("البدلة").font(.caption2)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.15))
                        Capsule().fill(h.integrity < 30 ? Color.red : Color.cyan)
                            .frame(width: g.size.width * CGFloat(max(0, h.integrity) / 100))
                    }
                }
                .frame(height: 7)
                Text("\(Int(h.integrity))%").font(.caption2.monospacedDigit())
                if h.heat > 1e5 {
                    Text("🔥 \(Format.heat(h.heat))").font(.caption2.monospacedDigit()).foregroundStyle(.orange)
                }
            }
            HStack(spacing: 10) {
                Text("التسارع \(String(format: "%.1f", h.accelG)) g").font(.caption2.monospacedDigit())
                Text("الزمن الحقيقي \(Format.duration(h.simTime))").font(.caption2.monospacedDigit())
                if h.quasi { Text("سرعة حدية").font(.caption2).foregroundStyle(.yellow) }
            }
            .foregroundStyle(.white.opacity(0.75))
            if h.junoAudio {
                Text("🎧 بيانات راديو حقيقية من جونو محوّلة لصوت، مو صوت مسموع في الفراغ")
                    .font(.system(size: 10)).foregroundStyle(.cyan)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 26)
        .background(ProgressiveBlurBackground().ignoresSafeArea(edges: .top))
    }

    private func stat(_ t: String, _ v: String) -> some View {
        VStack(spacing: 1) {
            Text(t).font(.system(size: 9)).foregroundStyle(.white.opacity(0.65))
            Text(v).font(.system(size: 12, weight: .semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 9).fill(.black.opacity(0.25)))
    }

    // MARK: التحكم

    private var controls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("بطن").font(.caption2)
                Slider(value: $game.pose, in: 0...1)
                    .tint(.orange)
                Text("رأس").font(.caption2)
            }
            .padding(.horizontal, 6)
            HStack(spacing: 12) {
                HoldButton(icon: "arrow.turn.up.right", label: "يمين") { game.setTurn($0 ? -1 : 0) }
                HoldButton(icon: "arrow.up.forward", label: "انزلاق") { game.setTrack($0 ? 1 : 0) }
                HoldButton(icon: "arrow.turn.up.left", label: "يسار") { game.setTurn($0 ? 1 : 0) }
                Button { game.resetCamera() } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "scope").font(.title3)
                        Text("الكاميرا").font(.system(size: 9))
                    }
                    .frame(width: 54, height: 54)
                    .background(RoundedRectangle(cornerRadius: 14).fill(.black.opacity(0.4)))
                }
                Button { game.firstPerson.toggle() } label: {
                    VStack(spacing: 2) {
                        Image(systemName: game.firstPerson ? "person.fill.viewfinder" : "eye").font(.title3)
                        Text(game.firstPerson ? "من الخلف" : "الخوذة").font(.system(size: 9))
                    }
                    .frame(width: 54, height: 54)
                    .background(RoundedRectangle(cornerRadius: 14).fill(game.firstPerson ? Color.orange.opacity(0.5) : Color.black.opacity(0.4)))
                }
                Button { game.gyro.toggle() } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "gyroscope").font(.title3)
                        Text("جيرو").font(.system(size: 9))
                    }
                    .frame(width: 54, height: 54)
                    .background(RoundedRectangle(cornerRadius: 14).fill(game.gyro ? Color.orange.opacity(0.5) : Color.black.opacity(0.4)))
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
        .padding(.top, 18)
        .background(
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
        )
    }
}

struct HoldButton: View {
    let icon: String
    let label: String
    let action: (Bool) -> Void
    @State private var down = false
    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: icon).font(.title3)
            Text(label).font(.system(size: 9))
        }
        .frame(width: 54, height: 54)
        .background(RoundedRectangle(cornerRadius: 14).fill(down ? Color.orange.opacity(0.55) : Color.black.opacity(0.4)))
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if !down { down = true; action(true) } }
                .onEnded { _ in down = false; action(false) }
        )
    }
}

struct FactView: View {
    let card: FactCard
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(card.title).font(.subheadline.bold()).foregroundStyle(Color(red: 1, green: 0.82, blue: 0.45))
            Text(card.text).font(.footnote).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(.ultraThinMaterial))
    }
}

/// خلفية الرأس: تمويه متدرج يذوب للأسفل بدون حد فاصل.
struct ProgressiveBlurBackground: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
                .mask(LinearGradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black, location: 0.55),
                    .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom))
            LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// إطار الخوذة في منظور الشخص الأول: حافة الزجاج، انعكاسات، وضباب نفَس خفيف.
struct HelmetOverlay: View {
    let heat: Double
    let temperature: Double
    let pressure: Double
    let shake: Float

    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            // دورة تنفّس ~4 ثوانٍ، أسرع مع الاهتزاز (توتر)
            let rate = 1.0 + Double(min(shake, 1.5)) * 0.8
            let breath = max(0, sin(t * 2 * .pi / 4.0 * rate))
            let fog = 0.10 + 0.22 * pow(breath, 3)
            let glow = min(1, max(0, (log10(max(heat, 1)) - 5.5) / 1.5))
            GeometryReader { g in
                let w = g.size.width, h = g.size.height
                ZStack {
                    // حافة الخوذة: تعتيم بيضاوي متدرج
                    Rectangle()
                        .fill(.black)
                        .mask(
                            RadialGradient(stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .clear, location: 0.62),
                                .init(color: .black.opacity(0.85), location: 0.86),
                                .init(color: .black, location: 1.0)
                            ], center: .center, startRadius: 0, endRadius: max(w, h) * 0.62)
                        )
                    // إطار الزجاج المعدني
                    Ellipse()
                        .stroke(LinearGradient(colors: [Color(white: 0.55), Color(white: 0.12), Color(white: 0.4)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 10)
                        .frame(width: w * 1.12, height: h * 0.98)
                        .blur(radius: 2)
                        .opacity(0.8)
                    // انعكاس على الزجاج
                    Ellipse()
                        .fill(LinearGradient(colors: [.white.opacity(0.10), .clear], startPoint: .topLeading, endPoint: .center))
                        .frame(width: w * 0.9, height: h * 0.5)
                        .offset(x: -w * 0.15, y: -h * 0.22)
                        .blendMode(.screen)
                    Capsule()
                        .fill(.white.opacity(0.07))
                        .frame(width: w * 0.06, height: h * 0.35)
                        .rotationEffect(.degrees(-18))
                        .offset(x: w * 0.33, y: -h * 0.1)
                        .blur(radius: 3)
                    // انعكاس شاشة العرض داخل الزجاج (لون سماوي باهت أسفل الخوذة)
                    RoundedRectangle(cornerRadius: 30)
                        .fill(Color.cyan.opacity(0.05))
                        .frame(width: w * 0.7, height: h * 0.08)
                        .offset(y: h * 0.38)
                        .blur(radius: 6)
                    // ضباب النفَس أسفل الزجاج
                    Ellipse()
                        .fill(RadialGradient(colors: [.white.opacity(fog), .clear], center: .center, startRadius: 0, endRadius: w * 0.45))
                        .frame(width: w * 0.95, height: h * 0.32)
                        .offset(y: h * 0.42)
                        .blur(radius: 18)
                    // توهج الحرارة على الزجاج
                    Rectangle()
                        .fill(RadialGradient(colors: [Color.orange.opacity(0.35 * glow), .clear], center: .bottom, startRadius: 0, endRadius: h * 0.7))
                        .blendMode(.screen)
                }
                .frame(width: w, height: h)
            }
        }
    }
}
