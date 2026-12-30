//! starlink-tui — live dashboard for the Starlink dish WAN path.
//!
//! Manual-only: nothing here fires on its own. The TUI shows live state and
//! a starfield with traffic-driven pulses (cyan when active, red while
//! waiting, muted blue on wired). Keys:
//!   s = switch the WAN onto the dish · b = back to the wired LAN
//!   w = enable Wi-Fi · t = toggle · r = rescan · q / Ctrl-C = quit
//!
//! The dish art was converted from the Starlink product photo with
//! tapciify (rust) after a PIL levels pass — see bin/arch/starlink header.
//! `--once` renders a single frame to stdout (no alt screen) for headless
//! checks; STARLINK_SIM=working|waiting forces the mood in that mode.
//!
//! PORTABILITY NOTE (mac support — TODO/wish): this is currently arch-only
//! by accident, not by design. The TUI itself is plain rust + crossterm/ratatui
//! and should build on macOS as-is; the arch-specific parts are the shell
//! wrapper's NetworkManager control (nmcli rescan/connect/profiles) and
//! wired-vs-dish default-route juggling. The goal is to share the same
//! codebase — port the wifi control to macOS (networksetup / the CoreWLAN
//! airport shim) behind an OS abstraction so the rust TUI, keys and the
//! on/back/toggle flow work identically, with the mac side controlling wifi
//! easily the way nmcli does here.

use std::io;
use std::process::Command;
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

use crossterm::event::{self, Event, KeyCode, KeyEventKind, KeyModifiers};
use crossterm::terminal::{
    disable_raw_mode, enable_raw_mode, EnterAlternateScreen, LeaveAlternateScreen,
};
use crossterm::execute;
use ratatui::backend::CrosstermBackend;
use ratatui::layout::{Alignment, Constraint, Layout, Rect};
use ratatui::style::{Color, Modifier, Style};
use ratatui::text::{Line, Span};
use ratatui::widgets::Paragraph;
use ratatui::{Frame, Terminal, TerminalOptions, Viewport};

const SSID: &str = "stargate";
const WAN_PROBE: &str = "https://api.ipify.org";

// The same one-cell ASCII mask drives the shell animation and dashboard.
const ART: &str = include_str!("dish.txt");
const SKY_ROWS: usize = 5;

#[derive(Clone, Copy, PartialEq, Eq, Debug, Default)]
enum Mood {
    #[default]
    Wired, // normal wired path, dish idle
    Working, // dish carries the WAN
    Waiting, // associated (or switching) but no WAN through the dish yet
}

// Association and the default route cannot tell us whether the radio is off.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
enum Radio {
    On,
    Off,
    Blocked,
    #[default]
    Unknown,
}

impl Radio {
    fn parse(status: &str) -> Self {
        match status.split_once(':') {
            Some(("disabled", _)) => Self::Blocked,
            Some((_, "disabled")) => Self::Off,
            Some((_, "enabled")) => Self::On,
            _ => Self::Unknown,
        }
    }

    fn read() -> Self {
        Self::parse(&sh(Command::new("nmcli").env("LC_ALL", "C")
            .args(["-t", "-f", "WIFI-HW,WIFI", "radio"])))
    }

    fn disabled(self) -> bool {
        matches!(self, Self::Off | Self::Blocked)
    }
}

#[derive(Clone, Default)]
struct Snapshot {
    radio: Radio,
    mood: Mood,
    ssid: String,
    signal: Option<u8>,
    wan_dev: String,
    pub_ip: String,
    ping_avg: String,
    ping_jit: String,
    switching: Option<String>,
    tx_rate: f64, // bytes/s through the wifi interface (0 = idle beams)
    rx_rate: f64,
    tx_total: f64, // session totals
    rx_total: f64,
    peak_rx: f64,
    session: Session,
    spark: Vec<Sample>, // paired TX/RX samples, newest last
}

impl Snapshot {
    fn red_shimmer(&self) -> bool {
        self.mood == Mood::Waiting
            || (self.switching.is_some() && self.mood != Mood::Working)
    }
}

fn sh(cmd: &mut Command) -> String {
    String::from_utf8_lossy(&cmd.output().map(|o| o.stdout).unwrap_or_default())
        .trim()
        .to_string()
}

fn wifi_dev() -> String {
    sh(Command::new("nmcli").args(["-t", "-f", "DEVICE,TYPE", "device", "status"]))
        .lines()
        .find(|l| l.split(':').nth(1) == Some("wifi"))
        .and_then(|l| l.split(':').next().map(str::to_string))
        .unwrap_or_default()
}

fn active_wifi_ssid(dev: &str) -> String {
    sh(Command::new("nmcli").args([
        "-t", "-f", "NAME,DEVICE,TYPE", "connection", "show", "--active",
    ]))
    .lines()
    .find(|l| {
        let p: Vec<&str> = l.split(':').collect();
        p.len() >= 3 && p[1] == dev && p[2] == "802-11-wireless"
    })
    .and_then(|l| l.split(':').next().map(str::to_string))
    .unwrap_or_default()
}

fn wan_dev() -> String {
    let out = sh(Command::new("ip").args(["-4", "route", "get", "1.1.1.1"]));
    let words: Vec<&str> = out.split_whitespace().collect();
    words
        .iter()
        .position(|t| *t == "dev")
        .and_then(|i| words.get(i + 1).map(|s| s.to_string()))
        .unwrap_or_default()
}

fn wan_ip() -> String {
    sh(Command::new("curl").args(["-4", "-fs", "--max-time", "4", WAN_PROBE]))
}

fn ping_stats() -> (String, String) {
    let out = sh(Command::new("ping").args(["-c", "3", "-W", "2", "-q", "1.1.1.1"]));
    for l in out.lines() {
        if l.contains("rtt ") || l.contains("round-trip") {
            if let Some(rtt) = l.split('=').nth(1) {
                let p: Vec<&str> = rtt.split('/').collect();
                if p.len() >= 4 {
                    return (format!("{}ms", p[1]), format!("{}ms", p[3]));
                }
            }
        }
    }
    ("-".into(), "-".into())
}

