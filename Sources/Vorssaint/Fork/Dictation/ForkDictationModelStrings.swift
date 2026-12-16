// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Martial

import Foundation

/// The words of the "Models on this Mac" list on the Dictation page.
struct ForkDictationModelStrings {
    let modelsTitle: String
    let modelsCaption: String
    let engineAutoCaption: String
    let ultraCaption: String
    let cohereCaption: String
    let cohereLanguagesCaption: String
    let ultraAttribution: String
    let cohereAttribution: String

    static var current: ForkDictationModelStrings { strings(L10n.shared.language) }

    /// The engine's name on its own, the same in every language.
    static func name(of kind: ForkDictationEngineKind, text: ForkDictationStrings) -> String {
        switch kind {
        case .parakeet: return text.parakeetTitle
        case .parakeetUltra: return "Parakeet Ultra"
        case .cohere: return "Cohere Nano"
        case .apple: return text.engineApple
        }
    }

    /// "Parakeet Ultra, on this Mac": the Parakeet option's words with the
    /// model's name in place of Parakeet's.
    static func option(for kind: ForkDictationEngineKind, text: ForkDictationStrings) -> String {
        switch kind {
        case .apple: return text.engineApple
        case .parakeet: return text.engineParakeet
        case .parakeetUltra, .cohere:
            return text.engineParakeet.replacingOccurrences(of: text.parakeetTitle, with: name(of: kind, text: text))
        }
    }

    static func strings(_ language: AppLanguage) -> ForkDictationModelStrings {
        switch language {
        case .enUS: return .enUS
        case .ptBR: return .ptBR
        case .tr: return .tr
        case .ru: return .ru
        case .es: return .es
        case .sk: return .sk
        case .de: return .de
        case .fr: return .fr
        case .it: return .it
        case .ja: return .ja
        case .ko: return .ko
        case .uk: return .uk
        case .zhHans: return .zhHans
        case .zhTW: return .zhTW
        case .zhHK: return .zhHK
        case .nl, .cs, .ca: return strings(language.forkFallback)
        }
    }
}

extension ForkDictationModelStrings {
    static let enUS = ForkDictationModelStrings(
        modelsTitle: "Speech Models on This Mac",
        modelsCaption: "Each model downloads once, then works offline. Download one, then pick it as the engine above to try it.",
        engineAutoCaption: "The best model installed that knows the language (Cohere Nano, then Parakeet Ultra, then Parakeet), otherwise Apple.",
        ultraCaption: "Parakeet, retrained: same speed, same languages, about a quarter fewer mistakes, and it no longer slips into English.",
        cohereCaption: "The most accurate: cleaner sentences and punctuation, names recognized better. Uses more memory while dictating (about 1.3 GB).",
        cohereLanguagesCaption: "14 languages: Arabic, Chinese, Dutch, English, French, German, Greek, Italian, Japanese, Korean, Polish, Portuguese, Spanish, Vietnamese.",
        ultraAttribution: "Parakeet Ultra by Moondream, from NVIDIA’s Parakeet TDT 0.6B v3, under the CC BY 4.0 license.",
        cohereAttribution: "Cohere Transcribe 2.0 Nano by Cohere, under the Apache 2.0 license.")

    static let ptBR = ForkDictationModelStrings(
        modelsTitle: "Modelos de voz neste Mac",
        modelsCaption: "Cada modelo é baixado uma vez e funciona offline. Baixe um e escolha-o como mecanismo acima para testá-lo.",
        engineAutoCaption: "O melhor modelo instalado que conhece o idioma (Cohere Nano, depois Parakeet Ultra, depois Parakeet); senão, Apple.",
        ultraCaption: "Parakeet retreinado: mesma velocidade, mesmos idiomas, cerca de um quarto a menos de erros e não escorrega mais para o inglês.",
        cohereCaption: "O mais preciso: frases e pontuação mais limpas, nomes melhor reconhecidos. Usa mais memória ao ditar (cerca de 1,3 GB).",
        cohereLanguagesCaption: "14 idiomas: alemão, árabe, chinês, coreano, espanhol, francês, grego, holandês, inglês, italiano, japonês, polonês, português, vietnamita.",
        ultraAttribution: "Parakeet Ultra da Moondream, a partir do Parakeet TDT 0.6B v3 da NVIDIA, sob a licença CC BY 4.0.",
        cohereAttribution: "Cohere Transcribe 2.0 Nano da Cohere, sob a licença Apache 2.0.")

