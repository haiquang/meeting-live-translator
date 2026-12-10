use base64::{engine::general_purpose::STANDARD as BASE64, Engine as _};
use serde::Serialize;
use std::collections::VecDeque;
use std::sync::{
    atomic::{AtomicBool, Ordering},
    Arc,
};

pub const TARGET_SAMPLE_RATE: u32 = 16_000;
pub const FRAME_SAMPLES: usize = 1600; // 100 ms @ 16 kHz
const SILENCE_THRESHOLD_DBFS: f32 = -42.0;
const PRE_ROLL_FRAMES: usize = 3; // 300 ms
const HANGOVER_FRAMES: usize = 20; // 2000 ms

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AudioChunkEvent {
    pub pcm16_base64: String,
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AudioLevelEvent {
    pub level: f32,
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AudioMessageEvent {
    pub message: String,
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AudioSourceOption {
    pub id: String,
    pub name: String,
    pub is_default_all: bool,
}

pub struct EmittedFrame {
    pub pcm16_base64: String,
}

/// Converts multi-channel arbitrary sample-rate audio into 16kHz Mono PCM16 base64 frames
/// with RMS metering and a 300ms pre-roll / 2000ms hangover silence gate.
pub struct AudioChunkPipeline {
    source_sample_rate: u32,
    resample_phase: f64,
    last_mono_sample: f32,
    has_prev_sample: bool,
    pending_pcm: Vec<i16>,
    pre_roll: VecDeque<Vec<i16>>,
    hangover_remaining: usize,
    silence_gate_enabled: Arc<AtomicBool>,
    linear_threshold: f32,
}

impl AudioChunkPipeline {
    pub fn new(source_sample_rate: u32, silence_gate_enabled: Arc<AtomicBool>) -> Self {
        Self {
            source_sample_rate: source_sample_rate.max(8_000),
            resample_phase: 0.0,
            last_mono_sample: 0.0,
            has_prev_sample: false,
            pending_pcm: Vec::with_capacity(FRAME_SAMPLES * 2),
            pre_roll: VecDeque::with_capacity(PRE_ROLL_FRAMES + 1),
            hangover_remaining: 0,
            silence_gate_enabled,
            linear_threshold: 10.0_f32.powf(SILENCE_THRESHOLD_DBFS / 20.0),
        }
    }

    #[allow(dead_code)]
    pub fn set_source_sample_rate(&mut self, rate: u32) {
        self.source_sample_rate = rate.max(8_000);
    }

    /// Downmixes interleaved f32 samples and resamples to 16kHz, returning `(frames_to_send, ui_level)`.
    pub fn push_interleaved_f32(
        &mut self,
        interleaved: &[f32],
        channels: usize,
    ) -> (Vec<EmittedFrame>, f32) {
        let ch = channels.max(1);
        if interleaved.is_empty() {
            return (Vec::new(), 0.0);
        }

        let mut mono = Vec::with_capacity(interleaved.len() / ch);
        for frame in interleaved.chunks(ch) {
            let sum: f32 = frame.iter().copied().sum();
            mono.push((sum / frame.len() as f32).clamp(-1.0, 1.0));
        }

        let resampled = if self.source_sample_rate == TARGET_SAMPLE_RATE {
            mono
        } else {
            self.linear_resample(&mono)
        };

        for sample in resampled {
            let quantized = (sample.clamp(-1.0, 1.0) * i16::MAX as f32).round() as i16;
            self.pending_pcm.push(quantized);
        }

        self.drain_frames()
    }

    /// Direct entry point for already-16kHz mono PCM16 streams (e.g., Linux `parec`).
    #[allow(dead_code)]
    pub fn push_mono_i16_16k(&mut self, samples: &[i16]) -> (Vec<EmittedFrame>, f32) {
        self.pending_pcm.extend_from_slice(samples);
        self.drain_frames()
    }

    fn linear_resample(&mut self, input: &[f32]) -> Vec<f32> {
        if input.is_empty() {
            return Vec::new();
        }
        let step = self.source_sample_rate as f64 / TARGET_SAMPLE_RATE as f64;
        let mut out = Vec::with_capacity(((input.len() as f64) / step) as usize + 2);
        let prev = if self.has_prev_sample {
            self.last_mono_sample
        } else {
            input[0]
        };

        while self.resample_phase < input.len() as f64 {
            let idx = self.resample_phase.floor() as isize;
            let frac = (self.resample_phase - self.resample_phase.floor()) as f32;
            let s0 = if idx < 0 {
                prev
            } else {
                input[idx as usize]
            };
            let s1 = if (idx + 1) >= input.len() as isize {
                input[input.len() - 1]
            } else if idx + 1 < 0 {
                prev
            } else {
                input[(idx + 1) as usize]
            };
            out.push(s0 + (s1 - s0) * frac);
            self.resample_phase += step;
        }

        self.resample_phase -= input.len() as f64;
        self.last_mono_sample = input[input.len() - 1];
        self.has_prev_sample = true;
        out
    }

    fn drain_frames(&mut self) -> (Vec<EmittedFrame>, f32) {
        let mut emitted = Vec::new();
        let mut latest_level = 0.0_f32;
        let gate_active = self.silence_gate_enabled.load(Ordering::Relaxed);

        while self.pending_pcm.len() >= FRAME_SAMPLES {
            let frame: Vec<i16> = self.pending_pcm.drain(..FRAME_SAMPLES).collect();
            let rms = frame_rms(&frame);
            latest_level = (rms.sqrt() * 2.5).clamp(0.0, 1.0);

            if !gate_active {
                self.pre_roll.clear();
                self.hangover_remaining = 0;
                emitted.push(encode_pcm16_frame(&frame));
                continue;
            }

            if rms >= self.linear_threshold {
                while let Some(pre) = self.pre_roll.pop_front() {
                    emitted.push(encode_pcm16_frame(&pre));
                }
                self.hangover_remaining = HANGOVER_FRAMES;
                emitted.push(encode_pcm16_frame(&frame));
            } else if self.hangover_remaining > 0 {
                self.hangover_remaining -= 1;
                emitted.push(encode_pcm16_frame(&frame));
            } else {
                if self.pre_roll.len() >= PRE_ROLL_FRAMES {
                    self.pre_roll.pop_front();
                }
                self.pre_roll.push_back(frame);
            }
        }

        (emitted, latest_level)
    }
}

fn frame_rms(samples: &[i16]) -> f32 {
    if samples.is_empty() {
        return 0.0;
    }
    let mut sum_sq = 0.0_f64;
    for &s in samples {
        let norm = s as f64 / i16::MAX as f64;
        sum_sq += norm * norm;
    }
    (sum_sq / samples.len() as f64).sqrt() as f32
}

fn encode_pcm16_frame(samples: &[i16]) -> EmittedFrame {
    let mut bytes = Vec::with_capacity(samples.len() * 2);
    for &s in samples {
        bytes.extend_from_slice(&s.to_le_bytes());
    }
    EmittedFrame {
        pcm16_base64: BASE64.encode(&bytes),
    }
}

#[allow(dead_code)]
pub struct LinearResampler {
    src_rate: f64,
    dst_rate: f64,
    phase: f64,
    last_sample: f32,
    has_prev: bool,
}

impl LinearResampler {
    #[allow(dead_code)]
    pub fn new(src_rate: u32, dst_rate: u32) -> Self {
        Self {
            src_rate: src_rate.max(8_000) as f64,
            dst_rate: dst_rate.max(8_000) as f64,
            phase: 0.0,
            last_sample: 0.0,
            has_prev: false,
        }
    }

    #[allow(dead_code)]
    pub fn process(&mut self, input: &[f32]) -> Vec<f32> {
        if input.is_empty() {
            return Vec::new();
        }
        if (self.src_rate - self.dst_rate).abs() < 1e-6 {
            self.last_sample = input[input.len() - 1];
            self.has_prev = true;
            return input.to_vec();
        }
        let prev = if self.has_prev {
            self.last_sample
        } else {
            input[0]
        };
        let input_len = input.len() as f64;
        let expected_cap = ((input_len * self.dst_rate) / self.src_rate).ceil() as usize + 2;
        let mut out = Vec::with_capacity(expected_cap);
        let mut k: u64 = 0;
        loop {
            let pos = self.phase + ((k as f64) * self.src_rate) / self.dst_rate;
            if pos >= input_len {
                self.phase = pos - input_len;
                break;
            }
            let idx = pos.floor() as isize;
            let frac = (pos - pos.floor()) as f32;
            let s0 = if idx < 0 { prev } else { input[idx as usize] };
            let s1 = if (idx + 1) >= input.len() as isize {
                input[input.len() - 1]
            } else if idx + 1 < 0 {
                prev
            } else {
                input[(idx + 1) as usize]
            };
            out.push((s0 + (s1 - s0) * frac).clamp(-1.0, 1.0));
            k += 1;
        }
        self.last_sample = input[input.len() - 1];
        self.has_prev = true;
        out
    }
}

#[allow(dead_code)]
pub fn mix_pcm16_with_mic(system: &[i16], mic: &[i16]) -> Vec<i16> {
    let len = system.len().max(mic.len());
    let mut mixed = Vec::with_capacity(len);
    for i in 0..len {
        let a = system.get(i).copied().unwrap_or(0) as i32;
        let b = mic.get(i).copied().unwrap_or(0) as i32;
        let sum = (a + b).clamp(i16::MIN as i32, i16::MAX as i32) as i16;
        mixed.push(sum);
    }
    mixed
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn resamples_48k_stereo_to_16k_mono_100ms_frames() {
        let gate = Arc::new(AtomicBool::new(false));
        let mut pipe = AudioChunkPipeline::new(48_000, gate);
        // 4800 stereo frames = 100ms @ 48kHz => 9600 f32 interleaved
        let stereo: Vec<f32> = (0..4800)
            .flat_map(|i| {
                let val = (i as f32 * 0.05).sin() * 0.5;
                [val, val]
            })
            .collect();
        let (frames, level) = pipe.push_interleaved_f32(&stereo, 2);
        assert_eq!(frames.len(), 1);
        assert!(level > 0.1);
        let decoded = BASE64.decode(&frames[0].pcm16_base64).unwrap();
        assert_eq!(decoded.len(), FRAME_SAMPLES * 2);
    }

    #[test]
    fn silence_gate_buffers_preroll_and_retains_hangover() {
        let gate = Arc::new(AtomicBool::new(true));
        let mut pipe = AudioChunkPipeline::new(16_000, gate);

        let silent = vec![0_i16; FRAME_SAMPLES];
        for _ in 0..5 {
            let (frames, _) = pipe.push_mono_i16_16k(&silent);
            assert!(frames.is_empty());
        }

        // Speech frame arrives: should flush 3 pre-roll frames + 1 speech frame = 4 frames
        let loud = vec![12_000_i16; FRAME_SAMPLES];
        let (frames, _) = pipe.push_mono_i16_16k(&loud);
        assert_eq!(frames.len(), 4);

        // Hangover continues emitting for 20 silent frames then stops
        for _ in 0..20 {
            let (frames, _) = pipe.push_mono_i16_16k(&silent);
            assert_eq!(frames.len(), 1);
        }
        let (after, _) = pipe.push_mono_i16_16k(&silent);
        assert!(after.is_empty());
    }

    #[test]
    fn linear_resampler_upsamples_16k_and_44k1_to_48k() {
        let mut up_16 = LinearResampler::new(16_000, 48_000);
        let input_16k: Vec<f32> = (0..1600).map(|i| (i as f32 * 0.03).sin() * 0.4).collect();
        let out_48k = up_16.process(&input_16k);
        assert_eq!(out_48k.len(), 4800);
        assert!(out_48k.iter().all(|s| s.is_finite() && *s <= 1.0 && *s >= -1.0));

        let mut up_441 = LinearResampler::new(44_100, 48_000);
        let input_441: Vec<f32> = (0..4410).map(|i| (i as f32 * 0.02).cos() * 0.5).collect();
        let out_441 = up_441.process(&input_441);
        assert_eq!(out_441.len(), 4800);
        assert!(out_441.iter().all(|s| s.is_finite()));
    }
}
