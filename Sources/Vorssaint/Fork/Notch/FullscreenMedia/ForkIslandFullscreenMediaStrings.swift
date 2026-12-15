// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Martial

import Foundation

/// The setting of `ForkIslandFullscreenMedia`, in the app's fifteen languages.
struct ForkIslandFullscreenMediaStrings {
    let title: String
    let caption: String

    static func strings(_ language: AppLanguage) -> ForkIslandFullscreenMediaStrings {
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

extension ForkIslandFullscreenMediaStrings {
    static let enUS = ForkIslandFullscreenMediaStrings(
        title: "Hide what’s playing during a full-screen video",
        caption: "When the app playing a video fills the screen (YouTube, Netflix, Canal+…), the Dynamic Island hides its sound, cover and song notices. Music from another app and every other activity still show.")
    static let ptBR = ForkIslandFullscreenMediaStrings(
        title: "Ocultar o que está tocando durante um vídeo em tela cheia",
        caption: "Quando o app que reproduz um vídeo ocupa a tela inteira (YouTube, Netflix, Canal+…), a Dynamic Island oculta o som, a capa e os avisos de faixa. A música de outro app e todas as outras atividades continuam aparecendo.")
    static let tr = ForkIslandFullscreenMediaStrings(
        title: "Tam ekran videoda çalan içeriği gizle",
        caption: "Video oynatan uygulama ekranı kapladığında (YouTube, Netflix, Canal+…), Dynamic Island sesini, kapağını ve şarkı bildirimlerini gizler. Başka bir uygulamadaki müzik ve diğer tüm etkinlikler görünmeye devam eder.")
    static let ru = ForkIslandFullscreenMediaStrings(
        title: "Скрывать воспроизведение во время видео на весь экран",
        caption: "Когда приложение с видео занимает весь экран (YouTube, Netflix, Canal+…), Dynamic Island скрывает его звук, обложку и уведомления о треке. Музыка из другого приложения и все остальные действия по-прежнему видны.")
    static let es = ForkIslandFullscreenMediaStrings(
        title: "Ocultar lo que suena durante un vídeo a pantalla completa",
        caption: "Cuando la app que reproduce un vídeo ocupa toda la pantalla (YouTube, Netflix, Canal+…), la Dynamic Island oculta su sonido, su portada y los avisos de canción. La música de otra app y las demás actividades siguen visibles.")
    static let sk = ForkIslandFullscreenMediaStrings(
        title: "Skryť prehrávanie počas videa na celej obrazovke",
        caption: "Keď aplikácia prehrávajúca video vyplní obrazovku (YouTube, Netflix, Canal+…), Dynamic Island skryje jej zvuk, obal a oznámenia skladieb. Hudba z inej aplikácie a všetky ostatné aktivity sa zobrazujú ďalej.")
    static let de = ForkIslandFullscreenMediaStrings(
        title: "Wiedergabe bei Videos im Vollbild ausblenden",
        caption: "Füllt die App, die ein Video abspielt, den Bildschirm (YouTube, Netflix, Canal+…), blendet die Dynamic Island Ton, Cover und Titelhinweise aus. Musik aus einer anderen App und alle anderen Aktivitäten bleiben sichtbar.")
    static let fr = ForkIslandFullscreenMediaStrings(
        title: "Masquer la lecture pendant une vidéo en plein écran",
        caption: "Quand l’app qui lit une vidéo occupe tout l’écran (YouTube, Netflix, Canal+…), la Dynamic Island n’affiche ni son son, ni sa pochette, ni les notices de morceau. La musique d’une autre app et toutes les autres activités restent affichées.")
    static let it = ForkIslandFullscreenMediaStrings(
        title: "Nascondi la riproduzione durante un video a schermo intero",
        caption: "Quando l’app che riproduce un video occupa tutto lo schermo (YouTube, Netflix, Canal+…), la Dynamic Island nasconde audio, copertina e avvisi dei brani. La musica di un’altra app e tutte le altre attività restano visibili.")
    static let ja = ForkIslandFullscreenMediaStrings(
        title: "フルスクリーンの動画中は再生中の内容を隠す",
        caption: "動画を再生しているアプリが画面全体に表示されているとき（YouTube、Netflix、Canal+ など）、Dynamic Island はそのサウンド、アートワーク、曲の通知を表示しません。ほかのアプリの音楽やそのほかのアクティビティは引き続き表示されます。")
    static let ko = ForkIslandFullscreenMediaStrings(
        title: "전체 화면 동영상 중 재생 중인 항목 숨기기",
        caption: "동영상을 재생하는 앱이 화면 전체를 채우면(YouTube, Netflix, Canal+ 등) Dynamic Island가 소리, 커버, 곡 알림을 표시하지 않습니다. 다른 앱의 음악과 그 밖의 모든 활동은 계속 표시됩니다.")
    static let uk = ForkIslandFullscreenMediaStrings(
        title: "Приховувати відтворення під час відео на весь екран",
        caption: "Коли застосунок із відео займає весь екран (YouTube, Netflix, Canal+…), Dynamic Island приховує його звук, обкладинку та сповіщення про трек. Музика з іншого застосунку та всі інші дії залишаються видимими.")
    static let zhHans = ForkIslandFullscreenMediaStrings(
        title: "全屏观看视频时隐藏正在播放",
        caption: "当播放视频的 App 占满屏幕时（YouTube、Netflix、Canal+ 等），Dynamic Island 不显示它的声音、封面和歌曲通知。其他 App 的音乐和其他所有活动仍会显示。")
    static let zhTW = ForkIslandFullscreenMediaStrings(
        title: "全螢幕觀看影片時隱藏正在播放",
        caption: "當播放影片的 App 佔滿螢幕時（YouTube、Netflix、Canal+ 等），Dynamic Island 不會顯示它的聲音、封面和歌曲通知。其他 App 的音樂和其他所有活動仍會顯示。")
    static let zhHK = ForkIslandFullscreenMediaStrings(
        title: "全螢幕觀看影片時隱藏正在播放",
        caption: "當播放影片的 App 佔滿螢幕時（YouTube、Netflix、Canal+ 等），Dynamic Island 不會顯示它的聲音、封面和歌曲通知。其他 App 的音樂和其他所有活動仍會顯示。")
}
