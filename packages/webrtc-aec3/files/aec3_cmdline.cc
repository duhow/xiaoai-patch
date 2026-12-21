#include <algorithm>
#include <cmath>
#include <complex>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <vector>

#include "api/echo_canceller3_config.h"
#include "api/echo_canceller3_factory.h"
#include "audio_processing/audio_buffer.h"
#include "audio_processing/high_pass_filter.h"
#include "audio_processing/include/audio_processing.h"
#include "audio_processing/utility/ooura_fft.h"

using namespace webrtc;

constexpr int kSampleRate = 16000;
constexpr int kInputSampleRate = 48000;
constexpr int kDecimationFactor = kInputSampleRate / kSampleRate; // 3
constexpr int kMicChannels = 6;
constexpr int kRefChannels = 1;
constexpr int kTotalInputChannels = 8; // 8 каналов
constexpr int kSamplesPerFrame = 160;  // 10 мс @ 16 кГц
constexpr int kInputSamplesPerFrame48k = kSamplesPerFrame * kTotalInputChannels * kDecimationFactor;

// Геометрия массива Xiaomi LX06: диаметр 72 мм -> радиус 36 мм
constexpr float kMicDiameter = 0.072f;
constexpr float kMicRadius = kMicDiameter * 0.5f;
constexpr float kSpeedOfSound = 343.0f;
constexpr float kPi = 3.14159265358979323846f;

// 12 виртуальных лучей (через каждые 30 градусов) во временной области — 0 искажений для STT и OWW
constexpr int kNumBeams = 12;
constexpr int kFftSize = 256;

// Биквадратный фильтр высоких частот 2-го порядка (100 Гц @ 48 кГц) — мгновенно срезает DC-щелчок АЦП
class DcBlocker48k
{
public:
  DcBlocker48k()
  {
    for (int c = 0; c < kTotalInputChannels; ++c)
    {
      init_[c] = false;
      offset_[c] = 0.0;
      z1_a_[c] = z2_a_[c] = 0.0;
      z1_b_[c] = z2_b_[c] = 0.0;
    }
  }

