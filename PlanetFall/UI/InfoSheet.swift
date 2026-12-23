import SwiftUI

struct InfoSheet: View {
    let page: InfoPage
    @Environment(\.dismiss) private var dismiss

    var title: String {
        switch page {
        case .sources: return "المصادر"
        case .about: return "حول التطبيق"
        case .privacy: return "سياسة الخصوصية"
        case .terms: return "شروط الاستخدام"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch page {
                    case .sources: SourcesContent()
                    case .about: AboutContent()
                    case .privacy: PolicyText(sections: Policies.privacy)
                    case .terms: PolicyText(sections: Policies.terms)
                    }
                }
                .padding()
            }
            .softTopEdge()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("تم") { dismiss() } }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
    }
}

extension View {
    /// تمويه متدرج للشريط العلوي (iOS 26)، وبديل بقناع متدرج للإصدارات الأقدم.
    @ViewBuilder func softTopEdge() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            self.toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        }
        #else
        self.toolbarBackground(.ultraThinMaterial, for: .navigationBar)
        #endif
    }
}

struct Card<Inner: View>: View {
    let title: String
    @ViewBuilder let content: Inner
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline).foregroundStyle(Color(red: 1, green: 0.82, blue: 0.45))
            content.font(.callout)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(.white.opacity(0.07)))
    }
}

struct SourcesContent: View {
    var body: some View {
        Text("كل ثوابت اللعبة مأخوذة من هذي المراجع. القيم المقاسة مباشرة تختلف عن النماذج والفرضيات، والتطبيق يوضح الفرق في الحقائق.")
            .font(.footnote).foregroundStyle(.secondary)
        ForEach(Content.sources, id: \.title) { s in
            VStack(alignment: .leading, spacing: 3) {
                Text(s.title).font(.subheadline.bold())
                Text(s.detail).font(.footnote).foregroundStyle(.secondary)
                if let u = s.url, let url = URL(string: u) {
                    Link(u, destination: url).font(.caption2).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.06)))
        }
    }
}

struct AboutContent: View {
    var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "الإصدار \(v) (Build \(b))"
    }
    var body: some View {
        Card(title: "السقوط في الكواكب") {
            Text(version)
            Text("المرحلة الأولى: قفزة واحدة في البقعة الحمراء العظيمة على المشتري.")
            HStack(spacing: 4) {
                Text("المطوّر:")
                Link("za7ef", destination: URL(string: "https://github.com/za7ef")!)
            }
            Text("Copyright © 2026 za7ef").font(.footnote).foregroundStyle(.secondary)
        }
        Card(title: "الفيزياء: الحقيقي") {
            Text("• الحركة تُحسب كل إطار بوحدات SI: الجاذبية، قوة الطفو، والسحب ½ρv²·CdA بالنسبة للرياح.")
            Text("• الغلاف الجوي: توازن هيدروستاتيكي لغاز H₂/He بوزن جزيئي 2.22 ومنحنى حرارة من مسبار غاليليو وجونو؛ يعطي 0.1 بار عند 50 كم فوق السطح و22 بار عند 132 كم تحته كما قيس فعلًا.")
            Text("• الداخل: نموذج بوليتروب n=1 يعطي ضغطًا مركزيًا ≈ 39 مليون بار، والجاذبية تُحسب من الكتلة الداخلية فقط (نظرية القشرة) فتقل لين صفر في المركز.")
            Text("• سرعة الصوت محسوبة محليًا: √(γRT/μ) في الغاز و√(dP/dρ) في الداخل. والرعد يتأخر بنفس هذي السرعة.")
            Text("• الوضعية تغيّر مساحة السحب: البطن ≈ 1.0 م²، الرأس للأسفل ≈ 0.35 م²، فتتغير السرعة الحدية والتسخين فعليًا.")
        }
        Card(title: "التبسيطات") {
            Text("• تسريع الزمن: كل منطقة تأخذ تقريبًا 45 ثانية لعب، ومعامل التسريع ظاهر دائمًا. السقوط الكامل يأخذ فيزيائيًا شهورًا.")
            Text("• في التسريع العالي تُستخدم السرعة الحدية مباشرة بدل التكامل الخطوي (مكتوب «سرعة حدية» في الشاشة).")
            Text("• البدلة خيالية ولا تنكسر أبدًا: كتلتها 2,000 كغ بثقل أوزميوم حتى ما تطفو في الداخل الكثيف. التسخين والضغط يظهران كأرقام ومؤثرات فقط؛ أي بدلة حقيقية تنصهر أو تنسحق قبل عمق 1,000 كم تقريبًا.")
            Text("• المقدمة السينمائية: الاقتراب من 600 ألف كم إلى 1,000 كم مُسرَّع ومُخرَج كلقطات، وليس سقوطًا محسوبًا. عند 1,000 كم تبدأ الفيزياء بالسرعة الحقيقية لسقوط حر من تلك المسافة (قرابة 56 كم/ث)، مثل دخول مسبار غاليليو بسرعة 47 كم/ث.")
            Text("• الدخول عمودي، فالتباطؤ أعنف بكثير من غاليليو (230 g بزاوية مائلة ~8.6°). غاليليو احتاج مظلة ليصل 22 بار في ساعة تقريبًا؛ هنا سقوط حر، وتحت الغيوم السرعة هي السرعة الحدية من الكثافة الحقيقية.")
            Text("• التسخين بمعادلة Sutton–Graves بمعامل الهواء، وهي تقريب.")
            Text("• منحنى الحرارة الداخلي والنواة تقديرات نماذج، وحد الهيدروجين المعدني ومطر الهيليوم مواقعهما تقريبية.")
            Text("• الرياح: نموذج بيضاوي لطوق البقعة بسرعة قصوى 170 م/ث، يضعف فوق الغيوم ويتلاشى تحت ~350 كم.")
            Text("• معدل البرق مضغوط عشان اللعب، وطاقته (حتى ألف ضعف الأرض) تقدير غير مؤكد.")
        }
        Card(title: "الصوت: الحقيقي والفني") {
            Text("• حقيقي: ما فيه صوت بدون وسط، فالفضاء صامت. الهدير يُشتق من الضغط الديناميكي ½ρv²، والحدّة من رقم ماخ، والكتم يزيد مع الضغط.")
            Text("• حقيقي: الضربة الصوتية عند عبور سرعة الصوت المحلية، وتأخير الرعد = المسافة ÷ سرعة الصوت المحلية.")
            Text("• بيانات حقيقية بس مو صوت: تسجيلات أداة Waves في جونو موجات راديو وبلازما محوّلة لنطاق السمع.")
            Text("• فني: نبرة الرياح والهدير العميق مركّبة إجرائيًا، وما أحد سجّل صوتًا داخل المشتري.")
            Text("• داخل الخوذة تسمع تنفّسك وطنين البدلة حتى في الفضاء، لأن الهواء داخل الخوذة وسط ينقل الصوت. صوت التنفس مركّب.")
            Text("• الموسيقى الخلفية فنية بالكامل، وتظهر بهدوء في اللحظات المهمة فقط.")
        }
        Card(title: "الرسوم: الحقيقي والفني") {
            Text("• حقيقي: خريطة المشتري من صور المركبات الفضائية، وصورة البقعة الحمراء من كاميرا JunoCam.")
            Text("• حقيقي تقريبًا: ألوان الضوء في الأعماق من إشعاع الجسم الأسود حسب الحرارة المحسوبة.")
            Text("• فني: أشكال الغيوم القريبة مولّدة بالضجيج، والبرق وتوهج الهيدروجين المعدني والأعماق تصور فني.")
            Text("• فني: وهج العدسة الأنامورفي، وانعكاس الشمس على زجاج الخوذة، وحبيبات الفيلم، وعمق الميدان، والدرجة اللونية لكل طبقة؛ كلها لغة سينمائية لا قياسات.")
        }
        Card(title: "الشكر والتراخيص") {
            Text("• NASA/JPL-Caltech/SwRI/MSSS: صورة JunoCam للبقعة الحمراء (PIA21775)، معالجة Kevin Gill. ملكية عامة.")
            Text("• NASA/JPL-Caltech/SwRI/University of Iowa: تسجيلات Waves في جونو (PIA21037). ملكية عامة.")
            Text("• خريطة المشتري: Solar System Scope (INOVE)، رخصة CC BY 4.0.")
            Text("• بُني بأدوات Apple فقط: SwiftUI وSceneKit وAVFoundation وCore Haptics وGameplayKit.")
        }
    }
}

