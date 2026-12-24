// mww_wake - on-device microWakeWord detector for wyoming-satellite --wake-command.
//
// Reads raw 16 kHz, 16-bit, mono audio on stdin and prints the wake word id
// (the model file name without .tflite) on stdout for every detection.
// Built as one static binary: TensorFlow Lite Micro + the TFLite Micro audio
// frontend (the same feature code pymicro-features / microWakeWord training use).
//
// wyoming-satellite treats EOF on our stdout as a detection, so this program
// never exits on its own: it returns only when stdin is closed, and on a fatal
// setup error it keeps draining stdin instead of exiting.
//
// usage: mww_wake MODEL.json [MODEL.json ...] [--cutoff NAME=0.9 | --cutoff all=0.9] [--debug]
//
// MODEL.json is a microWakeWord v2 manifest (as published for ESPHome):
//   {"model": "alexa.tflite", "micro": {"probability_cutoff": 0.9,
//    "sliding_window_size": 5, "tensor_arena_size": 22348, ...}}
// SPDX-License-Identifier: Apache-2.0

#include <cerrno>
#include <cmath>
#include <csignal>
#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <string>
#include <vector>

#include <unistd.h>

#include "tensorflow/lite/micro/micro_allocator.h"
#include "tensorflow/lite/micro/micro_interpreter.h"
#include "tensorflow/lite/micro/micro_mutable_op_resolver.h"
#include "tensorflow/lite/micro/micro_resource_variable.h"
#include "tensorflow/lite/micro/schema/schema_generated.h"

extern "C" {
#include "tensorflow/lite/experimental/microfrontend/lib/frontend.h"
#include "tensorflow/lite/experimental/microfrontend/lib/frontend_util.h"
}

namespace {

// Feature settings: identical to pymicro-features 2.0.2 (src/micro_features.cpp)
// and ESPHome micro_wake_word, which the published models were trained with.
constexpr int kSampleRate = 16000;
constexpr int kStepMs = 10;
constexpr int kWindowMs = 30;
constexpr int kFeatures = 40;
constexpr int kSamplesPerChunk = kStepMs * (kSampleRate / 1000);  // 160
constexpr int kBytesPerChunk = kSamplesPerChunk * 2;               // 320
constexpr float kFloat32Scale = 0.0390625f;

constexpr size_t kVarArenaSize = 4096;   // resource variables (ESPHome uses 1024)
constexpr int kMaxResourceVars = 20;     // same as ESPHome
constexpr size_t kArenaExtra = 32768;    // headroom over the manifest's ESP32 size

void logf(const char* fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  fputs("mww: ", stderr);
  vfprintf(stderr, fmt, ap);
  fputc('\n', stderr);
  va_end(ap);
  fflush(stderr);
}

// ---- tiny JSON field readers (manifests are flat and machine-written) ----
bool json_string(const std::string& js, const char* key, std::string* out) {
  std::string k = std::string("\"") + key + "\"";
  size_t p = js.find(k);
  if (p == std::string::npos) return false;
  p = js.find(':', p + k.size());
  if (p == std::string::npos) return false;
  p = js.find('"', p);
  if (p == std::string::npos) return false;
  size_t e = js.find('"', p + 1);
  if (e == std::string::npos) return false;
  *out = js.substr(p + 1, e - p - 1);
  return true;
}

bool json_number(const std::string& js, const char* key, double* out) {
  std::string k = std::string("\"") + key + "\"";
  size_t p = js.find(k);
  if (p == std::string::npos) return false;
  p = js.find(':', p + k.size());
  if (p == std::string::npos) return false;
  const char* s = js.c_str() + p + 1;
  char* end = nullptr;
  double v = strtod(s, &end);
  if (end == s) return false;
  *out = v;
  return true;
}

bool read_file(const std::string& path, std::vector<uint8_t>* out) {
  FILE* f = fopen(path.c_str(), "rb");
  if (!f) return false;
  out->clear();
  uint8_t tmp[8192];
  size_t n;
  while ((n = fread(tmp, 1, sizeof(tmp), f)) > 0) out->insert(out->end(), tmp, tmp + n);
  fclose(f);
  return true;
}

std::string dirname_of(const std::string& p) {
  size_t s = p.rfind('/');
  return s == std::string::npos ? std::string(".") : p.substr(0, s);
}

std::string stem_of(const std::string& p) {
  size_t s = p.rfind('/');
  std::string b = s == std::string::npos ? p : p.substr(s + 1);
  size_t d = b.rfind('.');
  return d == std::string::npos ? b : b.substr(0, d);
}

// 16-byte aligned heap buffer
struct AlignedBuf {
  std::vector<uint8_t> raw;
  uint8_t* ptr = nullptr;
  size_t size = 0;
  void alloc(size_t n) {
    raw.assign(n + 16, 0);
    uintptr_t a = reinterpret_cast<uintptr_t>(raw.data());
    ptr = reinterpret_cast<uint8_t*>((a + 15) & ~uintptr_t(15));
    size = n;
  }
};

using Resolver = tflite::MicroMutableOpResolver<20>;

void register_ops(Resolver* r) {
  // The ops microWakeWord streaming models use (same list as ESPHome).
  r->AddCallOnce();
  r->AddVarHandle();
  r->AddReshape();
  r->AddReadVariable();
  r->AddStridedSlice();
  r->AddConcatenation();
  r->AddAssignVariable();
  r->AddConv2D();
  r->AddMul();
  r->AddAdd();
  r->AddMean();
  r->AddFullyConnected();
  r->AddLogistic();
  r->AddQuantize();
  r->AddDepthwiseConv2D();
  r->AddAveragePool2D();
  r->AddMaxPool2D();
  r->AddPad();
  r->AddPack();
  r->AddSplitV();
}

class Model {
 public:
  std::string id;
  double cutoff = 0.9;
  int window = 5;