    static let tr = ForkDictationModelStrings(
        modelsTitle: "Bu Mac’teki konuşma modelleri",
        modelsCaption: "Her model bir kez indirilir, sonra çevrimdışı çalışır. Denemek için birini indirip yukarıda motor olarak seçin.",
        engineAutoCaption: "Dili bilen en iyi kurulu model (önce Cohere Nano, sonra Parakeet Ultra, sonra Parakeet), yoksa Apple.",
        ultraCaption: "Yeniden eğitilmiş Parakeet: aynı hız, aynı diller, yaklaşık dörtte bir daha az hata ve artık İngilizceye kaymıyor.",
        cohereCaption: "En doğrusu: daha temiz cümleler ve noktalama, adları daha iyi tanır. Dikte sırasında daha fazla bellek kullanır (yaklaşık 1,3 GB).",
        cohereLanguagesCaption: "14 dil: Almanca, Arapça, Çince, Felemenkçe, Fransızca, İngilizce, İspanyolca, İtalyanca, Japonca, Korece, Lehçe, Portekizce, Vietnamca, Yunanca.",
        ultraAttribution: "Moondream’in Parakeet Ultra’sı, NVIDIA’nın Parakeet TDT 0.6B v3 modelinden, CC BY 4.0 lisansıyla.",
        cohereAttribution: "Cohere’in Cohere Transcribe 2.0 Nano modeli, Apache 2.0 lisansıyla.")

    static let ru = ForkDictationModelStrings(
        modelsTitle: "Речевые модели на этом Mac",
        modelsCaption: "Каждая модель загружается один раз и работает без сети. Загрузите модель и выберите её движком выше, чтобы попробовать.",
        engineAutoCaption: "Лучшая установленная модель, знающая язык (Cohere Nano, затем Parakeet Ultra, затем Parakeet), иначе Apple.",
        ultraCaption: "Дообученный Parakeet: та же скорость и те же языки, примерно на четверть меньше ошибок, и он больше не сбивается на английский.",
        cohereCaption: "Самая точная: более чистые фразы и пунктуация, лучше узнаёт имена. Во время диктовки занимает больше памяти (около 1,3 ГБ).",
        cohereLanguagesCaption: "14 языков: английский, арабский, вьетнамский, голландский, греческий, испанский, итальянский, китайский, корейский, немецкий, польский, португальский, французский, японский.",
        ultraAttribution: "Parakeet Ultra от Moondream на основе Parakeet TDT 0.6B v3 от NVIDIA, по лицензии CC BY 4.0.",
        cohereAttribution: "Cohere Transcribe 2.0 Nano от Cohere, по лицензии Apache 2.0.")

    static let es = ForkDictationModelStrings(
        modelsTitle: "Modelos de voz en este Mac",
        modelsCaption: "Cada modelo se descarga una vez y funciona sin conexión. Descarga uno y elígelo como motor arriba para probarlo.",
        engineAutoCaption: "El mejor modelo instalado que conozca el idioma (Cohere Nano, luego Parakeet Ultra, luego Parakeet); si no, Apple.",
        ultraCaption: "Parakeet reentrenado: misma velocidad, mismos idiomas, alrededor de un cuarto menos de errores y ya no se pasa al inglés.",
        cohereCaption: "El más preciso: frases y puntuación más limpias, reconoce mejor los nombres. Usa más memoria al dictar (unos 1,3 GB).",
        cohereLanguagesCaption: "14 idiomas: alemán, árabe, chino, coreano, español, francés, griego, inglés, italiano, japonés, neerlandés, polaco, portugués, vietnamita.",
        ultraAttribution: "Parakeet Ultra de Moondream, a partir de Parakeet TDT 0.6B v3 de NVIDIA, con licencia CC BY 4.0.",
        cohereAttribution: "Cohere Transcribe 2.0 Nano de Cohere, con licencia Apache 2.0.")

