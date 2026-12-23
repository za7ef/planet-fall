import Foundation

struct Zone {
    let title: String
    let fact: String
}

enum Content {
    static let zones: [Zone] = [
        Zone(title: "الفضاء فوق البقعة الحمراء",
             fact: "تحتك إعصار أكبر من الأرض كلها، عمره أكثر من 190 سنة من الرصد المتواصل. ما فيه هواء هنا، فما فيه صوت؛ اللي تسمعه بيانات راديو حقيقية من مسبار جونو محوّلة لصوت."),
        Zone(title: "الغلاف الحراري والستراتوسفير",
             fact: "فوق البقعة الحمراء رُصدت بقعة حارة تقارب 1,300°م على ارتفاع 800 كم تقريبًا. التفسير المرجّح: موجات صوتية وموجات جاذبية تطلع من العاصفة وتسخّن الأعلى."),
        Zone(title: "قمة البقعة الحمراء: غيوم الأمونيا",
             fact: "غيوم جليد الأمونيا عند ضغط 0.5 إلى 0.7 بار. الرياح على طوق البقعة توصل 430 إلى 680 كم/س، والمركز شبه هادئ. والبقعة تتقلص: كانت 40,000 كم في القرن 19، والحين حوالي 14,000 كم."),
        Zone(title: "غيوم هيدروكبريتيد الأمونيوم",
             fact: "طبقة بنية عند 1.5 إلى 2 بار. هنا جونو رصد برقًا «ضحلًا» من غيوم ماء وأمونيا عند −66°م أو أبرد، مرتبط بكرات برد طرية اسمها mushballs."),
        Zone(title: "غيوم الماء والبرق العميق",
             fact: "غيوم ماء عند 5 إلى 7 بار. التقديرات تقول ومضة البرق هنا ممكن توصل ألف ضعف طاقة برق الأرض، بس الرقم فيه عدم يقين كبير. وسرعة الصوت هنا تقريبًا 1,200 م/ث."),
        Zone(title: "الغلاف العميق",
             fact: "مسبار غاليليو نزل هنا سنة 1995 ووقف إرساله عند 22 بار و152°م، بعد 58 دقيقة. وحسب جونو، جذور البقعة الحمراء تنتهي تقريبًا على عمق 350 إلى 500 كم."),
        Zone(title: "الهيدروجين الجزيئي فوق الحرج",
             fact: "ما فيه سطح ولا حد بين غاز وسائل؛ الهيدروجين يصير مائع كثيف تدريجيًا. الرياح النطاقية تمتد حوالي 3,000 كم في العمق ثم تهدأ."),
        Zone(title: "الهيدروجين المعدني السائل",
             fact: "عند ضغط فوق مليوني بار تقريبًا يتحرر الإلكترون من الهيدروجين ويصير سائل معدني يوصل الكهرباء. حركته هي اللي تصنع أقوى مجال مغناطيسي بين الكواكب."),
        Zone(title: "النواة المخففة",
             fact: "جاذبية جونو كشفت إن النواة مو كرة صخر صلبة، بل عناصر ثقيلة ممزوجة بالهيدروجين وممتدة لنص الكوكب تقريبًا. الضغط في المركز حوالي 40 مليون بار والحرارة تقديرًا 20,000 كلفن.")
    ]

    struct Event { let depthKm: Double; let title: String; let fact: String }
    /// أحداث خاصة حسب العمق (كم تحت مستوى 1 بار).
    static let events: [Event] = [
        Event(depthKm: 132, title: "هنا انقطع مسبار غاليليو", fact: "7 ديسمبر 1995: آخر قراءة كانت 22 بار و425 كلفن. المسبار دخل بسرعة 47 كم/ث وتحمّل تباطؤ 228 ضعف جاذبية الأرض."),
        Event(depthKm: 350, title: "قاع البقعة الحمراء", fact: "مقياس الموجات الدقيقة في جونو قدّر عمق البقعة بحوالي 350 كم، وقياس الجاذبية حدّها بأقل من 500 كم. يعني العاصفة أعرض بكثير من عمقها."),
        Event(depthKm: 3000, title: "نهاية الرياح النطاقية", fact: "جونو قاس إن أحزمة الرياح تمتد تقريبًا 3,000 كم في العمق، وتحتها الكوكب يدور ككتلة واحدة تقريبًا."),
        Event(depthKm: 9000, title: "منطقة مطر الهيليوم (فرضية)", fact: "النماذج والتجارب تتوقع إن الهيليوم ما يمتزج مع الهيدروجين هنا، فيتكثف قطرات وينزل مثل المطر. هذي فرضية قوية بس ما انرصدت مباشرة.")
    ]