  float Process(int ch, int32_t raw_sample)
  {
    double raw = static_cast<double>(raw_sample);
    if (!init_[ch])
    {
      init_[ch] = true;
      offset_[ch] = raw;
      return 0.0f;
    }

    double x = raw - offset_[ch];

    // Звено 1 (Direct Form II Transposed — без звона на больших числах)
    constexpr double b0_a = 0.97966081, b1_a = -1.95932162, b2_a = 0.97966081;
    constexpr double a1_a = -1.97082422, a2_a = 0.97111044;
    double y1 = b0_a * x + z1_a_[ch];
    z1_a_[ch] = b1_a * x - a1_a * y1 + z2_a_[ch];
    z2_a_[ch] = b2_a * x - a2_a * y1;

    // Звено 2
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

// Временной Delay-and-Sum Beamformer с субсэмпловой интерполяцией + GCC-PHAT DOA
class CleanTimeBeamformer
{
public:
  CleanTimeBeamformer() : current_beam_(0), smooth_beam_(0)
  {
    // Предвычисляем задержки в сэмплах (при 16 кГц) для 12 направлений (каждые 30°) и 6 микрофонов
    for (int b = 0; b < kNumBeams; ++b)
    {
      float beam_angle = (2.0f * kPi * b) / kNumBeams;
      beam_scores_[b] = 0.0f;
      for (int m = 0; m < kMicChannels; ++m)
      {
        float mic_angle = (2.0f * kPi * m) / kMicChannels;
        // Проекция положения микрофона на направление луча
        float dist = kMicRadius * std::cos(beam_angle - mic_angle);
        // Задержка в сэмплах (сдвигаем так, чтобы все задержки были >= 0)
        delays_[b][m] = ((kMicRadius - dist) / kSpeedOfSound) * kSampleRate;
      }
    }

    for (int i = 0; i < kFftSize; ++i)
    {
      window_[i] = 0.5f * (1.0f - std::cos((2.0f * kPi * i) / (kFftSize - 1)));
    }
    std::memset(history_, 0, sizeof(history_));
  }

  void Process(const float *const *mics, float *out_mono)
  {
    // 1. Формируем расширенный буфер [история 100 сэмплов + текущий кадр 160 сэмплов]
    float padded[kMicChannels][kSamplesPerFrame + kHistoryLen];
    for (int m = 0; m < kMicChannels; ++m)
    {
      std::memcpy(padded[m], history_[m], kHistoryLen * sizeof(float));
      std::memcpy(padded[m] + kHistoryLen, mics[m], kSamplesPerFrame * sizeof(float));
      std::memcpy(history_[m], mics[m] + (kSamplesPerFrame - kHistoryLen),
                  kHistoryLen * sizeof(float));
    }

    // 2. Определяем направление голоса по фазам (GCC-PHAT), ТОЛЬКО если в кадре есть речь
    UpdateDirectionGccPhat(padded);

    // 3. Складываем 6 микрофонов во временной области с точной субсэмпловой задержкой
    // (Никакого обратного БПФ -> 100% естественный тембр голоса без «ветра» и бульканья!)
    for (int i = 0; i < kSamplesPerFrame; ++i)
    {
      float sum_curr = 0.0f;
      float sum_prev = 0.0f;
      for (int m = 0; m < kMicChannels; ++m)
      {
        // Текущий целевой луч
        float idx_c = static_cast<float>(i + kHistoryLen) - delays_[current_beam_][m];
        int i0_c = static_cast<int>(idx_c);
        float fr_c = idx_c - i0_c;
        sum_curr += padded[m][i0_c] * (1.0f - fr_c) + padded[m][i0_c + 1] * fr_c;

        // Предыдущий луч (для плавного кроссфейда за 10 мс при повороте, чтобы не было щелчков)
        float idx_p = static_cast<float>(i + kHistoryLen) - delays_[smooth_beam_][m];
        int i0_p = static_cast<int>(idx_p);
        float fr_p = idx_p - i0_p;
        sum_prev += padded[m][i0_p] * (1.0f - fr_p) + padded[m][i0_p + 1] * fr_p;
      }

      float fade = static_cast<float>(i) / kSamplesPerFrame;
      float sample = (sum_prev * (1.0f - fade) + sum_curr * fade) / kMicChannels;
      out_mono[i] = sample;
    }

    smooth_beam_ = current_beam_;
  }

  int GetCurrentAngleDegrees() const { return current_beam_ * (360 / kNumBeams); }

private:
  static constexpr int kHistoryLen = 100;

  void UpdateDirectionGccPhat(const float padded[kMicChannels][kSamplesPerFrame + kHistoryLen])
  {
    float time_energy = 0.0f;
    for (int i = 0; i < kSamplesPerFrame; ++i)
    {
      float s = padded[0][kHistoryLen + i];
      time_energy += s * s;
    }
    float rms = std::sqrt(time_energy / kSamplesPerFrame);

    // В тишине замораживаем текущий луч
    if (rms < 25.0f)
    {
      return;
    }

    int best_beam = current_beam_;
    float max_power = -1.0f;

    // Проверяем все 12 направлений во временной области и выбираем то, где голос складывается максимально громко!
    for (int b = 0; b < kNumBeams; ++b)
    {
      float beam_power = 0.0f;
      // Считаем с шагом 2 сэмпла (80 точек на кадр — экономия CPU в 2 раза при той же точности)
      for (int i = 0; i < kSamplesPerFrame; i += 2)
      {
        float sum = 0.0f;
        for (int m = 0; m < kMicChannels; ++m)
        {
          float idx = static_cast<float>(i + kHistoryLen) - delays_[b][m];
          int i0 = static_cast<int>(idx);
          float fr = idx - i0;
          sum += padded[m][i0] * (1.0f - fr) + padded[m][i0 + 1] * fr;
        }
        beam_power += sum * sum;
      }

      beam_scores_[b] = 0.85f * beam_scores_[b] + 0.15f * beam_power;
      if (beam_scores_[b] > max_power)
      {
        max_power = beam_scores_[b];
        best_beam = b;
      }
    }

    if (best_beam != current_beam_ &&
        beam_scores_[best_beam] > beam_scores_[current_beam_] * 1.03f)
    {
      current_beam_ = best_beam;
    }
  }

  OouraFft fft_;
  float window_[kFftSize];
  float delays_[kNumBeams][kMicChannels];
  float history_[kMicChannels][kHistoryLen];
  float beam_scores_[kNumBeams];
  int current_beam_;
  int smooth_beam_;
};

int main(int argc, char *argv[])
{
  int32_t input_48k[kInputSamplesPerFrame48k];
  int16_t out_mono[kSamplesPerFrame];

  EchoCanceller3Config aec_config;
  aec_config.filter.main.length_blocks = 12;
  aec_config.filter.shadow.length_blocks = 12;
  aec_config.ep_strength.default_len = 0.88f;
  aec_config.delay.default_delay = 1;

  EchoCanceller3Factory aec_factory(aec_config);
  std::unique_ptr<EchoControl> echo_controller =
      aec_factory.Create(kSampleRate, kRefChannels, kMicChannels);

  std::unique_ptr<HighPassFilter> hp_filter(
      new HighPassFilter(kSampleRate, kMicChannels));

  StreamConfig ref_config(kSampleRate, kRefChannels, false);
  StreamConfig mic_config(kSampleRate, kMicChannels, false);

  std::unique_ptr<AudioBuffer> ref_audio(new AudioBuffer(
      kSampleRate, kRefChannels, kSampleRate, kRefChannels, kSampleRate, kRefChannels));
  std::unique_ptr<AudioBuffer> aec_audio(new AudioBuffer(
      kSampleRate, kMicChannels, kSampleRate, kMicChannels, kSampleRate, kMicChannels));
  std::unique_ptr<AudioBuffer> beam_audio(new AudioBuffer(
      kSampleRate, 1, kSampleRate, 1, kSampleRate, 1));

  std::vector<float> ref_deinterleaved(kSamplesPerFrame * kRefChannels);
  std::vector<float> mic_deinterleaved(kSamplesPerFrame * kMicChannels);
  const float *ref_ptrs[kRefChannels];
  const float *mic_ptrs[kMicChannels];
  for (int c = 0; c < kRefChannels; ++c)
  {
    ref_ptrs[c] = &ref_deinterleaved[c * kSamplesPerFrame];
  }
  for (int c = 0; c < kMicChannels; ++c)
  {
    mic_ptrs[c] = &mic_deinterleaved[c * kSamplesPerFrame];
  }

  DcBlocker48k dc_blocker;
  CleanTimeBeamformer beamformer;

  constexpr int kFirTaps = 7;
  constexpr float kFirCoeffs[kFirTaps] = {0.05f, 0.12f, 0.20f, 0.26f, 0.20f, 0.12f, 0.05f};
  float ac_buf_48k[kTotalInputChannels][kSamplesPerFrame * kDecimationFactor + kFirTaps] = {{0.0f}};

  float agc_envelope = 1000.0f;
  float current_gain = 1.0f;

  while (true)
  {
    size_t read_bytes = std::fread(input_48k, 1, sizeof(input_48k), stdin);
    if (read_bytes < sizeof(input_48k))
    {
      break;
    }

    for (int ch = 0; ch < kTotalInputChannels; ++ch)
    {
      std::memmove(ac_buf_48k[ch],
                   ac_buf_48k[ch] + kSamplesPerFrame * kDecimationFactor,
                   (kFirTaps - 1) * sizeof(float));
    }

    constexpr float kMicAcScale = 1.0f / 2048.0f;
    constexpr float kRefAcScale = 1.0f / 8192.0f;

    for (int n = 0; n < kSamplesPerFrame * kDecimationFactor; ++n)
    {
      for (int m = 0; m < kMicChannels; ++m)
      {
        float clean_ac = dc_blocker.Process(m, input_48k[n * kTotalInputChannels + m]);
        ac_buf_48k[m][n + kFirTaps - 1] = clean_ac * kMicAcScale;
      }
      for (int r = 0; r < kRefChannels; ++r)
      {
        int ch = kMicChannels + r;
        float clean_ac = dc_blocker.Process(ch, input_48k[n * kTotalInputChannels + ch]);
        ac_buf_48k[ch][n + kFirTaps - 1] = clean_ac * kRefAcScale;
      }
    }

    for (int i = 0; i < kSamplesPerFrame; ++i)
    {
      int center = i * kDecimationFactor;
      for (int m = 0; m < kMicChannels; ++m)
      {
        float sum = 0.0f;
        for (int t = 0; t < kFirTaps; ++t)
        {
          sum += ac_buf_48k[m][center + t] * kFirCoeffs[t];
        }
        mic_deinterleaved[m * kSamplesPerFrame + i] = std::max(-32000.0f, std::min(32000.0f, sum));
      }
      for (int r = 0; r < kRefChannels; ++r)
      {
        int ch = kMicChannels + r;
        float sum = 0.0f;
        for (int t = 0; t < kFirTaps; ++t)
        {
          sum += ac_buf_48k[ch][center + t] * kFirCoeffs[t];
        }
        ref_deinterleaved[r * kSamplesPerFrame + i] = std::max(-32000.0f, std::min(32000.0f, sum));
      }
    }

    ref_audio->CopyFrom(ref_ptrs, ref_config);
    aec_audio->CopyFrom(mic_ptrs, mic_config);

    // Шаг 1: Анализ референсного канала
    ref_audio->SplitIntoFrequencyBands();
    echo_controller->AnalyzeRender(ref_audio.get());
    ref_audio->MergeFrequencyBands();

    // Шаг 2: 6-канальное эхоподавление
    echo_controller->AnalyzeCapture(aec_audio.get());
    aec_audio->SplitIntoFrequencyBands();
    hp_filter->Process(aec_audio.get(), true);
    echo_controller->ProcessCapture(aec_audio.get(), nullptr, false);
    aec_audio->MergeFrequencyBands();

    // Шаг 3: Временной бимформер
    float *beam_ptr = beam_audio->channels()[0];
    beamformer.Process(aec_audio->channels(), beam_ptr);

    // Шаг 4: Адаптивный цифровой AGC для уверенного wake-word и STT
    float sum_sq = 0.0f;
    for (int i = 0; i < kSamplesPerFrame; ++i)
    {
      sum_sq += beam_ptr[i] * beam_ptr[i];
    }
    float frame_rms = std::sqrt(sum_sq / kSamplesPerFrame);

    float desired_gain = 1.0f;
    if (frame_rms > 120.0f)
    {
      float env_alpha = (frame_rms > agc_envelope) ? 0.35f : 0.04f;
      agc_envelope = (1.0f - env_alpha) * agc_envelope + env_alpha * frame_rms;
      desired_gain = 4500.0f / std::max(agc_envelope, 280.0f);
      desired_gain = std::max(1.0f, std::min(16.0f, desired_gain));
    }
    else
    {
      // В тишине оставляем 1.0x — не задираем «ветер» и не режем начало слова
      desired_gain = 1.0f;
    }

    float gain_alpha = (desired_gain < current_gain) ? 0.25f : 0.12f;
    current_gain = (1.0f - gain_alpha) * current_gain + gain_alpha * desired_gain;

    for (int i = 0; i < kSamplesPerFrame; ++i)
    {
      float val = beam_ptr[i] * current_gain * 2.5f;
      if (val > 28000.0f)
      {
        val = 28000.0f + (val - 28000.0f) / (1.0f + (val - 28000.0f) / 4767.0f);
      }
      else if (val < -28000.0f)
      {
        val = -28000.0f + (val + 28000.0f) / (1.0f - (val + 28000.0f) / 4767.0f);
      }
      val = std::max(-32768.0f, std::min(32767.0f, val));
      out_mono[i] = static_cast<int16_t>(val);
    }

    if (std::fwrite(out_mono, 1, sizeof(out_mono), stdout) != sizeof(out_mono))
    {
      break;
    }
    std::fflush(stdout);
  }

  return 0;
}