struct PolicyText: View {
    let sections: [(String, String)]
    var body: some View {
        ForEach(sections.indices, id: \.self) { i in
            Card(title: sections[i].0) { Text(sections[i].1) }
        }
    }
}

enum Policies {
    static let privacy: [(String, String)] = [
        ("ملخص", "لا يجمع التطبيق أي بيانات شخصية، ولا يحتاج حسابًا أو تسجيل دخول، ولا يحتوي على إعلانات أو أدوات تتبع أو تحليلات."),
        ("ما يُحفظ على الجهاز", "يُحفظ أعمق عمق وصلت إليه داخل الجهاز فقط، ويُحذف عند حذف التطبيق."),
        ("الاتصال بالإنترنت", "عند التشغيل يطلب التطبيق صفحة الإصدارات العامة من GitHub للتحقق من وجود تحديث، ولا يُرسل معها أي معلومة عنك. يخضع هذا الطلب لسياسة خصوصية GitHub."),
        ("الحساسات", "عند تفعيل خيار الجيروسكوب يُقرأ اتجاه الجهاز لتحريك الكاميرا فقط، ولا يُحفظ ولا يُرسل."),
        ("الأطفال", "التطبيق مناسب لجميع الأعمار ولا يجمع بيانات من أي مستخدم."),
        ("التعديلات", "أي تغيير على هذه السياسة يظهر في إصدار جديد من التطبيق.")
    ]
    static let terms: [(String, String)] = [
        ("الاستخدام", "التطبيق مجاني للتعليم والترفيه، ويُقدَّم كما هو دون أي ضمان."),
        ("دقة المعلومات", "الأرقام مأخوذة من مصادر علمية منشورة، لكن بعضها تقديرات ونماذج، وبعض أجزاء اللعبة مبسطة أو خيالية كما هو موضح في صفحة «حول التطبيق». لا يُعتمد عليه كمرجع أكاديمي."),
        ("المحتوى المرخّص", "الصور والتسجيلات من NASA ملكية عامة، وخريطة المشتري من Solar System Scope برخصة CC BY 4.0. يبقى لأصحابها حقوقهم."),
        ("السلامة", "الاهتزاز والوميض جزء من التجربة. يُنصح بالتوقف عند الشعور بأي انزعاج من الوميض."),
        ("المسؤولية", "لا يتحمل المطوّر أي مسؤولية عن أضرار ناتجة عن استخدام التطبيق."),
        ("التحديثات", "قد تتغير هذه الشروط مع الإصدارات الجديدة.")
    ]
}