fn collect() -> Snapshot {
    let mut s = Snapshot::default();
    s.wan_dev = wan_dev();
    s.radio = Radio::read();
    if s.radio.disabled() {
        // Don't rescan a disabled radio or show a stale SSID during teardown.
        s.mood = if s.wan_dev.is_empty() { Mood::Waiting } else { Mood::Wired };
        s.ping_avg = "-".into();
        s.ping_jit = "-".into();
        return s;
    }
    let wdev = wifi_dev();
    s.ssid = active_wifi_ssid(&wdev);

    // wifi signal of the associated BSS
    let list = sh(Command::new("nmcli").args([
        "-t", "-f", "IN-USE,SIGNAL,SSID", "device", "wifi", "list",
    ]));
    for l in list.lines() {
        let p: Vec<&str> = l.split(':').collect();
        if p.len() >= 3 && p[0] == "*" {
            s.signal = p[1].parse().ok();
            break;
        }
    }

    // Losing both Wi-Fi and the route is an outage, not a switch to wired.
    // A real alternate route pauses monitoring, even if still associated.
    let dish_route = !wdev.is_empty() && s.wan_dev == wdev && s.ssid == SSID;
    if dish_route {
        s.pub_ip = wan_ip();
    }
    let (avg, jit) = ping_stats();
    // A failed IP lookup alone does not mean the dish went offline.
    s.mood = if dish_route && (!s.pub_ip.is_empty() || avg != "-") {
        Mood::Working
    } else if dish_route || s.wan_dev.is_empty() {
        Mood::Waiting
    } else {
        Mood::Wired
    };
    s.ping_avg = avg;
    s.ping_jit = jit;
    s
}

fn sim_snapshot() -> Option<Snapshot> {
    let mode = std::env::var("STARLINK_SIM").ok()?;
    let mut s = Snapshot {
        wan_dev: "wlp80s0".into(),
        ssid: SSID.into(),
        signal: Some(58),
        ping_avg: "22.5ms".into(),
        ping_jit: "0.3ms".into(),
        ..Default::default()
    };
    match mode.as_str() {
        "working" => {
            s.mood = Mood::Working;
            s.pub_ip = "203.0.113.7".into();
            s.tx_rate = 24000.0;
            s.rx_rate = 380000.0;
            s.tx_total = 12_900_000.0;
            s.rx_total = 348_000_000.0;
            s.peak_rx = 1_400_000.0;
            s.spark = [
                (0., 0.), (4096., 12000.), (12000., 45000.), (64000., 180000.),
                (8000., 380000.), (72000., 240000.), (4096., 90000.), (s.tx_rate, s.rx_rate),
            ].into_iter().map(|(tx, rx)| Sample::Rates(tx, rx)).collect();
        }
        _ => {
            s.mood = Mood::Waiting;
            s.tx_rate = 0.0;
            s.rx_rate = 0.0;
        }
    }
    Some(s)
}

#[derive(Clone, Copy)]
enum Sample {
    Rates(f64, f64),
    Outage,
    Gap, // no reading, not evidence of a disconnect
}

// Charge the interval to the last observed state. A session can span several
// stints on the dish; startup and time on an alternate route are excluded.
#[derive(Clone, Copy, Default)]
struct Session {
    previous: Option<Instant>,
    monitored: Duration,
    down: Duration,
    drops: u64,
    current: Duration,
    longest: Duration,
    last: Duration,
    outage: bool,
}

fn duration(d: Duration) -> String {
    let secs = d.as_secs();
    match secs {
        0 if !d.is_zero() => "<1s".into(),
        0..=59 => format!("{secs}s"),
        60..=3599 => format!("{}m{:02}s", secs / 60, secs % 60),
        _ => format!("{}h{:02}m{:02}s", secs / 3600, secs / 60 % 60, secs % 60),
    }
}

impl Session {
    fn update(&mut self, now: Instant, mood: Mood) {
        if let Some(then) = self.previous {
            let elapsed = now - then;
            self.monitored += elapsed;
            if self.outage {
                self.down += elapsed;
                self.current += elapsed;
                self.longest = self.longest.max(self.current);
            }
        }
        let down = self.previous.is_some() && mood == Mood::Waiting;
        if down && !self.outage {
            self.drops += 1;
        } else if self.outage && !down {
            self.last = self.current;
            self.current = Duration::ZERO;
        }
        self.outage = down;
        self.previous = (mood == Mood::Working || down).then_some(now);
    }
}

const HISTORY: usize = 80;

// Sample only the active dish interface, independently of slow ping/IP probes.
#[derive(Default)]
struct Traffic {
    previous: Option<(Instant, u64, u64)>,
    device: String,
    tx_total: f64,
    rx_total: f64,
    peak_rx: f64,
    history: Vec<Sample>,
    session: Session,
}

impl Traffic {
    fn sample(&mut self, s: &mut Snapshot, now: Instant, counters: Option<(u64, u64)>) {
        if self.device != s.wan_dev {
            self.previous = None;
            self.device.clone_from(&s.wan_dev);
        }
        self.session.update(now, s.mood);
        s.session = self.session;
        let mut sample = if s.session.outage {
            Sample::Outage
        } else {
            Sample::Gap
        };
        (s.tx_rate, s.rx_rate) = (0., 0.);
        let prev = self.previous.take();
        if let Some((tx, rx)) = counters {
            if let Some((time, prev_tx, prev_rx)) = prev {
                let elapsed = (now - time).as_secs_f64();
                if elapsed > 0.0 && tx >= prev_tx && rx >= prev_rx {
                    let up = (tx - prev_tx) as f64;
                    let down = (rx - prev_rx) as f64;
                    self.tx_total += up;
                    self.rx_total += down;
                    self.peak_rx = self.peak_rx.max(down / elapsed);
                    (s.tx_rate, s.rx_rate) = (up / elapsed, down / elapsed);
                    sample = Sample::Rates(s.tx_rate, s.rx_rate);
                }
            }
            self.previous = Some((now, tx, rx));
        }
        self.history.push(sample);
        if self.history.len() > HISTORY {
            self.history.remove(0);
        }
        s.spark.clone_from(&self.history);
        s.tx_total = self.tx_total;
        s.rx_total = self.rx_total;
        s.peak_rx = self.peak_rx;
    }
}