  bool init(const std::string& cfg_path, const double* cutoff_override,
            const Resolver* resolver) {
    resolver_ = resolver;
    std::vector<uint8_t> js_raw;
    if (!read_file(cfg_path, &js_raw)) {
      logf("cannot read %s", cfg_path.c_str());
      return false;
    }
    std::string js(js_raw.begin(), js_raw.end());
    std::string model_file;
    if (!json_string(js, "model", &model_file)) {
      logf("%s: no \"model\"", cfg_path.c_str());
      return false;
    }
    id = stem_of(model_file);
    double v;
    cutoff = json_number(js, "probability_cutoff", &v) ? v : 0.9;
    if (cutoff_override) cutoff = *cutoff_override;
    window = json_number(js, "sliding_window_size", &v) ? static_cast<int>(v) : 5;
    if (window < 1) window = 1;
    size_t arena = json_number(js, "tensor_arena_size", &v) ? static_cast<size_t>(v) : 65536;

    std::string mpath = model_file[0] == '/' ? model_file : dirname_of(cfg_path) + "/" + model_file;
    std::vector<uint8_t> data;
    if (!read_file(mpath, &data)) {
      logf("cannot read %s", mpath.c_str());
      return false;
    }
    model_buf_.alloc(data.size());
    memcpy(model_buf_.ptr, data.data(), data.size());
    arena_.alloc(arena + kArenaExtra);
    var_arena_.alloc(kVarArenaSize);
    return load();
  }

  // (Re)create the interpreter: fresh streaming state, like a cold start.
  bool load() {
    interp_.reset();
    probs_.assign(window, 0.0);
    nprobs_ = 0;
    pos_ = 0;
    nframes_ = 0;
    const tflite::Model* m = tflite::GetModel(model_buf_.ptr);
    if (m->version() != TFLITE_SCHEMA_VERSION) {
      logf("%s: schema version %u, expected %d", id.c_str(), (unsigned)m->version(),
           TFLITE_SCHEMA_VERSION);
      return false;
    }
    tflite::MicroAllocator* ma = tflite::MicroAllocator::Create(var_arena_.ptr, var_arena_.size);
    tflite::MicroResourceVariables* mrv =
        ma ? tflite::MicroResourceVariables::Create(ma, kMaxResourceVars) : nullptr;
    interp_.reset(new tflite::MicroInterpreter(m, *resolver_, arena_.ptr, arena_.size, mrv));
    if (interp_->AllocateTensors() != kTfLiteOk) {
      logf("%s: AllocateTensors failed (arena %zu bytes)", id.c_str(), arena_.size);
      interp_.reset();
      return false;
    }
    TfLiteTensor* in = interp_->input(0);
    TfLiteTensor* out = interp_->output(0);
    if (!in || !out || in->dims->size < 3 || in->dims->data[2] != kFeatures) {
      logf("%s: unexpected input shape", id.c_str());
      interp_.reset();
      return false;
    }
    if ((in->type != kTfLiteInt8 && in->type != kTfLiteUInt8) ||
        (out->type != kTfLiteInt8 && out->type != kTfLiteUInt8)) {
      logf("%s: unsupported tensor types in=%d out=%d", id.c_str(), in->type, out->type);
      interp_.reset();
      return false;
    }
    stride_ = in->dims->data[1];
    frames_.assign(static_cast<size_t>(stride_) * kFeatures, 0.0f);
    return true;
  }

