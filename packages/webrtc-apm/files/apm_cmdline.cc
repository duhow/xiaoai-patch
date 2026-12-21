#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

#include "webrtc/api/audio/audio_processing.h"
#include "webrtc/api/scoped_refptr.h"

using namespace webrtc;

constexpr int kSampleRate = 16000;
constexpr int kInputSampleRate = 48000;
constexpr int kDecimationFactor = kInputSampleRate / kSampleRate; // 3
constexpr int kMicChannels = 6;
constexpr int kTotalInputChannels = 8;
constexpr int kSamplesPerFrame = 160; // 10 мс @ 16 кГц
constexpr int kInputSamplesPerFrame48k = kSamplesPerFrame * kTotalInputChannels * kDecimationFactor;

class DcBlocker48k {
public:
  DcBlocker48k() {
    for (int c = 0; c < kTotalInputChannels; ++c) {
      init_[c] = false;
      offset_[c] = 0.0;
      z1_a_[c] = z2_a_[c] = 0.0;
      z1_b_[c] = z2_b_[c] = 0.0;
    }
  }

  float Process(int ch, int32_t raw_sample) {
    double raw = static_cast<double>(raw_sample);
    if (!init_[ch]) {
      init_[ch] = true;
      offset_[ch] = raw;
      return 0.0f;
    }
    double x = raw - offset_[ch];

    constexpr double b0_a = 0.97966081, b1_a = -1.95932162, b2_a = 0.97966081;
    constexpr double a1_a = -1.97082422, a2_a = 0.97111044;
    double y1 = b0_a * x + z1_a_[ch];
    z1_a_[ch] = b1_a * x - a1_a * y1 + z2_a_[ch];
    z2_a_[ch] = b2_a * x - a2_a * y1;

    constexpr double b0_b = 1.00000000, b1_b = -2.00000000, b2_b = 1.00000000;
    constexpr double a1_b = -1.98827756, a2_b = 0.98856625;
    double y2 = b0_b * y1 + z1_b_[ch];
    z1_b_[ch] = b1_b * y1 - a1_b * y2 + z2_b_[ch];
    z2_b_[ch] = b2_b * y1 - a2_b * y2;

    return static_cast<float>(y2);
  }

private:
  bool init_[kTotalInputChannels];
  double offset_[kTotalInputChannels];
  double z1_a_[kTotalInputChannels], z2_a_[kTotalInputChannels];
  double z1_b_[kTotalInputChannels], z2_b_[kTotalInputChannels];
};

int main(int argc, char *argv[]) {
  int stream_delay_ms = (argc > 1) ? std::atoi(argv[1]) : 2;

  int32_t input_48k[kInputSamplesPerFrame48k];
  int16_t out_mono[kSamplesPerFrame];

  rtc::scoped_refptr<AudioProcessing> apm = AudioProcessingBuilder().Create();
  if (!apm) return 1;

  // Конфигурация исключительно для максимальной точности OpenWakeWord:
  // HPF + 1-канальный AEC3 на круговой сумме 6 микрофонов, без NS и без динамического компрессора
  AudioProcessing::Config apm_config;
  apm_config.high_pass_filter.enabled = true;

  apm_config.echo_canceller.enabled = true;
  apm_config.echo_canceller.mobile_mode = false;

  apm_config.noise_suppression.enabled = false;
  apm_config.gain_controller1.enabled = false;
  apm_config.gain_controller2.enabled = false;

  apm->ApplyConfig(apm_config);

  StreamConfig mono_stream(kSampleRate, 1);

  float mic_mono[kSamplesPerFrame];
  float ref_mono[kSamplesPerFrame];
  float out_buf[kSamplesPerFrame];

  const float *mic_ptrs[1] = {mic_mono};
  const float *ref_ptrs[1] = {ref_mono};
  float *out_ptrs[1] = {out_buf};

  DcBlocker48k dc_blocker;
  constexpr int kFirTaps = 7;
  constexpr float kFirCoeffs[kFirTaps] = {0.05f, 0.12f, 0.20f, 0.26f, 0.20f, 0.12f, 0.05f};
  float ac_buf_48k[kTotalInputChannels][kSamplesPerFrame * kDecimationFactor + kFirTaps] = {{0.0f}};

  while (true) {
    size_t read_bytes = std::fread(input_48k, 1, sizeof(input_48k), stdin);
    if (read_bytes < sizeof(input_48k)) break;

    for (int ch = 0; ch < kTotalInputChannels; ++ch) {
      std::memmove(ac_buf_48k[ch],
                   ac_buf_48k[ch] + kSamplesPerFrame * kDecimationFactor,
                   (kFirTaps - 1) * sizeof(float));
    }

    // Линейный масштаб без клиппинга внутри AEC3
    constexpr float kMicScale = 1.0f / (65536.0f * 2500.0f);
    constexpr float kRefScale = 1.0f / (65536.0f * 2500.0f);

    for (int n = 0; n < kSamplesPerFrame * kDecimationFactor; ++n) {
      for (int m = 0; m < kMicChannels; ++m) {
        ac_buf_48k[m][n + kFirTaps - 1] =
            dc_blocker.Process(m, input_48k[n * kTotalInputChannels + m]) * kMicScale;
      }
      ac_buf_48k[6][n + kFirTaps - 1] =
          dc_blocker.Process(6, input_48k[n * kTotalInputChannels + 6]) * kRefScale;
    }

    for (int i = 0; i < kSamplesPerFrame; ++i) {
      int center = i * kDecimationFactor;
      // Круговая сумма всех 6 микрофонов: 360° без мёртвых зон и без срыва AEC3
      float omni_sum = 0.0f;
      for (int m = 0; m < kMicChannels; ++m) {
        float sum = 0.0f;
        for (int t = 0; t < kFirTaps; ++t) sum += ac_buf_48k[m][center + t] * kFirCoeffs[t];
        omni_sum += sum;
      }
      mic_mono[i] = std::max(-0.98f, std::min(0.98f, omni_sum / kMicChannels));

      float r_sum = 0.0f;
      for (int t = 0; t < kFirTaps; ++t) r_sum += ac_buf_48k[6][center + t] * kFirCoeffs[t];
      ref_mono[i] = std::max(-0.98f, std::min(0.98f, r_sum));
    }

    static int startup_frames = 0;
    if (startup_frames < 25) {
      ++startup_frames;
      std::memset(mic_mono, 0, sizeof(mic_mono));
    }

    apm->ProcessReverseStream(ref_ptrs, mono_stream, mono_stream, const_cast<float *const *>(ref_ptrs));
    apm->set_stream_delay_ms(stream_delay_ms);
    apm->ProcessStream(mic_ptrs, mono_stream, mono_stream, out_ptrs);

    // Чистое линейное усиление 12.0x без компрессора (сохраняет динамику слогов для OpenWakeWord)
    for (int i = 0; i < kSamplesPerFrame; ++i) {
      float val = std::max(-1.0f, std::min(1.0f, out_buf[i] * 12.0f)) * 32767.0f;
      out_mono[i] = static_cast<int16_t>(val);
    }

    if (std::fwrite(out_mono, 1, sizeof(out_mono), stdout) != sizeof(out_mono)) break;
    std::fflush(stdout);
  }

  return 0;
}
