import SwiftUI

struct HUDView: View {
    @ObservedObject var game: GameController
    @State private var expanded = false
    @State private var showControls = false

    var body: some View {
        let h = game.hud
        ZStack {
            if game.firstPerson {
                HelmetOverlay(heat: h.heat, temperature: h.temperature, pressure: h.pressure, shake: h.shake)
                    .allowsHitTesting(false)
                    .ignoresSafeArea()
            }
            if game.introActive {
                CinematicOverlay(game: game)
            } else {
                VStack(spacing: 0) {
                    topLine(h)
                    if expanded { details(h).transition(.opacity) }
                    Spacer()
                    if let note = game.thunderNote {
                        Text(note)
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.7))
                            .padding(.bottom, 6)
                    }
                    if let f = game.fact {
                        Subtitle(title: f.title, text: f.text)
                            .transition(.opacity)
                            .padding(.horizontal, 28)
                            .padding(.bottom, 14)
                    }
                    controls
                }
            }
        }
        .animation(.easeInOut(duration: 0.6), value: game.introActive)
    }

    // سطر واحد رفيع في الأعلى؛ اللمس يفتح كل القيم
    private func topLine(_ h: HUDState) -> some View {
        HStack(spacing: 10) {
            Button { game.pause() } label: {
                Image(systemName: "pause.fill").font(.system(size: 11, weight: .bold))
                    .frame(width: 26, height: 26).background(Circle().fill(.white.opacity(0.10)))
            }
            Button {
                withAnimation(.easeInOut(duration: 0.3)) { expanded.toggle() }
            } label: {
                HStack(spacing: 10) {
                    Text((h.altitudeM >= 0 ? "↑ " : "↓ ") + Format.km(abs(h.altitudeM)))
                    Text("\(Format.num(h.speed)) م/ث")
                    Text(Format.pressure(h.pressure))
                    Text("\(Format.num(h.temperature)) K")
                    Text(String(format: "%.0f g", h.accelG)).foregroundStyle(h.accelG > 10 ? .orange : .white)
                    Text(Format.warp(h.warp)).foregroundStyle(h.warp > 1.5 ? .orange : .white)
                }
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(.white.opacity(0.85))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity)
        .background(ProgressiveBlurBackground().opacity(0.6).ignoresSafeArea(edges: .top))
    }

    private func details(_ h: HUDState) -> some View {
        VStack(spacing: 6) {
            Text(Content.zones[min(h.zone, Content.zones.count - 1)].title).font(.caption.bold())
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                stat("ماخ", h.mach > 0 ? String(format: "%.2f", h.mach) : "—")
                stat("الجاذبية", String(format: "%.2f م/ث²", h.gravity))
                stat("الكثافة", h.density < 0.001 ? String(format: "%.1e", h.density) : "\(Format.num(h.density, h.density < 10 ? 3 : 0)) كغ/م³")
                stat("سرعة الصوت", "\(Format.num(h.soundSpeed)) م/ث")
                stat("الرياح", "\(Format.num(h.wind * 3.6)) كم/س")
                stat("التسارع", String(format: "%.1f g", h.accelG))
                stat("أقصى تسارع", String(format: "%.0f g", h.maxG))
                stat("التسخين", Format.heat(h.heat))
                stat("الزمن الحقيقي", Format.duration(h.simTime))
                stat("تسريع الزمن", Format.warp(h.warp))
            }
            if h.quasi { Text("وضع السرعة الحدية").font(.caption2).foregroundStyle(.yellow) }
            if h.junoAudio {
                Text("🎧 بيانات راديو حقيقية من جونو محوّلة لصوت، مو صوت مسموع في الفراغ")
                    .font(.system(size: 10)).foregroundStyle(.cyan)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 16).fill(.ultraThinMaterial))
        .padding(.horizontal, 12)
    }

    private func stat(_ t: String, _ v: String) -> some View {
        VStack(spacing: 1) {
            Text(t).font(.system(size: 9)).foregroundStyle(.white.opacity(0.65))
            Text(v).font(.system(size: 12, weight: .semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    }

    // التحكم: مخفي افتراضيًا، يظهر بزر صغير
    private var controls: some View {
        VStack(spacing: 10) {
            if showControls {
                HStack(spacing: 8) {
                    Text("بطن").font(.caption2)
                    Slider(value: $game.pose, in: 0...1).tint(.orange)
                    Text("رأس").font(.caption2)
                }
                .padding(.horizontal, 6)
                HStack(spacing: 10) {
                    HoldButton(icon: "arrow.turn.up.right", label: "يمين") { game.setTurn($0 ? -1 : 0) }
                    HoldButton(icon: "arrow.up.forward", label: "انزلاق") { game.setTrack($0 ? 1 : 0) }
                    HoldButton(icon: "arrow.turn.up.left", label: "يسار") { game.setTurn($0 ? 1 : 0) }
                }
                HStack(spacing: 10) {
                    smallButton(game.firstPerson ? "person.fill.viewfinder" : "eye", game.firstPerson ? "من الخلف" : "الخوذة", game.firstPerson) { game.firstPerson.toggle() }
                    smallButton("scope", "الكاميرا", false) { game.resetCamera() }
                    smallButton("gyroscope", "جيرو", game.gyro) { game.gyro.toggle() }
                    smallButton("cloud.fill", "غيوم", game.volumetric) { game.volumetric.toggle() }
                }
            }
            Button {
                withAnimation(.easeInOut(duration: 0.3)) { showControls.toggle() }
            } label: {
                Image(systemName: showControls ? "chevron.down" : "slider.horizontal.3")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 44, height: 28)
                    .background(Capsule().fill(.white.opacity(0.10)))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func smallButton(_ icon: String, _ label: String, _ on: Bool, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 16))
                Text(label).font(.system(size: 9))
            }
            .frame(width: 50, height: 50)
            .background(RoundedRectangle(cornerRadius: 14).fill(on ? Color.orange.opacity(0.45) : Color.black.opacity(0.35)))
        }
    }
}