    static let sk = ForkDictationModelStrings(
        modelsTitle: "Rečové modely na tomto Macu",
        modelsCaption: "Každý model sa stiahne raz a potom funguje offline. Stiahnite si ho a na vyskúšanie ho vyberte vyššie ako modul.",
        engineAutoCaption: "Najlepší nainštalovaný model, ktorý pozná jazyk (Cohere Nano, potom Parakeet Ultra, potom Parakeet), inak Apple.",
        ultraCaption: "Pretrénovaný Parakeet: rovnaká rýchlosť, rovnaké jazyky, asi o štvrtinu menej chýb a už neskĺzava do angličtiny.",
        cohereCaption: "Najpresnejší: čistejšie vety a interpunkcia, lepšie rozpoznáva mená. Pri diktovaní používa viac pamäte (asi 1,3 GB).",
        cohereLanguagesCaption: "14 jazykov: angličtina, arabčina, čínština, francúzština, gréčtina, holandčina, japončina, kórejčina, nemčina, poľština, portugalčina, španielčina, taliančina, vietnamčina.",
        ultraAttribution: "Parakeet Ultra od Moondream, z modelu Parakeet TDT 0.6B v3 od NVIDIA, pod licenciou CC BY 4.0.",
        cohereAttribution: "Cohere Transcribe 2.0 Nano od Cohere, pod licenciou Apache 2.0.")

    static let de = ForkDictationModelStrings(
        modelsTitle: "Sprachmodelle auf diesem Mac",
        modelsCaption: "Jedes Modell wird einmal geladen und arbeitet dann offline. Lade eines und wähle es oben als Engine, um es auszuprobieren.",
        engineAutoCaption: "Das beste installierte Modell, das die Sprache kennt (Cohere Nano, dann Parakeet Ultra, dann Parakeet), sonst Apple.",
        ultraCaption: "Nachtrainiertes Parakeet: gleiches Tempo, gleiche Sprachen, etwa ein Viertel weniger Fehler, und es rutscht nicht mehr ins Englische.",
        cohereCaption: "Das genaueste: sauberere Sätze und Satzzeichen, erkennt Namen besser. Braucht beim Diktieren mehr Speicher (etwa 1,3 GB).",
        cohereLanguagesCaption: "14 Sprachen: Arabisch, Chinesisch, Deutsch, Englisch, Französisch, Griechisch, Italienisch, Japanisch, Koreanisch, Niederländisch, Polnisch, Portugiesisch, Spanisch, Vietnamesisch.",
        ultraAttribution: "Parakeet Ultra von Moondream, auf Basis von NVIDIAs Parakeet TDT 0.6B v3, unter der Lizenz CC BY 4.0.",
        cohereAttribution: "Cohere Transcribe 2.0 Nano von Cohere, unter der Lizenz Apache 2.0.")

    static let fr = ForkDictationModelStrings(
        modelsTitle: "Modèles de voix sur ce Mac",
        modelsCaption: "Chaque modèle se télécharge une fois, puis marche hors ligne. Téléchargez-en un, puis choisissez-le comme moteur plus haut pour l’essayer.",
        engineAutoCaption: "Le meilleur modèle installé qui connaît la langue (Cohere Nano, puis Parakeet Ultra, puis Parakeet), sinon Apple.",
        ultraCaption: "Parakeet réentraîné : même vitesse, mêmes langues, environ un quart d’erreurs en moins, et il ne bascule plus en anglais.",
        cohereCaption: "Le plus précis : phrases et ponctuation plus propres, noms mieux reconnus. Prend plus de mémoire pendant la dictée (environ 1,3 Go).",
        cohereLanguagesCaption: "14 langues : allemand, anglais, arabe, chinois, coréen, espagnol, français, grec, italien, japonais, néerlandais, polonais, portugais, vietnamien.",
        ultraAttribution: "Parakeet Ultra de Moondream, tiré de Parakeet TDT 0.6B v3 de NVIDIA, sous licence CC BY 4.0.",
        cohereAttribution: "Cohere Transcribe 2.0 Nano de Cohere, sous licence Apache 2.0.")

