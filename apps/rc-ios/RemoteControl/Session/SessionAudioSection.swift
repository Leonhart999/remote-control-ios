import SwiftUI

struct SessionAudioSection: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Section {
            SessionVolumeSlider(
                title: model.tr("电脑扬声器", "Host Speaker"),
                volume: model.audio.hostVolume,
                active: model.audio.hostVolume > 0,
                systemImage: "speaker.wave.2.fill",
                mutedSystemImage: "speaker.slash.fill",
                onMute: model.toggleHostAudioMute,
                onSetVolume: model.setHostAudioVolume
            )
            if model.audioEnabled {
                SessionVolumeSlider(
                    title: model.tr("传回本机", "This Device"),
                    volume: model.audio.displayVolume,
                    active: model.audio.isAudible,
                    systemImage: "iphone",
                    mutedSystemImage: "iphone.slash",
                    onMute: model.toggleStreamAudio,
                    onSetVolume: model.setAudioVolume
                )
                Toggle(model.tr("无损 PCM", "Lossless PCM"), isOn: lossless)
                Picker(model.tr("声道", "Channels"), selection: channels) {
                    Text(model.tr("单声道", "Mono")).tag(1)
                    Text(model.tr("立体声", "Stereo")).tag(2)
                }
            } else {
                Button(model.tr("启用电脑声音", "Enable Computer Audio")) { model.setAudioEnabled(true) }
            }
        } header: {
            Text(model.tr("声音", "Audio"))
        } footer: {
            Text(model.audioEnabled ? model.audio.statusSummary : model.tr("未启用声音传回；仍可调节电脑音量。", "Audio stream off; you can still adjust computer volume."))
        }
    }

    private var lossless: Binding<Bool> {
        Binding(get: { model.audio.lossless }, set: { model.setAudioOptions(lossless: $0, channels: model.audio.channels) })
    }

    private var channels: Binding<Int> {
        Binding(get: { model.audio.channels }, set: { model.setAudioOptions(lossless: model.audio.lossless, channels: $0) })
    }
}