fn net_counters(dev: &str) -> Option<(u64, u64)> {
    let base = format!("/sys/class/net/{dev}/statistics");
    let tx = std::fs::read_to_string(format!("{base}/tx_bytes")).ok()?;
    let rx = std::fs::read_to_string(format!("{base}/rx_bytes")).ok()?;
    Some((tx.trim().parse().ok()?, rx.trim().parse().ok()?))
}

fn fmt_rate(b: f64) -> String {
    if b < 0.0 {
        "-".into()
    } else if b < 1024.0 {
        format!("{:.0} B/s", b)
    } else if b < 1024.0 * 1024.0 {
        format!("{:.1} kB/s", b / 1024.0)
    } else {
        format!("{:.1} MB/s", b / 1048576.0)
    }
}

fn fmt_bytes(b: f64) -> String {
    if b < 1024.0 {
        format!("{:.0} B", b)
    } else if b < 1048576.0 {
        format!("{:.1} kB", b / 1024.0)
    } else if b < 1073741824.0 {
        format!("{:.1} MB", b / 1048576.0)
    } else {
        format!("{:.2} GB", b / 1073741824.0)
    }
}

// Use the same log scale on the graphs and the dish: one step per 4×
// increase, saturating above 4 MiB/s.
fn level(rate: f64) -> usize {
    if rate <= 0.0 {
        0
    } else {
        (rate / 1024.0).log(4.0).ceil().clamp(1.0, 7.0) as usize
    }
}

type Pixel = (char, Color);

// Keep phase across samples: a change of speed must not teleport the crest.
#[derive(Clone, Copy, Default)]
struct Beams {
    tx: f32,
    rx: f32,
}

impl Beams {
    fn advance(&mut self, snap: &Snapshot, elapsed: Duration) {
        for (phase, rate) in [(&mut self.tx, snap.tx_rate), (&mut self.rx, snap.rx_rate)] {
            let load = level(rate);
            if load == 0 || snap.mood != Mood::Working {
                *phase = 0.;
            } else {
                let hz = 0.25 + 0.20 * load as f32;
                *phase = (*phase + elapsed.as_secs_f32() * hz).fract();
            }
        }
    }
}

// Both paths meet on the interior of the photo-derived panel. Mirror the
// slope about the contact, not the top of the (possibly cropped) viewport.
const CONTACT: (usize, usize) = (31, 9);

fn beam(rows: &mut [Vec<Pixel>], top: usize, up: bool, load: usize, phase: f32) {
    if load == 0 {
        return;
    }
    let (cx, cy) = CONTACT;
    let strength = load as f32 / 7.;
    let edges = if up { ('◥', '◣') } else { ('◢', '◤') };
    for y in top..cy {
        let h = cy - y;
        let center = if up { cx - h } else { cx + h };
        // Taper only at the reflection so neither half paints over the other.
        let radius = (1 + load / 3).min(h - 1);
        let distance = if up { h } else { y };
        let wave = (std::f32::consts::TAU * (distance as f32 / cy as f32 - phase)).cos();
        let core = (0.48 + 0.52 * strength) * (0.78 + 0.22 * wave);
        for x in center - radius..=center + radius {
            let ch = if x == center {
                '█'
            } else if x == center - radius {
                edges.0
            } else if x == center + radius {
                edges.1
            } else {
                '█'
            };
            let glow = core * [1., 0.65, 0.34, 0.16][x.abs_diff(center)];
            let rgb = if up {
                Color::Rgb((32. * glow) as u8, (250. * glow) as u8, (255. * glow) as u8)
            } else {
                Color::Rgb((222. * glow) as u8, (237. * glow) as u8, (255. * glow) as u8)
            };
            rows[y][x] = (ch, rgb);
        }
    }
}

// Foreshorten the pool of reflected light along the panel, clipping it to
// the face mask. A single active channel still lights its own contact.
fn impact(rows: &mut [Vec<Pixel>], tx: usize, rx: usize) {
    let (cx, cy) = CONTACT;
    let power = tx.max(rx) as f32 / 7.;
    let white = rx as f32 / (tx + rx) as f32;
    for (y, line) in ART.lines().enumerate().skip(cy - 1).take(3) {
        for (x, ch) in line.bytes().enumerate() {
            if ch != b'f' {
                continue;
            }
            let dy = y as f32 - cy as f32;
            let dx = x as f32 - cx as f32 + 3. * dy;
            let light = (0.55 + 0.45 * power) * (-dx * dx / 12. - dy * dy).exp();
            let (glyph, Color::Rgb(r, g, b)) = rows[y][x] else { continue };
            if glyph == '░' {
                let mix = |a: u8, target: f32| (a as f32 + (target - a as f32) * light) as u8;
                rows[y][x].1 = Color::Rgb(mix(r, 50. + 205. * white), mix(g, 252.), mix(b, 255.));
            }
        }
    }
    // Join the two last full cells with a bright, flat reflection. A
    // centered star would leave a dark gap between the beam and the face.
    if tx > 0 {
        rows[cy][cx - 1] = ('◥', Color::Rgb(58, 227, 255));
    }
    if rx > 0 {
        rows[cy][cx + 1] = ('◤', Color::Rgb(213, 239, 255));
    }
    rows[cy][cx] = ('▀', Color::Rgb((90. + 165. * white) as u8, 255, 255));
}