/// ترجمة سينمائية في منتصف الأسفل
struct Subtitle: View {
    let title: String
    let text: String
    var body: some View {
        VStack(spacing: 4) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(red: 1, green: 0.85, blue: 0.6))
            Text(text).font(.system(size: 13)).multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
        }
        .shadow(color: .black.opacity(0.9), radius: 6)
        .frame(maxWidth: .infinity)
    }
}

/// الأشرطة السينمائية وبطاقة العنوان والترجمة أثناء المقدمة
struct CinematicOverlay: View {
    @ObservedObject var game: GameController
    var body: some View {
        GeometryReader { g in
            let bar: CGFloat = (g.size.height - g.size.width) * 0.5 * CGFloat(game.letterbox)
            ZStack {
                VStack(spacing: 0) {
                    Rectangle().fill(.black).frame(height: max(0, bar * 0.55))
                    Spacer()
                    Rectangle().fill(.black).frame(height: max(0, bar * 0.55))
                }
                .ignoresSafeArea()
                if game.titleAlpha > 0.001 {
                    ZStack {
                        Color.black.opacity(min(1, game.titleAlpha * 1.2)).ignoresSafeArea()
                        VStack(spacing: 10) {
                            Text("السقوط في الكواكب")
                                .font(.system(size: 30, weight: .light, design: .serif))
                            Text("المشتري — البقعة الحمراء العظيمة")
                                .font(.system(size: 13, weight: .regular, design: .serif))
                                .foregroundStyle(.white.opacity(0.7))
                        }
                        .opacity(game.titleAlpha)
                    }
                }
                VStack {
                    Spacer()
                    if let c = game.introCaption {
                        Text(c)
                            .font(.system(size: 14, weight: .regular, design: .serif))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white.opacity(0.9))
                            .shadow(color: .black, radius: 6)
                            .padding(.horizontal, 30)
                            .padding(.bottom, max(24, bar * 0.55 + 16))
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 1.2), value: game.introCaption)
                VStack {
                    HStack {
                        Spacer()
                        Button("تخطي") { game.skipIntro() }
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                            .padding(.horizontal, 12).padding(.vertical, 6)
                    }
                    Spacer()
                }
                .padding(.top, 4)
            }
            .foregroundStyle(.white)
        }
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
                    // توهج حراري رفيع على حواف الزجاج فقط
                    Ellipse()
                        .stroke(Color(red: 1, green: 0.55, blue: 0.25).opacity(0.45 * glow), lineWidth: 14)
                        .frame(width: w * 1.04, height: h * 0.92)
                        .blur(radius: 12)
                        .blendMode(.screen)
                }
                .frame(width: w, height: h)
            }
        }
    }
}
