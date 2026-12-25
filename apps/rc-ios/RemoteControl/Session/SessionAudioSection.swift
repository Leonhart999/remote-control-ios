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
                Toggle(isOn: lossless) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.tr("无损 PCM", "Lossless PCM"))
                        Text(
                            model.audio.lossless
                                ? model.tr("未压缩直传，音质无损，局域网推荐（约 1.5 Mbps）", "Uncompressed audio, best for LAN (~1.5 Mbps)")
                                : model.tr("低延迟 Opus 编码，省流量且抗抖动，移动网络推荐", "Low-latency Opus, bandwidth-friendly for WAN")
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
                Picker(model.tr("声道", "Channels"), selection: channels) {
                    Text(model.tr("立体声", "Stereo")).tag(2)
                    Text(model.tr("单声道", "Mono")).tag(1)
                }
            } else {
                Button(model.tr("启用电脑声音", "Enable Computer Audio")) { model.setAudioEnabled(true) }
            }
        } header: {
            HStack {
                Text(model.tr("声音", "Audio"))
                if model.audioEnabled {
                    Spacer()
                    Text(sampleRateLabel)
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.14), in: Capsule())
                }
            }
        } footer: {
            Text(model.audioEnabled ? model.audio.statusSummary : model.tr("未启用声音传回；仍可调节电脑音量。", "Audio stream off; you can still adjust computer volume."))
        }
    }

    private var sampleRateLabel: String {
        let hz = model.audio.activeRateHz > 0 ? model.audio.activeRateHz : 48000
        if hz % 1000 == 0 {
            return "\(hz / 1000) kHz"
        }
        return String(format: "%.1f kHz", Double(hz) / 1000.0)
    }

    private var lossless: Binding<Bool> {
        Binding(get: { model.audio.lossless }, set: { model.setAudioOptions(lossless: $0, channels: model.audio.channels) })
    }

    private var channels: Binding<Int> {
        Binding(get: { model.audio.channels }, set: { model.setAudioOptions(lossless: model.audio.lossless, channels: $0) })
    }
}