// A continuous highlight in panel coordinates. Only the light changes;
// the stipple, rim and stand stay put. TX lends cyan, RX adds white.
fn face_color(x: usize, depth: usize, sweep: f32, mood: Mood, tx: f32, rx: f32) -> Color {
    let u = x as f32 + 2.5 * depth as f32;
    let d = (u - sweep) / 5.5;
    let light = (-d * d).exp() + 0.24 * (-0.13 * d * d).exp();
    let (r, g, b) = match mood {
        Mood::Working => (
            41. + 35. * rx + (56. + 61. * rx) * light,
            110. + 28. * tx + (42. + 47. * tx) * light,
            146. + 19. * rx + (40. + 30. * rx) * light,
        ),
        Mood::Waiting => (151. + 77. * light, 57. + 51. * light, 70. + 37. * light),
        Mood::Wired => (62. + 28. * light, 83. + 34. * light, 110. + 36. * light),
    };
    Color::Rgb(r as u8, g as u8, b as u8)
}

fn art_lines(snap: &Snapshot, frame: u64, top: usize, beams: Beams) -> Vec<Line<'static>> {
    let mood = if snap.red_shimmer() { Mood::Waiting } else { snap.mood };
    let (shadow, edge, rim) = match mood {
        Mood::Working => (Color::Rgb(51, 80, 111), Color::Rgb(94, 195, 213), Color::Rgb(51, 139, 168)),
        Mood::Waiting => (Color::Rgb(92, 48, 60), Color::Rgb(223, 110, 110), Color::Rgb(162, 65, 74)),
        Mood::Wired => (Color::Rgb(52, 65, 85), Color::Rgb(131, 155, 185), Color::Rgb(82, 108, 141)),
    };
    let width = ART.lines().map(str::len).max().unwrap_or_default();
    let tx = level(snap.tx_rate);
    let rx = level(snap.rx_rate);
    let sweep = 5. + ((frame + 90) % 180) as f32 * 0.4;
    let mut rows = Vec::new();
    for (y, row) in ART.lines().enumerate() {
        let mut cells = vec![(' ', Color::Reset); width];
        for (x, ch) in row.chars().enumerate() {
            cells[x] = match ch {
                'o' => {
                    let phase = (frame + 10 + 17 * x as u64 + 31 * y as u64) % 137;
                    match phase {
                        0..=6 => ('✦', edge),
                        7..=22 | 122.. => ('+', rim),
                        _ => ('·', shadow),
                    }
                }
                't' | 'r' if mood == Mood::Waiting => {
                    let phase = (frame / 4 + y as u64) % 10;
                    if phase < 2 { ('·', edge) } else { ('·', shadow) }
                }
                't' | 'r' | ' ' => continue,
                'f' => ('░', face_color(x, y - SKY_ROWS, sweep, mood, tx as f32 / 7., rx as f32 / 7.)),
                '.' => (ch, shadow),
                ':' | '=' => (ch, edge),
                _ => (ch, rim),
            };
        }
        rows.push(cells);
    }
    if mood == Mood::Working && tx + rx > 0 && top <= CONTACT.1 {
        beam(&mut rows, top, true, tx, beams.tx);
        beam(&mut rows, top, false, rx, beams.rx);
        impact(&mut rows, tx, rx);
    }
    // Center one fixed-width canvas, not independently trimmed rows.
    rows.into_iter().map(|row| {
        let spans = row.chunk_by(|a, b| a.1 == b.1).map(|run| {
            Span::styled(run.iter().map(|p| p.0).collect::<String>(), run[0].1)
        }).collect::<Vec<_>>();
        Line::from(spans)
    }).collect()
}

fn stats_lines(snap: &Snapshot, columns: usize) -> Vec<Line<'static>> {
    let dim = Style::default().fg(Color::Gray);
    let label =
        |k: &str, v: String| Line::from(vec![Span::styled(format!("{k:<8}"), dim), Span::raw(v)]);
    let mut v = Vec::new();
    let state = match snap.mood {
        Mood::Working => "active".to_string(),
        Mood::Waiting if snap.radio.disabled() => "no route".to_string(),
        Mood::Waiting if snap.session.outage => "disconnected — waiting for dish WAN".to_string(),
        Mood::Waiting => "no WAN yet — dish may be booting".to_string(),
        Mood::Wired => "wired path — dish idle".to_string(),
    };
    v.push(label(
        "state",
        match &snap.switching {
            Some(x) => format!("{state}  ({x})"),
            None => state,
        },
    ));
    v.push(label(
        "wifi",
        if snap.radio == Radio::Blocked {
            "Wi-Fi off — hardware blocked".into()
        } else if snap.radio == Radio::Off {
            "Wi-Fi off — press w to enable".into()
        } else if snap.ssid.is_empty() {
            "not associated".into()
        } else {
            format!(
                "{}  signal {}",
                snap.ssid,
                snap.signal
                    .map(|s| format!("{s}%"))
                    .unwrap_or_else(|| "?".into())
            )
        },
    ));
    v.push(label(
        "path",
        if snap.wan_dev.is_empty() {
            "none".into()
        } else {
            format!("default via {}", snap.wan_dev)
        },
    ));
    v.push(label(
        "wan ip",
        if snap.pub_ip.is_empty() {
            "—".into()
        } else {
            snap.pub_ip.clone()
        },
    ));
    v.push(label(
        "ping",
        format!("avg {}  jitter {}", snap.ping_avg, snap.ping_jit),
    ));
    v.push(label(
        "traffic",
        format!(
            "↑ {} · ↓ {} this session · peak rx {}",
            fmt_bytes(snap.tx_total),
            fmt_bytes(snap.rx_total),
            fmt_rate(snap.peak_rx)
        ),
    ));
    // Identical time axes; traffic is right-aligned and outages line up vertically.
    const BARS: [char; 8] = ['·', '▁', '▂', '▃', '▄', '▅', '▆', '█'];
    let width = columns.saturating_sub(22).min(HISTORY);
    let history = &snap.spark[snap.spark.len().saturating_sub(width)..];
    for (tx, name, rate, color) in [
        (true, "tx graph", snap.tx_rate, Color::Indexed(51)),
        (false, "rx graph", snap.rx_rate, Color::Indexed(255)),
    ] {
        let mut spans = vec![Span::styled(format!("{name} {:>11}  ", fmt_rate(rate)), color),
                             Span::raw(" ".repeat(width - history.len()))];
        for sample in history {
            spans.push(match *sample {
                Sample::Outage => Span::styled("×", Color::LightRed),
                Sample::Gap => Span::raw(" "),
                Sample::Rates(up, down) => {
                    let bar = BARS[level(if tx { up } else { down })];
                    Span::styled(bar.to_string(), color)
                }
            });
        }
        v.push(Line::from(spans));
    }
    let session = snap.session;
    let drops = if session.drops == 1 { "1 drop".into() } else { format!("{} drops", session.drops) };
    let availability = if session.monitored.is_zero() {
        "— up · — down".into()
    } else {
        let pct = 100.0 * session.down.as_secs_f64() / session.monitored.as_secs_f64();
        format!("{:.2}% up · {pct:.2}% down", 100.0 - pct)
    };
    v.push(label("session", format!("{drops} · {availability} · {} tracked", duration(session.monitored))));
    let latest = if session.outage {
        format!("now {}", duration(session.current))
    } else {
        format!("last {}", duration(session.last))
    };
    v.push(Line::from(vec![
        Span::styled("outages ", dim),
        Span::styled(format!("down {} · {latest} · longest {}", duration(session.down), duration(session.longest)),
                     if session.outage { Color::LightRed } else { Color::Reset }),
        Span::styled("  × = drop", dim),
    ]));
    v
}