  bool ok() const { return interp_ != nullptr; }

  // Add one feature frame. Returns true and sets *p when a windowed
  // probability is available (window full), else false.
  bool feed(const float* feats, double* p) {
    if (!interp_) return false;
    memcpy(&frames_[static_cast<size_t>(nframes_) * kFeatures], feats, kFeatures * sizeof(float));
    if (++nframes_ < stride_) return false;
    nframes_ = 0;

    TfLiteTensor* in = interp_->input(0);
    const double s = static_cast<double>(in->params.scale);
    const double zp = in->params.zero_point;
    const int lo = in->type == kTfLiteInt8 ? -128 : 0;
    const int hi = in->type == kTfLiteInt8 ? 127 : 255;
    const size_t n = frames_.size();
    for (size_t i = 0; i < n; ++i) {
      // same maths as the Python detector: round-half-even in double
      double q = std::nearbyint(static_cast<double>(frames_[i]) / s + zp);
      int qi = static_cast<int>(q);
      if (qi < lo) qi = lo;
      if (qi > hi) qi = hi;
      if (in->type == kTfLiteInt8)
        in->data.int8[i] = static_cast<int8_t>(qi);
      else
        in->data.uint8[i] = static_cast<uint8_t>(qi);
    }
    if (interp_->Invoke() != kTfLiteOk) {
      logf("%s: Invoke failed", id.c_str());
      return false;
    }
    TfLiteTensor* out = interp_->output(0);
    int raw = out->type == kTfLiteInt8 ? out->data.int8[0] : out->data.uint8[0];
    double prob = (raw - static_cast<double>(out->params.zero_point)) * static_cast<double>(out->params.scale);
    probs_[pos_] = prob;
    pos_ = (pos_ + 1) % window;
    if (nprobs_ < window) ++nprobs_;
    if (nprobs_ < window) return false;
    double sum = 0;
    for (double x : probs_) sum += x;
    *p = sum / window;
    return true;
  }

