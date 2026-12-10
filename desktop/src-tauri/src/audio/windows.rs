use super::resampler::{
    AudioChunkEvent, AudioChunkPipeline, AudioLevelEvent, AudioMessageEvent, AudioSourceOption,
    LinearResampler,
};
use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::SampleFormat;
use std::sync::{
    atomic::{AtomicBool, Ordering},
    mpsc, Arc, Mutex,
};
use std::thread;
use tauri::{AppHandle, Emitter};

pub struct PlatformStreamHandle {
    stop_flag: Arc<AtomicBool>,
}

impl PlatformStreamHandle {
    pub fn stop(self) {
        self.stop_flag.store(true, Ordering::Relaxed);
    }
}

pub fn list_sources() -> Vec<AudioSourceOption> {
    let mut list = vec![AudioSourceOption {
        id: "system-all".to_string(),
        name: "All System Audio (WASAPI Default Loopback)".to_string(),
        is_default_all: true,
    }];

    let host = cpal::default_host();
    if let Ok(devices) = host.output_devices() {
        for dev in devices {
            if let Ok(name) = dev.name() {
                list.push(AudioSourceOption {
                    id: format!("wasapi:{name}"),
                    name,
                    is_default_all: false,
                });
            }
        }
    }
    list
}

fn find_target_output_device(source_id: &str) -> Result<cpal::Device, String> {
    let host = cpal::default_host();
    if source_id != "system-all" && source_id.starts_with("wasapi:") {
        let wanted = &source_id["wasapi:".len()..];
        if let Ok(mut devices) = host.output_devices() {
            if let Some(found) = devices.find(|d| d.name().map(|n| n == wanted).unwrap_or(false)) {
                return Ok(found);
            }
        }
    }
    host.default_output_device()
        .ok_or_else(|| "No Windows audio output device available for WASAPI loopback.".to_string())
}

fn push_mic_resampled(
    buf: &Arc<Mutex<Vec<f32>>>,
    resampler: &mut LinearResampler,
    mono: &[f32],
    target_rate: u32,
) {
    let resampled = resampler.process(mono);
    if resampled.is_empty() {
        return;
    }
    if let Ok(mut g) = buf.lock() {
        g.extend_from_slice(&resampled);
        let max_len = (target_rate as usize).max(16_000);
        if g.len() > max_len {
            let cut = g.len() - (max_len / 2);
            g.drain(..cut);
        }
    }
}