fn ui(f: &mut Frame, snap: &Snapshot, frame: u64, beams: Beams) {
    let height = ART.lines().count() as u16;
    let mut stats = stats_lines(snap, f.area().width as usize);
    // At 80×24 the full stats block leaves only two sky rows. Pair the
    // network details when they fit, preserving every reading and both graphs.
    if f.area().height < height + stats.len() as u16 + 2 {
        for (left, right) in [(2, 3), (1, 3)] {
            if stats[left].width() + 4 + stats[right].width() <= f.area().width as usize {
                let next = stats.remove(right);
                stats[left].push_span("    ");
                stats[left].spans.extend(next.spans);
            } else {
                break;
            }
        }
    }
    let room = f.area().height.saturating_sub(stats.len() as u16 + 1);
    let chunks = Layout::vertical([
        Constraint::Length((height + 2).min(room)),
        Constraint::Min(stats.len() as u16),
        Constraint::Length(1),
    ])
    .split(f.area());

    let (title, tcol) = match snap.mood {
        _ if snap.radio == Radio::Blocked => ("starlink — Wi-Fi off (hardware blocked)", Color::Yellow),
        _ if snap.radio == Radio::Off => ("starlink — Wi-Fi off", Color::Yellow),
        Mood::Working => ("starlink — active", Color::Green),
        Mood::Waiting => ("starlink — no WAN from dish", Color::LightRed),
        Mood::Wired => ("starlink — wired path", Color::Cyan),
    };
    let mut art = vec![Line::from(Span::styled(
        title,
        Style::default().fg(tcol).add_modifier(Modifier::BOLD),
    ))];
    // In short terminals, trim empty space and sky before clipping the dish.
    let skip = (height + 1).saturating_sub(room) as usize;
    art.extend(art_lines(snap, frame, skip, beams).into_iter().skip(skip));

    f.render_widget(Paragraph::new(art).alignment(Alignment::Center), chunks[0]);
    f.render_widget(Paragraph::new(stats), chunks[1]);

    let keys = match snap.radio {
        Radio::Off => "t toggle to dish · w Wi-Fi on · b wired · q quit",
        Radio::Blocked => "enable the hardware switch · b wired · q quit",
        _ => "s dish · b wired (disable Wi-Fi) · t toggle · r rescan · q quit    manual only",
    };
    let footer = Line::from(Span::styled(
        keys,
        Style::default().fg(Color::DarkGray),
    ));
    f.render_widget(Paragraph::new(footer), chunks[2]);
}

fn enable_wifi() -> (Radio, &'static str) {
    let ok = Command::new("nmcli").args(["radio", "wifi", "on"])
        .output().is_ok_and(|out| out.status.success());
    let radio = Radio::read();
    let message = match radio {
        Radio::On if ok => "Wi-Fi on",
        Radio::Blocked => "Wi-Fi hardware blocked",
        _ => "could not enable Wi-Fi — check NetworkManager",
    };
    (radio, message)
}

fn switch_to_dish() -> Result<String, String> {
    if Radio::read().disabled() {
        return Err("Wi-Fi off — enable it first".into());
    }
    let wdev = wifi_dev();
    if wdev.is_empty() {
        return Err("no Wi-Fi device".into());
    }
    let ssid = active_wifi_ssid(&wdev);
    if ssid != SSID {
        if !sh(Command::new("nmcli").args(["-t", "-f", "NAME", "connection", "show"]))
            .lines()
            .any(|l| l == SSID)
        {
            return Err(format!("no saved profile for {SSID} — run 'starlink on' once to save it"));
        }
        let connected = Command::new("nmcli").args(["connection", "up", SSID])
            .output().is_ok_and(|out| out.status.success());
        if !connected || active_wifi_ssid(&wdev) != SSID {
            return Err(format!("could not connect to {SSID} — wired untouched"));
        }
    }
    // move the default route: drop the active wired connection if any
    let eth = sh(Command::new("nmcli").args(["-t", "-f", "DEVICE,TYPE", "device", "status"]))
        .lines()
        .find(|l| l.split(':').nth(1) == Some("ethernet"))
        .and_then(|l| l.split(':').next().map(str::to_string))
        .unwrap_or_default();
    if !eth.is_empty() {
        let con = sh(Command::new("nmcli").args([
            "-t", "-f", "NAME,DEVICE,TYPE", "connection", "show", "--active",
        ]))
        .lines()
        .find(|l| {
            let p: Vec<&str> = l.split(':').collect();
            p.len() >= 3 && p[1] == eth && p[2] == "802-3-ethernet"
        })
        .and_then(|l| l.split(':').next().map(str::to_string))
        .unwrap_or_default();
        if !con.is_empty() {
            sh(Command::new("nmcli").args(["connection", "down", &con]));
        }
    }
    Ok("switched to starlink".into())
}

