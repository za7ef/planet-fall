import SwiftUI
import SceneKit

struct SceneHost: UIViewRepresentable {
    let controller: SceneController
    func makeUIView(context: Context) -> SCNView { controller.view }
    func updateUIView(_ uiView: SCNView, context: Context) {}
}

enum InfoPage: String, Identifiable {
    case sources, about, privacy, terms
    var id: String { rawValue }
}

struct RootView: View {
    @StateObject private var game = GameController()
    @StateObject private var updater = UpdateChecker()
    @State private var sceneController: SceneController?
    @State private var page: InfoPage?

    var body: some View {
        ZStack {
            if let sc = sceneController {
                SceneHost(controller: sc).ignoresSafeArea()
            } else {
                Color.black.ignoresSafeArea()
            }
            switch game.phase {
            case .menu: MenuView(game: game, page: $page)
            case .playing: HUDView(game: game)
            case .paused: PauseView(game: game, page: $page)
            case .ended: EndView(game: game)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
        .sheet(item: $page) { p in
            InfoSheet(page: p)
        }
        .alert("تحديث جديد متوفر", isPresented: $updater.showAlert) {
            Button("لاحقًا", role: .cancel) {}
            Button("تحديث") { updater.openRelease() }
        } message: {
            Text(updater.message)
        }
        .onAppear {
            if sceneController == nil {
                let sc = SceneController(frame: UIScreen.main.bounds)
                sceneController = sc
                game.attach(sc)
                sc.update(sim: game.sim, dt: 1.0 / 60)
            }
            if game.demo {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { game.start() }
            } else {
                updater.check()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            game.pause()
        }
    }
}

// MARK: - القائمة

struct MenuView: View {
    @ObservedObject var game: GameController
    @Binding var page: InfoPage?
    var body: some View {
        VStack(spacing: 14) {
            Spacer().frame(height: 40)
            Text("السقوط في الكواكب")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.85, blue: 0.55), Color(red: 1, green: 0.45, blue: 0.3)], startPoint: .leading, endPoint: .trailing))
            Text("المشتري • البقعة الحمراء العظيمة")
                .font(.headline).foregroundStyle(.white.opacity(0.85))
            Text("قفزة من ارتفاع 1,000 كم فوق أكبر عاصفة في المجموعة الشمسية، لين قلب الكوكب. كل الأرقام فيزياء حقيقية.")
                .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.7))
                .padding(.horizontal, 30)
            Spacer()
            let best = UserDefaults.standard.double(forKey: "best_depth_jupiter")
            if best > 0 {
                Text("أعمق نقطة وصلتها: \(Format.num(best)) كم").font(.footnote).foregroundStyle(.yellow.opacity(0.9))
            }
            Button {
                game.start()
            } label: {
                Text("اقفز 🚀").font(.title3.bold()).frame(maxWidth: .infinity).padding(.vertical, 16)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 0.95, green: 0.42, blue: 0.2))
            .padding(.horizontal, 40)
            HStack(spacing: 10) {
                menuButton("المصادر") { page = .sources }
                menuButton("حول التطبيق") { page = .about }
            }
            HStack(spacing: 10) {
                menuButton("سياسة الخصوصية") { page = .privacy }
                menuButton("شروط الاستخدام") { page = .terms }
            }
            .padding(.bottom, 30)
        }
        .padding()
        .background(LinearGradient(colors: [.black.opacity(0.65), .clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }

    private func menuButton(_ t: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Text(t).font(.footnote.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 10)
        }
        .buttonStyle(.bordered).tint(.white)
    }
}

// MARK: - الإيقاف والنهاية

struct PauseView: View {
    @ObservedObject var game: GameController
    @Binding var page: InfoPage?
    var body: some View {
        VStack(spacing: 14) {
            Text("موقف ⏸").font(.largeTitle.bold())
            Button("كمّل") { game.resume() }.buttonStyle(.borderedProminent).tint(.orange)
            Toggle("تحكم الكاميرا بالجيروسكوب", isOn: $game.gyro).padding(.horizontal, 40)
            Button("المصادر") { page = .sources }.buttonStyle(.bordered)
            Button("القائمة") { game.quit() }.buttonStyle(.bordered).tint(.red)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial)
    }
}

struct EndView: View {
    @ObservedObject var game: GameController
    var body: some View {
        VStack(spacing: 16) {
            Text(game.endTitle).font(.title.bold()).multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(game.endLines, id: \.self) { Text($0).font(.callout.monospacedDigit()) }
            }
            .padding()
            .background(RoundedRectangle(cornerRadius: 18).fill(.white.opacity(0.08)))
            Button("مرة ثانية") { game.start() }.buttonStyle(.borderedProminent).tint(.orange)
            Button("القائمة") { game.quit() }.buttonStyle(.bordered)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial)
    }
}