    static let machFact = "كسرت حاجز الصوت! في غلاف المشتري سرعة الصوت حوالي 950 م/ث عند 1 بار، تقريبًا ثلاث أضعاف الأرض، لأن الهيدروجين خفيف."
    static let lightningFact = "جونو رصد برقًا أكثر من المتوقع، حتى 4 ومضات بالثانية. والرعد يوصلك متأخر حسب سرعة الصوت المحلية، وهي هنا أسرع من الأرض بثلاث مرات تقريبًا."
    static let spriteFact = "رأيت وميض أحمر فوق العاصفة؟ أداة UVS في جونو رصدت ظواهر مثل «العفاريت» sprites و«الإلفز» elves فوق غيوم المشتري."

    struct Source { let title: String; let detail: String; let url: String? }
    static let sources: [Source] = [
        Source(title: "NASA NSSDCA — Jupiter Fact Sheet", detail: "الكتلة، نصف القطر، الجاذبية، الحرارة والكثافة عند 1 بار، التركيب.", url: "https://nssdc.gsfc.nasa.gov/planetary/factsheet/jupiterfact.html"),
        Source(title: "Bolton et al. 2021, Science 374:968", detail: "عمق البقعة الحمراء بمقياس الموجات الدقيقة في جونو (~350 كم).", url: "https://doi.org/10.1126/science.abf1015"),
        Source(title: "Parisi et al. 2021, Science 374:964", detail: "حد عمق البقعة من قياسات الجاذبية (<500 كم).", url: "https://doi.org/10.1126/science.abf1396"),
        Source(title: "Simon et al. 2018, AJ 155:151", detail: "تقلص البقعة الحمراء عبر الزمن.", url: "https://doi.org/10.3847/1538-3881/aaae01"),
        Source(title: "O'Donoghue et al. 2016, Nature 536:190", detail: "تسخين الغلاف العلوي فوق البقعة.", url: "https://doi.org/10.1038/nature18940"),
        Source(title: "Seiff et al. 1998, JGR 103:22857", detail: "قياسات الحرارة والضغط من مسبار غاليليو.", url: "https://doi.org/10.1029/98JE01766"),
        Source(title: "Brown et al. 2018, Nature 558:87", detail: "برق المشتري بأداة MWR في جونو.", url: "https://doi.org/10.1038/s41586-018-0156-5"),
        Source(title: "Becker et al. 2020, Nature 584:55", detail: "البرق الضحل في غيوم الأمونيا والماء.", url: "https://doi.org/10.1038/s41586-020-2532-1"),
        Source(title: "Guillot et al. 2020, JGR Planets", detail: "كرات البرد الطرية (mushballs).", url: "https://doi.org/10.1029/2020JE006403"),
        Source(title: "Giles et al. 2020, JGR Planets", detail: "ظواهر ضوئية عابرة (sprites/elves) من أداة UVS.", url: "https://doi.org/10.1029/2020JE006659"),
        Source(title: "Little et al. 1999, Icarus 142:306", detail: "تقدير طاقة برق المشتري من غاليليو.", url: "https://doi.org/10.1006/icar.1999.6195"),
        Source(title: "Kaspi et al. 2018, Nature 555:223", detail: "عمق الرياح النطاقية (~3,000 كم).", url: "https://doi.org/10.1038/nature25793"),
        Source(title: "Wahl et al. 2017, GRL 44:4649", detail: "النواة المخففة من جاذبية جونو.", url: "https://doi.org/10.1002/2017GL073160"),
        Source(title: "Militzer et al. 2022, PSJ 3:185", detail: "نموذج النواة المخففة.", url: "https://doi.org/10.3847/PSJ/ac7ec8"),
        Source(title: "Stevenson & Salpeter 1977, ApJS 35:221", detail: "انفصال الهيليوم (مطر الهيليوم).", url: "https://doi.org/10.1086/190478"),
        Source(title: "Carlson et al. 2016, Icarus 274:106", detail: "أصل اللون الأحمر (فرضية مرجّحة).", url: "https://doi.org/10.1016/j.icarus.2016.03.008"),
        Source(title: "NASA/JPL-Caltech — PIA21037، PIA20753", detail: "تسجيلات أداة Waves في جونو (ملكية عامة).", url: "https://photojournal.jpl.nasa.gov/catalog/PIA21037"),
        Source(title: "NASA/JPL-Caltech/SwRI/MSSS — PIA21775", detail: "صورة JunoCam للبقعة الحمراء، معالجة Kevin Gill.", url: "https://photojournal.jpl.nasa.gov/catalog/PIA21775"),
        Source(title: "Solar System Scope — خريطة المشتري 8K", detail: "رخصة CC BY 4.0.", url: "https://www.solarsystemscope.com/textures/")
    ]
}