fn back_to_wired() -> String {
    let profile =
        sh(Command::new("nmcli").args(["-t", "-f", "NAME,DEVICE,TYPE", "connection", "show"]))
            .lines()
            .filter(|l| l.split(':').nth(2) == Some("802-3-ethernet"))
            .map(|l| l.split(':').next().unwrap_or("").to_string())
            .next()
            .unwrap_or_default();
    if profile.is_empty() {
        return "no ethernet profile found".into();
    }
    let wired = Command::new("nmcli").args(["connection", "up", &profile])
        .output().is_ok_and(|out| out.status.success());
    if !wired {
        return "could not activate ethernet — Wi-Fi unchanged".into();
    }
    // Dropping only the profile lets NetworkManager autojoin another SSID.
    if !disable_wifi() {
        return "ethernet up; could not disable Wi-Fi".into();
    }
    "ethernet up; Wi-Fi off".into()
}

fn disable_wifi() -> bool {
    Command::new("nmcli").args(["radio", "wifi", "off"])
        .output().is_ok_and(|out| out.status.success()) && Radio::read().disabled()
}

fn toggle_path() -> String {
    let radio = Radio::read();
    if radio == Radio::Blocked {
        return "Wi-Fi hardware blocked".into();
    }
    if radio != Radio::Off && active_wifi_ssid(&wifi_dev()) == SSID {
        return back_to_wired();
    }
    let restore_off = radio == Radio::Off;
    if restore_off {
        let (state, message) = enable_wifi();
        if state != Radio::On {
            return message.into();
        }
    }
    match switch_to_dish() {
        Ok(msg) => msg,
        Err(msg) if restore_off && !disable_wifi() => format!("{msg}; could not disable Wi-Fi"),
        Err(msg) => msg,
    }
}

fn rescan() {
    thread::spawn(|| {
        sh(Command::new("nmcli").args(["-t", "device", "wifi", "list", "--rescan", "yes"]));
    });
}

fn main() -> io::Result<()> {
    let once = std::env::args().any(|a| a == "--once");

    let simulated = sim_snapshot();
    let live = simulated.is_none();
    let snap = Arc::new(Mutex::new(simulated.unwrap_or_else(collect)));

    if !once && live {
        let bg = Arc::clone(&snap);
        thread::spawn(move || loop {
            thread::sleep(Duration::from_millis(1500));
            let mut next = collect();
            let mut current = bg.lock().unwrap();
            next.switching = current.switching.take();
            *current = next;
        });
    }

    if once {
        // headless single frame on stdout — no raw mode, no alt screen, and a
        // FIXED viewport: a pipe has no size to query (WouldBlock otherwise)
        let backend = CrosstermBackend::new(io::stdout());
        let area = Rect::new(0, 0, 90, 28);
        let mut terminal = Terminal::with_options(
            backend,
            TerminalOptions {
                viewport: Viewport::Fixed(area),
            },
        )?;
        let s = snap.lock().unwrap().clone();
        terminal.draw(|f| ui(f, &s, 0, Beams::default()))?;
        return Ok(());
    }

    enable_raw_mode()?;
    let mut stdout = io::stdout();
    execute!(stdout, EnterAlternateScreen)?;
    let backend = CrosstermBackend::new(stdout);
    let mut terminal = Terminal::new(backend)?;

    let res = run_tui(&mut terminal, &snap, live);

    disable_raw_mode()?;
    execute!(terminal.backend_mut(), LeaveAlternateScreen)?;
    terminal.show_cursor()?;
    res
}