fn open_mic_stream(
    app: &AppHandle,
    target_sample_rate: u32,
    mic_mono_buf: &Arc<Mutex<Vec<f32>>>,
) -> Option<cpal::Stream> {
    let host = cpal::default_host();
    let Some(mic_dev) = host.default_input_device() else {
        let _ = app.emit(
            "audio://error",
            AudioMessageEvent {
                message: "Unable to open Windows Microphone (no default input device found; check Settings → Privacy & security → Microphone). System audio capture continues.".to_string(),
            },
        );
        return None;
    };

    let mic_cfg = match mic_dev.default_input_config() {
        Ok(cfg) => cfg,
        Err(err) => {
            let _ = app.emit(
                "audio://error",
                AudioMessageEvent {
                    message: format!("Unable to open Windows Microphone ({err}). System audio capture continues."),
                },
            );
            return None;
        }
    };

    let mic_ch = (mic_cfg.channels() as usize).max(1);
    let mic_rate = mic_cfg.sample_rate().0;
    let mic_fmt = mic_cfg.sample_format();
    let sc: cpal::StreamConfig = mic_cfg.into();
    let mb = Arc::clone(mic_mono_buf);
    let err_app = app.clone();
    let mic_err_cb = move |err: cpal::StreamError| {
        let _ = err_app.emit(
            "audio://error",
            AudioMessageEvent {
                message: format!("Windows Microphone stream error ({err}). System audio capture continues."),
            },
        );
    };

    let mut resampler = LinearResampler::new(mic_rate, target_sample_rate);
    let built = match mic_fmt {
        SampleFormat::F32 => mic_dev.build_input_stream(
            &sc,
            move |data: &[f32], _| {
                let mono: Vec<f32> = data
                    .chunks(mic_ch)
                    .map(|f| f.iter().copied().sum::<f32>() / f.len() as f32)
                    .collect();
                push_mic_resampled(&mb, &mut resampler, &mono, target_sample_rate);
            },
            mic_err_cb,
            None,
        ),
        SampleFormat::I16 => mic_dev.build_input_stream(
            &sc,
            move |data: &[i16], _| {
                let mono: Vec<f32> = data
                    .chunks(mic_ch)
                    .map(|f| {
                        f.iter().map(|&s| s as f32 / i16::MAX as f32).sum::<f32>() / f.len() as f32
                    })
                    .collect();
                push_mic_resampled(&mb, &mut resampler, &mono, target_sample_rate);
            },
            mic_err_cb,
            None,
        ),
        SampleFormat::U16 => mic_dev.build_input_stream(
            &sc,
            move |data: &[u16], _| {
                let mono: Vec<f32> = data
                    .chunks(mic_ch)
                    .map(|f| {
                        f.iter()
                            .map(|&s| (s as f32 - 32768.0) / 32768.0)
                            .sum::<f32>()
                            / f.len() as f32
                    })
                    .collect();
                push_mic_resampled(&mb, &mut resampler, &mono, target_sample_rate);
            },
            mic_err_cb,
            None,
        ),
        other => {
            let _ = app.emit(
                "audio://error",
                AudioMessageEvent {
                    message: format!("Unsupported Windows Microphone sample format ({other:?}). System audio capture continues."),
                },
            );
            return None;
        }
    };

    match built {
        Ok(stream) => match stream.play() {
            Ok(()) => Some(stream),
            Err(err) => {
                let _ = app.emit(
                    "audio://error",
                    AudioMessageEvent {
                        message: format!("Unable to start Windows Microphone ({err}). Check Settings → Privacy & security → Microphone. System audio capture continues."),
                    },
                );
                None
            }
        },
        Err(err) => {
            let _ = app.emit(
                "audio://error",
                AudioMessageEvent {
                    message: format!("Unable to open Windows Microphone ({err}). Check Settings → Privacy & security → Microphone. System audio capture continues."),
                },
            );
            None
        }
    }
}