    static let it = ForkDictationModelStrings(
        modelsTitle: "Modelli vocali su questo Mac",
        modelsCaption: "Ogni modello si scarica una volta e poi funziona offline. Scaricane uno e sceglilo come motore qui sopra per provarlo.",
        engineAutoCaption: "Il miglior modello installato che conosce la lingua (Cohere Nano, poi Parakeet Ultra, poi Parakeet), altrimenti Apple.",
        ultraCaption: "Parakeet riaddestrato: stessa velocità, stesse lingue, circa un quarto di errori in meno, e non scivola più nell’inglese.",
        cohereCaption: "Il più preciso: frasi e punteggiatura più pulite, riconosce meglio i nomi. Usa più memoria durante la dettatura (circa 1,3 GB).",
        cohereLanguagesCaption: "14 lingue: arabo, cinese, coreano, francese, giapponese, greco, inglese, italiano, olandese, polacco, portoghese, spagnolo, tedesco, vietnamita.",
        ultraAttribution: "Parakeet Ultra di Moondream, derivato da Parakeet TDT 0.6B v3 di NVIDIA, con licenza CC BY 4.0.",
        cohereAttribution: "Cohere Transcribe 2.0 Nano di Cohere, con licenza Apache 2.0.")

    static let ja = ForkDictationModelStrings(
        modelsTitle: "このMacの音声モデル",
        modelsCaption: "各モデルは一度ダウンロードすればオフラインで動作します。ダウンロードしたら、上でエンジンとして選んで試してください。",
        engineAutoCaption: "言語に対応する、インストール済みの最良のモデル（Cohere Nano、次にParakeet Ultra、次にParakeet）。なければApple。",
        ultraCaption: "再学習したParakeet：速さも言語も同じで、誤りが約4分の1減り、英語にそれることもなくなりました。",
        cohereCaption: "最も正確：文と句読点がより整い、固有名詞もよく認識します。音声入力中はより多くのメモリを使います（約1.3 GB）。",
        cohereLanguagesCaption: "14言語：アラビア語、イタリア語、英語、オランダ語、韓国語、ギリシャ語、スペイン語、中国語、ドイツ語、日本語、フランス語、ベトナム語、ポーランド語、ポルトガル語。",
        ultraAttribution: "Parakeet Ultra（Moondream、NVIDIAのParakeet TDT 0.6B v3をもとに作成）、CC BY 4.0ライセンス。",
        cohereAttribution: "Cohere Transcribe 2.0 Nano（Cohere）、Apache 2.0ライセンス。")

    static let ko = ForkDictationModelStrings(
        modelsTitle: "이 Mac의 음성 모델",
        modelsCaption: "각 모델은 한 번 다운로드하면 오프라인으로 작동합니다. 다운로드한 다음 위에서 엔진으로 선택해 사용해 보세요.",
        engineAutoCaption: "언어를 지원하는 설치된 최상의 모델(Cohere Nano, 그다음 Parakeet Ultra, 그다음 Parakeet), 없으면 Apple.",
        ultraCaption: "재학습한 Parakeet: 속도와 언어는 같고 오류는 약 4분의 1 줄었으며, 더 이상 영어로 새지 않습니다.",
        cohereCaption: "가장 정확함: 문장과 문장 부호가 더 깔끔하고 이름을 더 잘 인식합니다. 받아쓰는 동안 메모리를 더 씁니다(약 1.3GB).",
        cohereLanguagesCaption: "14개 언어: 그리스어, 네덜란드어, 독일어, 베트남어, 스페인어, 아랍어, 영어, 이탈리아어, 일본어, 중국어, 포르투갈어, 폴란드어, 프랑스어, 한국어.",
        ultraAttribution: "Moondream의 Parakeet Ultra, NVIDIA Parakeet TDT 0.6B v3 기반, CC BY 4.0 라이선스.",
        cohereAttribution: "Cohere의 Cohere Transcribe 2.0 Nano, Apache 2.0 라이선스.")

    static let uk = ForkDictationModelStrings(
        modelsTitle: "Мовні моделі на цьому Mac",
        modelsCaption: "Кожна модель завантажується один раз і далі працює без мережі. Завантажте модель і виберіть її рушієм вище, щоб спробувати.",
        engineAutoCaption: "Найкраща встановлена модель, що знає мову (Cohere Nano, потім Parakeet Ultra, потім Parakeet), інакше Apple.",
        ultraCaption: "Донавчений Parakeet: та сама швидкість і ті самі мови, приблизно на чверть менше помилок, і він більше не збивається на англійську.",
        cohereCaption: "Найточніша: чистіші речення й пунктуація, краще розпізнає імена. Під час диктування займає більше пам’яті (близько 1,3 ГБ).",
        cohereLanguagesCaption: "14 мов: англійська, арабська, в’єтнамська, грецька, іспанська, італійська, китайська, корейська, німецька, нідерландська, польська, португальська, французька, японська.",
        ultraAttribution: "Parakeet Ultra від Moondream на основі Parakeet TDT 0.6B v3 від NVIDIA, за ліцензією CC BY 4.0.",
        cohereAttribution: "Cohere Transcribe 2.0 Nano від Cohere, за ліцензією Apache 2.0.")