fn run_tui(
    terminal: &mut Terminal<CrosstermBackend<io::Stdout>>,
    snap: &Arc<Mutex<Snapshot>>,
    live: bool,
) -> io::Result<()> {
    let started = Instant::now();
    let mut last_draw = started;
    let mut beams = Beams::default();
    let mut traffic = Traffic::default();
    let mut next_sample = Instant::now();
    let mut s = snap.lock().unwrap().clone();
    loop {
        let now = Instant::now();
        beams.advance(&s, now.duration_since(last_draw));
        last_draw = now;
        if live && now >= next_sample {
            s = snap.lock().unwrap().clone();
            let counters = if s.mood == Mood::Working {
                net_counters(&s.wan_dev)
            } else {
                None
            };
            traffic.sample(&mut s, now, counters);
            next_sample = now + Duration::from_millis(500);
        }
        s.switching.clone_from(&snap.lock().unwrap().switching);
        let frame = (started.elapsed().as_millis() / 40) as u64;
        terminal.draw(|f| ui(f, &s, frame, beams))?;

        if event::poll(Duration::from_millis(40))? {
            if let Event::Key(key) = event::read()? {
                if key.kind != KeyEventKind::Press {
                    continue;
                }
                match key.code {
                    KeyCode::Char('q') => return Ok(()),
                    KeyCode::Char('c')
                        if key.modifiers.contains(KeyModifiers::CONTROL) =>
                    {
                        return Ok(())
                    }
                    KeyCode::Char('w') if live && s.radio == Radio::Off && s.switching.is_none() => {
                        snap.lock().unwrap().switching = Some("enabling Wi-Fi…".into());
                        let bg = Arc::clone(snap);
                        thread::spawn(move || {
                            let (radio, message) = enable_wifi();
                            {
                                let mut state = bg.lock().unwrap();
                                state.radio = radio;
                                state.switching = Some(message.into());
                            }
                            thread::sleep(Duration::from_secs(2));
                            bg.lock().unwrap().switching = None;
                        });
                    }
                    KeyCode::Char('s' | 'r') if s.radio.disabled() => {}
                    KeyCode::Char('t') if s.radio == Radio::Blocked => {}
                    KeyCode::Char('s' | 'b' | 't') if !live || s.switching.is_some() => {}
                    KeyCode::Char('s') => {
                        snap.lock().unwrap().switching =
                            Some("switching to stargate…".into());
                        let bg = Arc::clone(snap);
                        thread::spawn(move || {
                            let msg = switch_to_dish().unwrap_or_else(|msg| msg);
                            bg.lock().unwrap().switching = Some(msg);
                            thread::sleep(Duration::from_secs(2));
                            bg.lock().unwrap().switching = None;
                        });
                    }
                    KeyCode::Char('t') => {
                        // toggle: associated with the dish → wired, else dish
                        snap.lock().unwrap().switching = Some("toggling…".into());
                        let bg = Arc::clone(snap);
                        thread::spawn(move || {
                            let msg = toggle_path();
                            bg.lock().unwrap().switching = Some(msg);
                            thread::sleep(Duration::from_secs(2));
                            bg.lock().unwrap().switching = None;
                        });
                    }
                    KeyCode::Char('b') => {
                        snap.lock().unwrap().switching = Some("back to wired…".into());
                        let bg = Arc::clone(snap);
                        thread::spawn(move || {
                            let msg = back_to_wired();
                            bg.lock().unwrap().switching = Some(msg);
                            thread::sleep(Duration::from_secs(2));
                            bg.lock().unwrap().switching = None;
                        });
                    }
                    KeyCode::Char('r') => rescan(),
                    _ => {}
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn radio_off_is_not_an_unassociated_or_booting_dish() {
        assert_eq!(Radio::parse("enabled:enabled"), Radio::On);
        assert_eq!(Radio::parse("enabled:disabled"), Radio::Off);
        assert_eq!(Radio::parse("disabled:enabled"), Radio::Blocked);
        assert_eq!(Radio::parse(""), Radio::Unknown);
        for radio in [Radio::On, Radio::Off, Radio::Blocked] {
            let s = Snapshot { radio, mood: Mood::Waiting, ..Default::default() };
            let mut term = Terminal::new(ratatui::backend::TestBackend::new(80, 24)).unwrap();
            term.draw(|f| ui(f, &s, 0, Beams::default())).unwrap();
            let screen: String = term.backend().buffer().content.iter().map(|c| c.symbol()).collect();
            assert_eq!(screen.contains("Wi-Fi off"), radio.disabled());
            assert_eq!(screen.contains("w Wi-Fi on"), radio == Radio::Off);
            assert_eq!(screen.contains("t toggle"), radio != Radio::Blocked);
            assert_eq!(screen.contains("hardware blocked"), radio == Radio::Blocked);
            assert_eq!(screen.contains("not associated"), radio == Radio::On);
            assert_eq!(screen.contains("booting"), radio == Radio::On);
            assert!(screen.contains("q quit") && screen.contains("rx graph"));
        }
    }

    #[test]
    fn beams_meet_on_the_face_without_drifting() {
        let mut s = Snapshot { mood: Mood::Working, ..Default::default() };
        let (cx, cy) = (31usize, 9usize);
        assert_eq!(ART.lines().nth(cy).unwrap().as_bytes()[cx], b'f');
        for (tx, rx) in [(0., 0.), (128., 0.), (0., 128.), (128., 8e6), (8e6, 128.), (8e6, 8e6)] {
            s.tx_rate = tx;
            s.rx_rate = rx;
            let mut beams = Beams::default();
            for top in [0, 3, SKY_ROWS, cy] {
                for frame in [0, 32, 64, 96, 128] {
                    beams.advance(&s, Duration::from_millis(120));
                    let art = art_lines(&s, frame, top, beams);
                    for (y, line) in art.iter().enumerate() {
                        let row: Vec<_> = line.to_string().chars().collect();
                        assert_eq!(line.width(), ART.lines().map(str::len).max().unwrap());
                        if !(top..cy).contains(&y) {
                            assert!(!row.contains(&'█'));
                            continue;
                        }
                        let h = cy - y;
                        for (x, rate) in [(cx - h, tx), (cx + h, rx)] {
                            assert_eq!(row[x] == '█', rate > 0., "{x},{y} frame {frame}");
                            if rate > 0. && h >= 4 {
                                let width = if rate > 1e6 { 7 } else { 3 };
                                let half = width / 2;
                                assert!(row[x-half..=x+half].iter().all(|c| "◥◣◢◤█".contains(*c)));
                                assert!(!"◥◣◢◤█".contains(row[x-half-1]));
                                assert!(!"◥◣◢◤█".contains(row[x+half+1]));
                            }
                        }
                    }
                    // The reflection joins the last beam row, without an air gap.
                    let contact: Vec<_> = art[cy].to_string().chars().collect();
                    assert_eq!(contact[cx] == '▀', tx + rx > 0.);
                    assert_eq!(contact[cx - 1] == '◥', tx > 0.);
                    assert_eq!(contact[cx + 1] == '◤', rx > 0.);
                }
            }
        }
        for mood in [Mood::Wired, Mood::Waiting] {
            s.mood = mood;
            let art = art_lines(&s, 0, 0, Beams::default());
            assert!(art.iter().all(|l| !l.to_string().contains('█')));
            assert_eq!(art[cy].to_string().chars().nth(cx), Some('░'));
        }
    }

    #[test]
    fn pulse_speed_tracks_each_direction_independently() {
        let mut s = Snapshot { mood: Mood::Working, tx_rate: 128., rx_rate: 8e6, ..Default::default() };
        let mut beams = Beams::default();
        beams.advance(&s, Duration::from_millis(100));
        assert!(beams.rx > beams.tx && beams.tx > 0.);
        let previous = beams;
        std::mem::swap(&mut s.tx_rate, &mut s.rx_rate);
        beams.advance(&s, Duration::from_millis(100));
        assert!(beams.tx - previous.tx > beams.rx - previous.rx);
        s.tx_rate = 0.;
        beams.advance(&s, Duration::from_millis(100));
        assert!(beams.tx == 0. && beams.rx > 0.);
    }

    #[test]
    fn face_reflection_fades_without_flashing() {
        let s = Snapshot { mood: Mood::Working, tx_rate: 24000., rx_rate: 380000., ..Default::default() };
        let mut previous: Option<u8> = None;
        let mut tones = std::collections::BTreeSet::new();
        for frame in 0..180 {
            let art = art_lines(&s, frame, 0, Beams::default());
            let (ch, color) = art[7].spans.iter().flat_map(|span| {
                span.content.chars().map(|c| (c, span.style.fg))
            }).nth(40).unwrap();
            assert_eq!(ch, '░');
            let Some(Color::Rgb(_, g, _)) = color else { panic!("no gradient") };
            if let Some(last) = previous { assert!(last.abs_diff(g) < 20); }
            tones.insert(g);
            previous = Some(g);
        }
        assert!(tones.len() > 20);
    }

    #[test]
    fn shimmer_stays_off_the_rim_and_stand() {
        for mood in [Mood::Working, Mood::Waiting, Mood::Wired] {
            let s = Snapshot {
                mood,
                tx_rate: 24000.,
                rx_rate: 380000.,
                ..Default::default()
            };
            let cells = |frame| {
                art_lines(&s, frame, 0, Beams::default()).into_iter().map(|line| {
                    line.spans.iter().flat_map(|span| {
                        span.content.chars().map(|ch| (ch, span.style.fg))
                    }).collect::<Vec<_>>()
                }).collect::<Vec<_>>()
            };
            let start = cells(0);
            let mut shimmer = false;
            for frame in 1..84 {
                let next = cells(frame);
                shimmer |= next[7][40] != start[7][40];
                for (y, row) in ART.lines().enumerate() {
                    for (x, ch) in row.chars().enumerate() {
                        if !matches!(ch, ' ' | 'o' | 't' | 'r' | 'f') {
                            assert_eq!(next[y][x], start[y][x], "{mood:?} at {x},{y}");
                        }
                    }
                }
            }
            assert!(shimmer, "no face shimmer in {mood:?}");
        }
    }

    #[test]
    fn dish_face_responds_to_direction_and_volume() {
        let face = |tx, rx| {
            let s = Snapshot {
                mood: Mood::Working,
                tx_rate: tx,
                rx_rate: rx,
                ..Default::default()
            };
            art_lines(&s, 3, 0, Beams::default()).split_off(SKY_ROWS)
        };
        let idle = face(0., 0.);
        let up = face(8192., 0.);
        let down = face(0., 8192.);
        assert!(idle != up && idle != down && up != down);
        assert!(face(8_000_000., 0.) != up);
        assert!(face(0., 8_000_000.) != down);
    }

    #[test]
    fn both_graphs_fit_on_separate_rows_at_80x24() {
        let mut s = Snapshot { mood: Mood::Working, ..Default::default() };
        s.tx_rate = 8192.;
        s.rx_rate = 8_000_000.;
        s.spark.push(Sample::Rates(s.tx_rate, s.rx_rate));
        let mut term = Terminal::new(ratatui::backend::TestBackend::new(80, 24)).unwrap();
        term.draw(|f| ui(f, &s, 0, Beams::default())).unwrap();
        let screen = term.backend().buffer().content.chunks(80)
            .map(|row| row.iter().map(|c| c.symbol()).collect::<String>())
            .collect::<Vec<_>>().join("\n");
        let face = screen.lines().position(|row| row.contains('░')).unwrap();
        assert!(face >= 5, "leave at least four sky rows above the face");
        assert!(screen.contains('◥') && screen.contains('◤'));
        assert!(screen.contains("tx graph") && screen.contains("rx graph"));
        assert!(screen.lines().any(|r| r.starts_with("tx graph") && r.contains('▂')));
        assert!(screen.lines().any(|r| r.starts_with("rx graph") && r.contains('█')));
        assert!(screen.contains("q quit") && screen.contains("traffic"));
    }

    #[test]
    fn both_graphs_keep_red_outages_across_recovery() {
        let mut t = Traffic::default();
        let mut s = Snapshot { mood: Mood::Working, ..Default::default() };
        let start = Instant::now();
        for (i, mood) in [Mood::Working, Mood::Working, Mood::Waiting, Mood::Waiting, Mood::Working]
            .into_iter().enumerate()
        {
            s.mood = mood;
            t.sample(&mut s, start + Duration::from_secs(i as u64),
                (mood == Mood::Working).then_some((0, 0)));
            if i >= 2 {
                let lines = stats_lines(&s, 64);
                let graphs: Vec<_> = lines.iter().filter(|l| l.to_string().contains("graph")).collect();
                assert_eq!(graphs.len(), 2);
                for line in graphs {
                    assert!(line.to_string().contains('·')); // zero bytes is not a drop
                    assert_eq!(line.spans.iter().filter(|span| span.style.fg == Some(Color::LightRed))
                        .map(|span| span.width()).sum::<usize>(), (i-1).min(2));
                }
            }
        }
    }

    #[test]
    fn session_counts_transitions_and_elapsed_time_not_samples() {
        use Mood::*;
        let mut t = Traffic::default();
        let mut s = Snapshot::default();
        let start = Instant::now();
        for (seconds, mood) in [
            (0, Wired), (5, Waiting), (10, Working), (16, Waiting), (17, Waiting),
            (20, Working), (22, Wired), (30, Working), (36, Waiting), (38, Waiting),
        ] {
            s.mood = mood;
            t.sample(&mut s, start + Duration::from_secs(seconds), None);
        }
        let text = stats_lines(&s, 80).iter().map(Line::to_string).collect::<Vec<_>>().join("\n");
        // 20s monitored: 4s recovered + 2s ongoing, excluding startup and wired.
        assert!(text.contains("2 drops") && text.contains("70.00% up"), "{text}");
        assert!(text.contains("30.00% down") && text.contains("longest 4s"), "{text}");
        assert!(text.contains("down 6s") && text.contains("now 2s"), "{text}");
    }
}