 private:
  const Resolver* resolver_ = nullptr;
  AlignedBuf model_buf_, arena_, var_arena_;
  std::unique_ptr<tflite::MicroInterpreter> interp_;
  std::vector<float> frames_;
  std::vector<double> probs_;
  int stride_ = 1, nframes_ = 0, nprobs_ = 0, pos_ = 0;
};

void init_frontend_config(FrontendConfig* cfg) {
  cfg->window.size_ms = kWindowMs;
  cfg->window.step_size_ms = kStepMs;
  cfg->filterbank.num_channels = kFeatures;
  cfg->filterbank.lower_band_limit = 125.0f;
  cfg->filterbank.upper_band_limit = 7500.0f;
  cfg->noise_reduction.smoothing_bits = 10;
  cfg->noise_reduction.even_smoothing = 0.025f;
  cfg->noise_reduction.odd_smoothing = 0.06f;
  cfg->noise_reduction.min_signal_remaining = 0.05f;
  cfg->pcan_gain_control.enable_pcan = 1;
  cfg->pcan_gain_control.strength = 0.95f;
  cfg->pcan_gain_control.offset = 80.0f;
  cfg->pcan_gain_control.gain_bits = 21;
  cfg->log_scale.enable_log = 1;
  cfg->log_scale.scale_shift = 6;
}

void drain_forever() {
  char tmp[4096];
  for (;;) {
    ssize_t n = read(0, tmp, sizeof(tmp));
    if (n > 0) continue;
    if (n < 0 && errno == EINTR) continue;
    return;  // stdin closed: the satellite is gone, exiting is fine now
  }
}

int run(int argc, char** argv) {
  bool debug = false, trace = false;
  std::vector<std::string> cfgs;
  std::vector<std::pair<std::string, double>> cutoffs;
  for (int i = 1; i < argc; ++i) {
    std::string a = argv[i];
    if (a == "--debug") {
      debug = true;
    } else if (a == "--trace") {
      trace = true;  // print every windowed probability (testing)
    } else if (a == "--cutoff" && i + 1 < argc) {
      std::string kv = argv[++i];
      size_t eq = kv.find('=');
      if (eq != std::string::npos) cutoffs.emplace_back(kv.substr(0, eq), atof(kv.c_str() + eq + 1));
    } else {
      cfgs.push_back(a);
    }
  }
  if (cfgs.empty()) {
    logf("FATAL: no model manifests given - wake word disabled, draining audio");
    drain_forever();
    return 0;
  }

  static Resolver resolver;
  register_ops(&resolver);

  std::vector<std::unique_ptr<Model>> models;
  std::string loaded;
  for (const auto& c : cfgs) {
    // find a cutoff for this model id ("all" applies to every model)
    std::vector<uint8_t> raw;
    std::string id;
    if (read_file(c, &raw)) {
      std::string js(raw.begin(), raw.end()), mf;
      if (json_string(js, "model", &mf)) id = stem_of(mf);
    }
    const double* ov = nullptr;
    for (const auto& kv : cutoffs)
      if (kv.first == id) ov = &kv.second;
    if (!ov)
      for (const auto& kv : cutoffs)
        if (kv.first == "all") ov = &kv.second;
    std::unique_ptr<Model> m(new Model());
    if (!m->init(c, ov, &resolver)) continue;
    char line[160];
    snprintf(line, sizeof(line), "%s%s(cutoff %.2f, window %d)", loaded.empty() ? "" : ", ",
             m->id.c_str(), m->cutoff, m->window);
    loaded += line;
    models.push_back(std::move(m));
  }
  if (models.empty()) {
    logf("FATAL: no model could be loaded - wake word disabled, draining audio");
    drain_forever();
    return 0;
  }
  logf("loaded %s", loaded.c_str());

  FrontendConfig fcfg;
  FrontendState fst;
  init_frontend_config(&fcfg);
  if (!FrontendPopulateState(&fcfg, &fst, kSampleRate)) {
    logf("FATAL: frontend init failed - wake word disabled, draining audio");
    drain_forever();
    return 0;
  }

  std::vector<uint8_t> buf;
  buf.reserve(16384);
  uint8_t tmp[4096];
  float feats[kFeatures];
  for (;;) {
    ssize_t n = read(0, tmp, sizeof(tmp));
    if (n < 0 && errno == EINTR) continue;
    if (n <= 0) {
      logf("stdin closed, exiting");
      return 0;
    }
    buf.insert(buf.end(), tmp, tmp + n);
    size_t idx = 0;
    bool detected = false;
    while (!detected && idx + kBytesPerChunk <= buf.size()) {
      int16_t samples[kSamplesPerChunk];
      memcpy(samples, &buf[idx], kBytesPerChunk);  // avoid unaligned access
      size_t read_n = 0;
      FrontendOutput fo = FrontendProcessSamples(&fst, samples, kSamplesPerChunk, &read_n);
      idx += read_n * 2;
      if (read_n == 0) idx += kBytesPerChunk;  // never spin (frontend always consumes)
      if (fo.size == 0) continue;
      size_t nf = fo.size < static_cast<size_t>(kFeatures) ? fo.size : kFeatures;
      for (size_t i = 0; i < nf; ++i) feats[i] = fo.values[i] * kFloat32Scale;
      for (size_t i = nf; i < static_cast<size_t>(kFeatures); ++i) feats[i] = 0.0f;
      for (auto& m : models) {
        double p;
        if (!m->feed(feats, &p)) continue;
        if (trace) logf("trace %s %.6f", m->id.c_str(), p);
        else if (debug && p > 0.3) logf("%s p=%.3f", m->id.c_str(), p);
        if (p > m->cutoff) {
          logf("DETECTED %s p=%.3f", m->id.c_str(), p);
          printf("%s\n", m->id.c_str());
          fflush(stdout);
          // reset everything so the next utterance starts clean
          for (auto& mm : models) mm->load();
          FrontendFreeStateContents(&fst);
          FrontendPopulateState(&fcfg, &fst, kSampleRate);
          detected = true;
          break;
        }
      }
    }
    if (detected) idx = buf.size();
    buf.erase(buf.begin(), buf.begin() + static_cast<long>(idx));
  }
}

}  // namespace

int main(int argc, char** argv) {
  signal(SIGPIPE, SIG_IGN);  // a closed stdout must not kill us silently
  return run(argc, argv);
}
