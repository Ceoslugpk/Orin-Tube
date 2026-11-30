/// The study reminder, in the twenty most-spoken languages of the world.
///
/// One screen, one message. It is a notice about *this app* — that it was built
/// with good intentions and that what you watch is your own choice — so it is
/// written to be read in whatever language the reader thinks in, not translated
/// word for word from English. Each language carries its own title, body and two
/// button labels, because a button that says "Continue" in a script the paragraph
/// above it does not use is the thing that makes a translation look unfinished.
///
/// Order: by number of speakers, which is also a reasonable reading order for the
/// tab strip — the two biggest first, everything else alphabetical by tag where
/// the counts are close.
library;

/// One language's rendering of the notice.
class ReminderText {
  const ReminderText({
    required this.tag,
    required this.name,
    required this.englishName,
    required this.title,
    required this.body,
    required this.continueLabel,
    required this.neverLabel,
    required this.settingsHint,
    this.rtl = false,
  });

  /// BCP-47 tag: `en`, `zh`, `pt-BR`, …
  final String tag;

  /// The language's own name, for the tab strip.
  final String name;

  /// The name in English, for the tooltip.
  final String englishName;

  final String title;
  final String body;
  final String continueLabel;
  final String neverLabel;

  /// Where to switch it back on, in the same language: the footnote under the
  /// buttons is part of the notice, and an English sentence under an Arabic
  /// paragraph is the thing that makes a translation look unfinished.
  final String settingsHint;

  /// Arabic, Urdu, Persian and Hebrew read right to left; the body is wrapped in
  /// a `Directionality` for these.
  final bool rtl;
}

