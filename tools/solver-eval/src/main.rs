// Times min2phase on a corpus: table init, then each solve. Output per state:
// <label>\t<max_len>\t<micros>\t<solution>
use std::io::Write;
use std::time::Instant;

fn max_rss_kib() -> i64 {
    let mut u: libc::rusage = unsafe { std::mem::zeroed() };
    unsafe { libc::getrusage(libc::RUSAGE_SELF, &mut u) };
    if cfg!(target_os = "macos") { u.ru_maxrss / 1024 } else { u.ru_maxrss }
}

fn main() {
    let path = std::env::args().nth(1).expect("states file");
    let rows: Vec<(String, String)> = std::fs::read_to_string(path).unwrap().lines()
        .map(|l| { let mut p = l.splitn(2, '\t'); (p.next().unwrap().to_string(), p.next().unwrap().to_string()) })
        .collect();
    let warm = rows[1].1.clone();
    let rss0 = max_rss_kib();
    let t = Instant::now();
    let _ = min2phase::solve(&warm, 21); // first call builds the tables
    let first = t.elapsed().as_micros();
    let t = Instant::now();
    let _ = min2phase::solve(&warm, 21);
    let second = t.elapsed().as_micros();
    let rss1 = max_rss_kib();
    eprintln!("init_us={} (first {} - warm {}) rss_before_kib={} rss_after_kib={}", first - second, first, second, rss0, rss1);
    let out = std::io::stdout();
    let mut out = out.lock();
    for max_len in [21u8, 20u8] {
        for (label, f) in &rows {
            let t = Instant::now();
            let s = min2phase::solve(f, max_len);
            let us = t.elapsed().as_micros();
            writeln!(out, "{}\t{}\t{}\t{}", label, max_len, us, s.trim()).unwrap();
        }
    }
}