    static let zhHans = ForkDictationModelStrings(
        modelsTitle: "这台 Mac 上的语音模型",
        modelsCaption: "每个模型只需下载一次，之后可离线使用。下载后，在上方将其选为引擎即可试用。",
        engineAutoCaption: "使用已安装且支持该语言的最佳模型（先 Cohere Nano，再 Parakeet Ultra，再 Parakeet），否则使用 Apple。",
        ultraCaption: "重新训练的 Parakeet：速度和语言相同，错误减少约四分之一，也不再滑向英语。",
        cohereCaption: "最准确：句子和标点更干净，名字识别更好。听写时占用更多内存（约 1.3 GB）。",
        cohereLanguagesCaption: "14 种语言：中文、英语、法语、德语、西班牙语、意大利语、葡萄牙语、荷兰语、波兰语、希腊语、阿拉伯语、日语、韩语、越南语。",
        ultraAttribution: "Moondream 的 Parakeet Ultra，基于 NVIDIA 的 Parakeet TDT 0.6B v3，采用 CC BY 4.0 许可。",
        cohereAttribution: "Cohere 的 Cohere Transcribe 2.0 Nano，采用 Apache 2.0 许可。")

    static let zhTW = ForkDictationModelStrings(
        modelsTitle: "這台 Mac 上的語音模型",
        modelsCaption: "每個模型只需下載一次，之後可離線使用。下載後，在上方將其選為引擎即可試用。",
        engineAutoCaption: "使用已安裝且支援該語言的最佳模型（先 Cohere Nano，再 Parakeet Ultra，再 Parakeet），否則使用 Apple。",
        ultraCaption: "重新訓練的 Parakeet：速度和語言相同，錯誤減少約四分之一，也不再滑向英文。",
        cohereCaption: "最準確：句子和標點更乾淨，名字辨識更好。聽寫時佔用更多記憶體（約 1.3 GB）。",
        cohereLanguagesCaption: "14 種語言：中文、英文、法文、德文、西班牙文、義大利文、葡萄牙文、荷蘭文、波蘭文、希臘文、阿拉伯文、日文、韓文、越南文。",
        ultraAttribution: "Moondream 的 Parakeet Ultra，以 NVIDIA 的 Parakeet TDT 0.6B v3 為基礎，採用 CC BY 4.0 授權。",
        cohereAttribution: "Cohere 的 Cohere Transcribe 2.0 Nano，採用 Apache 2.0 授權。")

    static let zhHK = ForkDictationModelStrings(
        modelsTitle: "這部 Mac 上的語音模型",
        modelsCaption: "每個模型只需下載一次，之後可離線使用。下載後，在上方將其選為引擎即可試用。",
        engineAutoCaption: "使用已安裝且支援該語言的最佳模型（先 Cohere Nano，再 Parakeet Ultra，再 Parakeet），否則使用 Apple。",
        ultraCaption: "重新訓練的 Parakeet：速度和語言相同，錯誤減少約四分之一，亦不再滑向英文。",
        cohereCaption: "最準確：句子和標點更乾淨，名字辨識更好。聽寫時佔用更多記憶體（約 1.3 GB）。",
        cohereLanguagesCaption: "14 種語言：中文、英文、法文、德文、西班牙文、意大利文、葡萄牙文、荷蘭文、波蘭文、希臘文、阿拉伯文、日文、韓文、越南文。",
        ultraAttribution: "Moondream 的 Parakeet Ultra，以 NVIDIA 的 Parakeet TDT 0.6B v3 為基礎，採用 CC BY 4.0 授權。",
        cohereAttribution: "Cohere 的 Cohere Transcribe 2.0 Nano，採用 Apache 2.0 授權。")
}