/// The notice, in twenty languages.
const reminderTexts = <ReminderText>[
  ReminderText(
    tag: 'en',
    name: 'English',
    englishName: 'English',
    title: 'A Gentle Reminder',
    body: 'Many Muslim scholars hold that listening to music is haram. This app '
        'was built with good intentions and follows good practices, but what '
        'you watch and listen to is entirely your own choice and '
        'responsibility. We encourage you to use it for beneficial content, '
        'such as Quran recitation, lectures, nasheeds, and knowledge that '
        'brings you closer to good.',
    continueLabel: 'Continue',
    neverLabel: 'Never show me this again',
    settingsHint: 'You can turn this reminder back on in Settings · Appearance.',
  ),
  ReminderText(
    tag: 'zh',
    name: '中文',
    englishName: 'Chinese (Simplified)',
    title: '善意提醒',
    body: '许多穆斯林学者认为，听音乐属于被禁止之事（哈拉姆）。本应用出于善意开发，并遵循良好的规范，'
        '但您观看和收听什么，完全由您自己选择和负责。我们鼓励您将它用于有益的內容，'
        '例如诵读《古兰经》、讲座、赞圣诗（nasheed），以及能让你更接近善的知识。',
    continueLabel: '继续',
    neverLabel: '不再显示此提示',
    settingsHint: '你可以在“设置 · 外观”中重新开启此提醒。',
  ),
  ReminderText(
    tag: 'hi',
    name: 'हिन्दी',
    englishName: 'Hindi',
    title: 'एक विनम्र स्मरण',
    body: 'अनेक मुस्लिम विद्वानों का मानना है कि संगीत सुनना हराम है। यह ऐप अच्छे '
        'इरादों से बनाया गया है और अच्छे तरीकों का पालन करता है, लेकिन आप क्या देखते '
        'और सुनते हैं, वह पूरी तरह आपका अपना चुनाव और ज़िम्मा है। हमारा सुझाव है कि '
        'इसका उपयोग लाभदायक सामग्री के लिए करें — जैसे क़ुरआन की तिलावत, व्याख्यान, '
        'नात-ए-रसूल (नशीद), और ऐसा ज्ञान जो आपको भलाई के निकट ले जाए।',
    continueLabel: 'जारी रखें',
    neverLabel: 'मुझे यह दोबारा न दिखाएँ',
    settingsHint: 'आप इसे “सेटिंग्स · रूप” में दोबारा चालू कर सकते हैं।',
  ),
  ReminderText(
    tag: 'es',
    name: 'Español',
    englishName: 'Spanish',
    title: 'Un recordatorio amable',
    body: 'Muchos sabios musulmanes sostienen que escuchar música es haram. Esta '
        'aplicación fue creada con buenas intenciones y sigue buenas prácticas, '
        'pero lo que usted vea y escuche es enteramente su propia elección y '
        'responsabilidad. Le animamos a usarla con contenido beneficioso, como '
        'la recitación del Corán, conferencias, nasheeds y conocimiento que le '
        'acerque al bien.',
    continueLabel: 'Continuar',
    neverLabel: 'No volver a mostrarme esto',
    settingsHint: 'Puedes volver a activar este aviso en Ajustes · Apariencia.',
  ),
  ReminderText(
    tag: 'fr',
    name: 'Français',
    englishName: 'French',
    title: 'Un doux rappel',
    body: 'De nombreux savants musulmans considèrent que l’écoute de la musique '
        'est haram. Cette application a été conçue avec de bonnes intentions et '
        'suit de bonnes pratiques, mais ce que vous regardez et écoutez relève '
        'entièrement de votre choix et de votre responsabilité. Nous vous '
        'encourageons à l’utiliser pour des contenus bénéfiques : la récitation '
        'du Coran, des conférences, des nasheeds, et un savoir qui vous rapproche '
        'du bien.',
    continueLabel: 'Continuer',
    neverLabel: 'Ne plus afficher ce message',
    settingsHint: 'Vous pouvez réactiver ce rappel dans Réglages · Apparence.',
  ),
  ReminderText(
    tag: 'ar',
    name: 'العربية',
    englishName: 'Arabic',
    rtl: true,
    title: 'تذكير لطيف',
    body: 'يرى كثير من العلماء المسلمين أن سماع الموسيقى حرام. هذا التطبيق بُني '
        'بنوايا حسنة ويلتزم بممارسات طيبة، لكن ما تشاهده وتسمعه هو اختيارك '
        'ومسؤوليتك وحدك. ونحن نشجعك على استخدامه في المحتوى النافع، كتلاوة القرآن '
        'الكريم، والمحاضرات، والأناشيد، والعلم الذي يقرّبك من الخير.',
    continueLabel: 'متابعة',
    neverLabel: 'لا تعرض عليّ هذا مرة أخرى',
    settingsHint: 'يمكنك إعادة تشغيل هذا التذكير من الإعدادات · المظهر.',
  ),
  ReminderText(
    tag: 'bn',
    name: 'বাংলা',
    englishName: 'Bengali',
    title: 'একটি বিনীত স্মরণ',
    body: 'অনেক মুসলিম আলেম মনে করেন, সংগীত শোনা হারাম। এই অ্যাপটি ভালো উদ্দেশ্য '
        'নিয়ে তৈরি এবং ভালো নীতি অনুসরণ করে, তবে আপনি কী দেখবেন ও শুনবেন তা '
        'সম্পূর্ণ আপনার নিজের পছন্দ ও দায়িত্ব। আমরা আপনাকে উপকারী বিষয়বস্তু ব্যবহারের '
        'জন্য উৎসাহিত করি — যেমন কুরআন তিলাওয়াত, বক্তৃতা, নাশিদ এবং এমন জ্ঞান যা '
        'আপনাকে ভালোর নিকটে নিয়ে যায়।',
    continueLabel: 'চালিয়ে যান',
    neverLabel: 'আমাকে এটি আর দেখাবেন না',
    settingsHint: 'আপনি “সেটিংস · চেহারা” থেকে এই স্মরণিকা আবার চালু করতে পারেন।',
  ),
  ReminderText(
    tag: 'pt',
    name: 'Português',
    englishName: 'Portuguese',
    title: 'Um lembrete gentil',
    body: 'Muitos sábios muçulmanos entendem que ouvir música é haram. Este '
        'aplicativo foi feito com boas intenções e segue boas práticas, mas o que '
        'você assiste e escuta é inteiramente sua escolha e responsabilidade. '
        'Encorajamos você a usá-lo com conteúdo benéfico, como a recitação do '
        'Alcorão, palestras, nasheeds e conhecimento que o aproxime do bem.',
    continueLabel: 'Continuar',
    neverLabel: 'Nunca mais mostrar isto',
    settingsHint: 'Pode voltar a ativar este aviso em Definições · Aparência.',
  ),
  ReminderText(
    tag: 'ru',
    name: 'Русский',
    englishName: 'Russian',
    title: 'Мягкое напоминание',
    body: 'Многие мусульманские учёные считают, что слушать музыку — харам. Это '
        'приложение создано с добрыми намерениями и следует благим правилам, но '
        'то, что вы смотрите и слушаете, — полностью ваш выбор и ваша '
        'ответственность. Мы советуем использовать его для полезного: чтения '
        'Корана, лекций, нашидов и знания, которое приближает к добру.',
    continueLabel: 'Продолжить',
    neverLabel: 'Больше не показывать',
    settingsHint: 'Включить напоминание снова можно в «Настройки · Внешний вид».',
  ),
  ReminderText(
    tag: 'ur',
    name: 'اردو',
    englishName: 'Urdu',
    rtl: true,
    title: 'ایک نرم یاد دہانی',
    body: 'بہت سے مسلمان علماء کی رائے ہے کہ موسیقی سننا حرام ہے۔ یہ ایپ اچھی '
        'نیتوں سے بنائی گئی ہے اور اچھے اصولوں پر چلتی ہے، لیکن آپ کیا دیکھتے اور '
        'سنتے ہیں، یہ مکمل طور پر آپ کا اپنا انتخاب اور ذمہ داری ہے۔ ہم آپ کو '
        'مشورہ دیتے ہیں کہ اسے نفع بخش مواد کے لیے استعمال کریں، جیسے قرآن کی '
        'تلاوت، بیانات، نعت و حمد، اور ایسا علم جو آپ کو بھلائی کے قریب لے جائے۔',
    continueLabel: 'جاری رکھیں',
    neverLabel: 'مجھے یہ دوبارہ نہ دکھائیں',
    settingsHint: 'آپ اس یاددہانی کو “ترتیبات · ظاہری شکل” میں دوبارہ آن کر سکتے ہیں۔',
  ),
  ReminderText(
    tag: 'id',
    name: 'Bahasa Indonesia',
    englishName: 'Indonesian',
    title: 'Sebuah Pengingat',
    body: 'Banyak ulama Muslim berpendapat bahwa mendengarkan musik itu haram. '
        'Aplikasi ini dibuat dengan niat baik dan mengikuti praktik yang baik, '
        'tetapi apa yang Anda tonton dan dengarkan sepenuhnya menjadi pilihan dan '
        'tanggung jawab Anda sendiri. Kami menyarankan Anda menggunakannya untuk '
        'konten yang bermanfaat, seperti tilawah Al-Qur’an, kajian, nasyid, dan '
        'ilmu yang mendekatkan Anda kepada kebaikan.',
    continueLabel: 'Lanjutkan',
    neverLabel: 'Jangan tampilkan lagi',
    settingsHint: 'Anda dapat menyalakan kembali pengingat ini di Setelan · Tampilan.',
  ),
  ReminderText(
    tag: 'de',
    name: 'Deutsch',
    englishName: 'German',
    title: 'Eine freundliche Erinnerung',
    body: 'Viele muslimische Gelehrte vertreten die Auffassung, dass das Hören von '
        'Musik haram ist. Diese App wurde mit guten Absichten entwickelt und folgt '
        'guten Grundsätzen, aber was Sie ansehen und anhören, liegt ganz in Ihrer '
        'eigenen Entscheidung und Verantwortung. Wir empfehlen, sie für '
        'nutzbringende Inhalte zu verwenden – etwa Koranrezitation, Vorträge, '
        'Nasheeds und Wissen, das Sie dem Guten näherbringt.',
    continueLabel: 'Weiter',
    neverLabel: 'Nicht mehr anzeigen',
    settingsHint: 'Sie können diesen Hinweis unter Einstellungen · Erscheinungsbild wieder einschalten.',
  ),
  ReminderText(
    tag: 'ja',
    name: '日本語',
    englishName: 'Japanese',
    title: 'ささやかなお知らせ',
    body: '多くのイスラーム学者は、音楽を聴くことはハラーム（禁じられている）と考えています。'
        'このアプリは良い意図のもとに作られ、良い慣行に従っていますが、何を視聴し何を聴くかは'
        'まったくあなた自身の選択と責任です。クルアーンの朗誦、講演、ナーシード（讃美歌）、'
        'そして善に近づく知識など、有益な内容にご利用いただくことをお勧めします。',
    continueLabel: '続ける',
    neverLabel: '今後表示しない',
    settingsHint: '「設定 · 外観」でこのお知らせを再び表示できます。',
  ),
  ReminderText(
    tag: 'sw',
    name: 'Kiswahili',
    englishName: 'Swahili',
    title: 'Ukumbusho wa Upole',
    body: 'Wanazuoni wengi wa Kiislamu wanaona kuwa kusikiliza muziki ni haramu. '
        'Programu hii imejengwa kwa nia njema na inafuata misingi mizuri, lakini '
        'unachotazama na kusikiliza ni chaguo na uwajibikaji wako mwenyewe. '
        'Tunakuhimiza uitumie kwa maudhui yenye manufaa, kama kusoma Qur’ani, '
        'mihadhara, nasheedi, na elimu inayokukaribisha kwenye wema.',
    continueLabel: 'Endelea',
    neverLabel: 'Usinionyeshe tena',
    settingsHint: 'Unaweza kuwasha kikumbusho hiki tena katika Mipangilio · Mwonekano.',
  ),
  ReminderText(
    tag: 'mr',
    name: 'मराठी',
    englishName: 'Marathi',
    title: 'एक नम्र स्मरण',
    body: 'अनेक मुस्लीम विद्वानांचे मत आहे की संगीत ऐकणे हराम आहे. हे अ‍ॅप चांगल्या '
        'हेतूने बनवले गेले आहे आणि चांगल्या पद्धतींचे पालन करते, पण तुम्ही काय पाहता '
        'आणि ऐकता हे पूर्णपणे तुमची निवड आणि जबाबदारी आहे. आम्ही तुम्हाला सल्ला देतो '
        'की ते फायद्याच्या सामग्रीसाठी वापरा — जसे कुरआनचे पठण, व्याख्याने, नाशीद, '
        'आणि असे ज्ञान जे तुम्हाला चांगुलपणाच्या जवळ नेते.',
    continueLabel: 'सुरू ठेवा',
    neverLabel: 'मला हे पुन्हा दाखवू नका',
    settingsHint: 'तुम्ही ही आठवण “सेटिंग्ज · स्वरूप” मध्ये पुन्हा सुरू करू शकता.',
  ),
  ReminderText(
    tag: 'te',
    name: 'తెలుగు',
    englishName: 'Telugu',
    title: 'ఒక సున్నితమైన గుర్తు చేయుట',
    body: 'చాలామంది ముస్లిం పండితులు సంగీతం వినడం హరాం అని భావిస్తారు. ఈ యాప్ మంచి '
        'ఉద్దేశంతో నిర్మించబడింది మరియు మంచి పద్ధతులను పాటిస్తుంది, కానీ మీరు ఏమి '
        'చూస్తారు, వింటారు అనేది పూర్తిగా మీ స్వంత ఎంపిక మరియు బాధ్యత. ఖురాన్ '
        'పఠనం, ప్రసంగాలు, నషీద్‌లు, మరియు మీరు మంచికి దగ్గరగా తీసుకెళ్లే జ్ఞానం '
        'వంటి ఉపయోగకరమైన విషయాల కోసం దీన్ని ఉపయోగించమని మేము సూచిస్తున్నాము.',
    continueLabel: 'కొనసాగించు',
    neverLabel: 'నాకు ఇది మళ్లీ చూపించవద్దు',
    settingsHint: 'మీరు “సెట్టింగ్‍లు · రూపం”లో ఈ గుర్తుచేయికను మళ్లీ ఆన్ చేయవచ్చు.',
  ),
  ReminderText(
    tag: 'tr',
    name: 'Türkçe',
    englishName: 'Turkish',
    title: 'Nazik Bir Hatırlatma',
    body: 'Pek çok Müslüman âlim müzik dinlemenin haram olduğu görüşündedir. Bu '
        'uygulama iyi niyetlerle geliştirildi ve iyi uygulamalara uyar; ancak ne '
        'izleyip ne dinleyeceğiniz tamamen sizin seçiminiz ve '
        'sorumluluğunuzdadır. Onu faydalı içerikler için kullanmanızı öneririz: '
        'Kur’an tilaveti, sohbetler, neşidler ve sizi iyiliğe yaklaştıran ilim.',
    continueLabel: 'Devam',
    neverLabel: 'Bunu bir daha gösterme',
    settingsHint: 'Bu hatırlatmayı Ayarlar · Görünüm bölümünden yeniden açabilirsiniz.',
  ),
  ReminderText(
    tag: 'ta',
    name: 'தமிழ்',
    englishName: 'Tamil',
    title: 'ஒரு மென்மையான நினைவூட்டல்',
    body: 'பல முஸ்லிம் அறிஞர்கள் இசை கேட்பது ஹராம் எனக் கருதுகிறார்கள். இந்த '
        'செயலி நல்ல எண்ணங்களுடன் உருவாக்கப்பட்டது, நல்ல வழிமுறைகளைப் பின்பற்றுகிறது; '
        'ஆனால் நீங்கள் எதைப் பார்க்கிறீர்கள், கேட்கிறீர்கள் என்பது முழுவதும் உங்கள் '
        'சொந்தத் தேர்வும் பொறுப்பும் ஆகும். குர்ஆன் ஓதுதல், உரைகள், நஷீதுகள், '
        'நன்மைக்கு அருகில் கொண்டு செல்லும் அறிவு போன்ற பயனுள்ள உள்ளடக்கத்திற்கு '
        'இதைப் பயன்படுத்துமாறு பரிந்துரைக்கிறோம்.',
    continueLabel: 'தொடர்க',
    neverLabel: 'இதை மீண்டும் காட்டாதே',
    settingsHint: 'இந்த நினைவூட்டலை “அமைப்புகள் · தோற்றம்” பகுதியில் மீண்டும் இயக்கலாம்.',
  ),
  ReminderText(
    tag: 'vi',
    name: 'Tiếng Việt',
    englishName: 'Vietnamese',
    title: 'Một lời nhắc nhẹ nhàng',
    body: 'Nhiều học giả Hồi giáo cho rằng nghe nhạc là haram (điều bị cấm). Ứng '
        'dụng này được xây dựng với ý định tốt và tuân theo những nguyên tắc tốt, '
        'nhưng việc bạn xem và nghe gì hoàn toàn là lựa chọn và trách nhiệm của '
        'chính bạn. Chúng tôi khuyến khích bạn dùng ứng dụng cho những nội dung hữu '
        'ích, như đọc Kinh Qur’an, các bài giảng, nasheed, và kiến thức đưa bạn đến '
        'gần điều thiện.',
    continueLabel: 'Tiếp tục',
    neverLabel: 'Đừng hiển thị lại',
    settingsHint: 'Bạn có thể bật lại lời nhắc này trong Cài đặt · Giao diện.',
  ),
  ReminderText(
    tag: 'ko',
    name: '한국어',
    englishName: 'Korean',
    title: '조용한 안내',
    body: '많은 이슬람 학자들은 음악을 듣는 것이 하람(금지된 일)이라고 봅니다. 이 앱은 좋은 '
        '의도로 만들어졌고 바른 관행을 따릅니다. 다만 무엇을 보고 듣는지는 전적으로 '
        '사용자 본인의 선택이며 책임입니다. 꾸란 낭송, 강연, 나쉬드, 그리고 선에 더 가까이 '
        '이끄는 지식처럼 유익한 내용에 사용하시기를 권합니다.',
    continueLabel: '계속',
    neverLabel: '다시 표시하지 않기',
    settingsHint: '설정 · 화면 모양에서 이 알림을 다시 켤 수 있습니다.',
  ),
];

/// The text for a tag, falling back to English.
ReminderText reminderFor(String tag) {
  for (final t in reminderTexts) {
    if (t.tag == tag) return t;
  }
  // A system locale like `pt_BR` or `zh-Hans-CN` still has a base language.
  final base = tag.toLowerCase().split(RegExp('[-_]')).first;
  for (final t in reminderTexts) {
    if (t.tag == base) return t;
  }
  return reminderTexts.first;
}

/// The language to open on: the stored choice, then the system locale, then
/// English.
String reminderLanguageFor(String stored, String? systemLocale) {
  if (stored.isNotEmpty) {
    for (final t in reminderTexts) {
      if (t.tag == stored) return stored;
    }
  }
  if (systemLocale != null && systemLocale.isNotEmpty) {
    final match = reminderFor(systemLocale);
    if (match.tag == systemLocale ||
        systemLocale.toLowerCase().startsWith(match.tag)) {
      return match.tag;
    }
  }
  return 'en';
}