pub fn start_capture(
    app: AppHandle,
    source_id: String,
    capture_microphone: bool,
    silence_gate: Arc<AtomicBool>,
) -> Result<PlatformStreamHandle, String> {
    let stop_flag = Arc::new(AtomicBool::new(false));
    let worker_stop = Arc::clone(&stop_flag);
    let (init_tx, init_rx) = mpsc::sync_channel::<Result<(), String>>(1);

    // cpal::Stream is !Send on Windows WASAPI, so build and own the streams directly on this worker thread.
    thread::spawn(move || {
        let setup_result: Result<_, String> = (|| {
            let output_device = find_target_output_device(&source_id)?;
            let supported_cfg = output_device
                .default_output_config()
                .map_err(|e| format!("Failed to inspect WASAPI output format: {e}"))?;

            let channels = supported_cfg.channels() as usize;
            let sample_rate = supported_cfg.sample_rate().0;
            let sample_format = supported_cfg.sample_format();
            let stream_cfg: cpal::StreamConfig = supported_cfg.into();

            let (tx, rx) = mpsc::channel::<Vec<f32>>();
            let err_app = app.clone();

            let build_err_cb = move |err: cpal::StreamError| {
                let _ = err_app.emit(
                    "audio://error",
                    AudioMessageEvent {
                        message: format!("WASAPI stream error: {err}"),
                    },
                );
            };

            let loopback_stream = match sample_format {
                SampleFormat::F32 => output_device.build_input_stream(
                    &stream_cfg,
                    move |data: &[f32], _| {
                        let _ = tx.send(data.to_vec());
                    },
                    build_err_cb,
                    None,
                ),
                SampleFormat::I16 => {
                    let tx2 = tx.clone();
                    output_device.build_input_stream(
                        &stream_cfg,
                        move |data: &[i16], _| {
                            let f: Vec<f32> =
                                data.iter().map(|&s| s as f32 / i16::MAX as f32).collect();
                            let _ = tx2.send(f);
                        },
                        build_err_cb,
                        None,
                    )
                }
                SampleFormat::U16 => {
                    let tx2 = tx.clone();
                    output_device.build_input_stream(
                        &stream_cfg,
                        move |data: &[u16], _| {
                            let f: Vec<f32> = data
                                .iter()
                                .map(|&s| (s as f32 - 32768.0) / 32768.0)
                                .collect();
                            let _ = tx2.send(f);
                        },
                        build_err_cb,
                        None,
                    )
                }
                other => return Err(format!("Unsupported WASAPI sample format: {other:?}")),
            }
            .map_err(|e| format!("Failed to start WASAPI loopback capture: {e}"))?;

            loopback_stream
                .play()
                .map_err(|e| format!("Failed to play WASAPI loopback stream: {e}"))?;

            let mic_mono_buf = Arc::new(Mutex::new(Vec::<f32>::new()));
            let mic_stream_holder = if capture_microphone {
                open_mic_stream(&app, sample_rate, &mic_mono_buf)
            } else {
                None
            };

            Ok((
                loopback_stream,
                mic_stream_holder,
                rx,
                mic_mono_buf,
                channels,
                sample_rate,
            ))
        })();

        let (loopback_stream, mic_stream_holder, rx, mic_mono_buf, channels, sample_rate) =
            match setup_result {
                Ok(parts) => {
                    let _ = init_tx.send(Ok(()));
                    parts
                }
                Err(err) => {
                    let _ = init_tx.send(Err(err));
                    return;
                }
            };

        let _loopback = loopback_stream;
        let _mic = mic_stream_holder;
        let mut pipeline = AudioChunkPipeline::new(sample_rate, silence_gate);

        while !worker_stop.load(Ordering::Relaxed) {
            match rx.recv_timeout(std::time::Duration::from_millis(120)) {
                Ok(mut chunk) => {
                    if capture_microphone {
                        if let Ok(mut g) = mic_mono_buf.lock() {
                            let needed = (chunk.len() / channels.max(1)).min(g.len());
                            if needed > 0 {
                                let mic_samples: Vec<f32> = g.drain(..needed).collect();
                                for (idx, frame) in chunk.chunks_mut(channels.max(1)).enumerate() {
                                    if let Some(&ms) = mic_samples.get(idx) {
                                        for s in frame.iter_mut() {
                                            *s = (*s + ms).clamp(-1.0, 1.0);
                                        }
                                    }
                                }
                            }
                        }
                    }

                    let (frames, level) = pipeline.push_interleaved_f32(&chunk, channels);
                    let _ = app.emit("audio://level", AudioLevelEvent { level });
                    for frame in frames {
                        let _ = app.emit(
                            "audio://chunk",
                            AudioChunkEvent {
                                pcm16_base64: frame.pcm16_base64,
                            },
                        );
                    }
                }
                Err(mpsc::RecvTimeoutError::Timeout) => continue,
                Err(mpsc::RecvTimeoutError::Disconnected) => break,
            }
        }
    });

    match init_rx.recv_timeout(std::time::Duration::from_secs(5)) {
        Ok(Ok(())) => Ok(PlatformStreamHandle { stop_flag }),
        Ok(Err(err)) => Err(err),
        Err(_) => {
            stop_flag.store(true, Ordering::Relaxed);
            Err("Timed out starting WASAPI loopback stream.".to_string())
        }
    }
}
