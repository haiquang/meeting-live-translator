use super::resampler::{
    mix_pcm16_with_mic, AudioChunkEvent, AudioChunkPipeline, AudioLevelEvent, AudioMessageEvent,
    AudioSourceOption, FRAME_SAMPLES,
};
use std::io::Read;
use std::process::{Child, Command, Stdio};
use std::sync::{
    atomic::{AtomicBool, Ordering},
    Arc, Mutex,
};
use std::thread;
use tauri::{AppHandle, Emitter};

pub struct PlatformStreamHandle {
    stop_flag: Arc<AtomicBool>,
    children: Arc<Mutex<Vec<u32>>>,
}

impl PlatformStreamHandle {
    pub fn stop(self) {
        self.stop_flag.store(true, Ordering::Relaxed);
        if let Ok(pids) = self.children.lock() {
            for pid in pids.iter() {
                let _ = Command::new("kill").arg("-TERM").arg(pid.to_string()).status();
            }
        }
    }
}

pub fn list_sources() -> Vec<AudioSourceOption> {
    let mut list = vec![AudioSourceOption {
        id: "system-all".to_string(),
        name: "All System Audio (Default Monitor)".to_string(),
        is_default_all: true,
    }];

    if let Ok(output) = Command::new("pactl").args(["list", "short", "sources"]).output() {
        if output.status.success() {
            let stdout = String::from_utf8_lossy(&output.stdout);
            for line in stdout.lines() {
                let cols: Vec<&str> = line.split('\t').collect();
                if cols.len() >= 2 {
                    let source_name = cols[1].trim();
                    if source_name.contains(".monitor") {
                        let friendly = source_name
                            .trim_end_matches(".monitor")
                            .replace("alsa_output.", "")
                            .replace('.', " ");
                        list.push(AudioSourceOption {
                            id: source_name.to_string(),
                            name: format!("Monitor: {friendly}"),
                            is_default_all: false,
                        });
                    }
                }
            }
        }
    }

    list
}

fn spawn_monitor_process(source_id: &str) -> Result<Child, String> {
    let target_device = if source_id == "system-all" || source_id.is_empty() {
        "@DEFAULT_MONITOR@".to_string()
    } else {
        source_id.to_string()
    };

    match Command::new("parec")
        .args([
            "--format=s16le",
            "--rate=16000",
            "--channels=1",
            "--latency-msec=60",
            "-d",
            &target_device,
        ])
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
    {
        Ok(child) => Ok(child),
        Err(_) => {
            let mut pw_cmd = Command::new("pw-cat");
            pw_cmd.args([
                "--record",
                "--raw",
                "--format=s16",
                "--rate=16000",
                "--channels=1",
            ]);
            if source_id != "system-all" && !source_id.is_empty() {
                pw_cmd.args(["--target", source_id]);
            }
            pw_cmd.arg("-").stdout(Stdio::piped()).stderr(Stdio::piped());
            pw_cmd.spawn().map_err(|e| {
                format!(
                    "Unable to launch parec or pw-cat to capture Ubuntu PipeWire/PulseAudio monitor audio ({e}). Install pulseaudio-utils."
                )
            })
        }
    }
}

pub fn start_capture(
    app: AppHandle,
    source_id: String,
    capture_microphone: bool,
    silence_gate: Arc<AtomicBool>,
) -> Result<PlatformStreamHandle, String> {
    let mut main_child = spawn_monitor_process(&source_id)?;
    let stop_flag = Arc::new(AtomicBool::new(false));
    let children = Arc::new(Mutex::new(vec![main_child.id()]));

    // Optional default mic capture buffer
    let mic_ring = Arc::new(Mutex::new(Vec::<i16>::new()));
    if capture_microphone {
        if let Ok(mut mic_child) = Command::new("parec")
            .args([
                "--format=s16le",
                "--rate=16000",
                "--channels=1",
                "--latency-msec=60",
                "-d",
                "@DEFAULT_SOURCE@",
            ])
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
        {
            if let Ok(mut pids) = children.lock() {
                pids.push(mic_child.id());
            }
            let mic_stop = Arc::clone(&stop_flag);
            let mic_buf = Arc::clone(&mic_ring);
            if let Some(mut stdout) = mic_child.stdout.take() {
                thread::spawn(move || {
                    let mut raw = [0u8; FRAME_SAMPLES * 2];
                    while !mic_stop.load(Ordering::Relaxed) {
                        if stdout.read_exact(&mut raw).is_err() {
                            break;
                        }
                        if let Ok(mut guard) = mic_buf.lock() {
                            for pair in raw.chunks_exact(2) {
                                guard.push(i16::from_le_bytes([pair[0], pair[1]]));
                            }
                            if guard.len() > FRAME_SAMPLES * 4 {
                                let drain = guard.len() - FRAME_SAMPLES * 2;
                                guard.drain(..drain);
                            }
                        }
                    }
                    let _ = mic_child.kill();
                    let _ = mic_child.wait();
                });
            }
        }
    }

    let thread_stop = Arc::clone(&stop_flag);
    let thread_app = app.clone();
    thread::spawn(move || {
        let mut pipeline = AudioChunkPipeline::new(16_000, silence_gate);
        let Some(mut stdout) = main_child.stdout.take() else {
            let _ = thread_app.emit(
                "audio://error",
                AudioMessageEvent {
                    message: "PulseAudio/PipeWire stdout pipe missing".to_string(),
                },
            );
            return;
        };

        let mut raw = [0u8; FRAME_SAMPLES * 2];
        while !thread_stop.load(Ordering::Relaxed) {
            match stdout.read_exact(&mut raw) {
                Ok(()) => {
                    let mut sys_samples: Vec<i16> = raw
                        .chunks_exact(2)
                        .map(|c| i16::from_le_bytes([c[0], c[1]]))
                        .collect();

                    if capture_microphone {
                        if let Ok(mut guard) = mic_ring.lock() {
                            if guard.len() >= FRAME_SAMPLES {
                                let mic_chunk: Vec<i16> = guard.drain(..FRAME_SAMPLES).collect();
                                sys_samples = mix_pcm16_with_mic(&sys_samples, &mic_chunk);
                            }
                        }
                    }

                    let (frames, level) = pipeline.push_mono_i16_16k(&sys_samples);
                    let _ = thread_app.emit("audio://level", AudioLevelEvent { level });
                    for frame in frames {
                        let _ = thread_app.emit(
                            "audio://chunk",
                            AudioChunkEvent {
                                pcm16_base64: frame.pcm16_base64,
                            },
                        );
                    }
                }
                Err(err) => {
                    if !thread_stop.load(Ordering::Relaxed) {
                        let _ = thread_app.emit(
                            "audio://stopped",
                            AudioMessageEvent {
                                message: format!("Linux audio capture ended: {err}"),
                            },
                        );
                    }
                    break;
                }
            }
        }

        let _ = main_child.kill();
        let _ = main_child.wait();
    });

    Ok(PlatformStreamHandle {
        stop_flag,
        children,
    })
}
