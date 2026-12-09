// Times min2phase on a corpus: table init, then each solve. Shared by the desktop binary and
// the iOS harness (ios/). Result rows: <label>\t<max_len>\t<micros>\t<solution>
use std::ffi::{c_char, CStr};
use std::fmt::Write as _;
use std::time::Instant;

fn max_rss_kib() -> i64 {
    let mut u: libc::rusage = unsafe { std::mem::zeroed() };
    unsafe { libc::getrusage(libc::RUSAGE_SELF, &mut u) };
    // Apple platforms report bytes, Linux reports KiB.
    if cfg!(target_vendor = "apple") { u.ru_maxrss as i64 / 1024 } else { u.ru_maxrss as i64 }
}

/// Runs the benchmark on `states` (<label>\t<facelets> lines). Returns the init summary line
/// and the result rows.
pub fn run(states: &str) -> (String, String) {
    let rows: Vec<(&str, String)> = states.lines()
        .map(|l| { let mut p = l.splitn(2, '\t'); (p.next().unwrap(), p.next().unwrap().to_string()) })
        .collect();
    let warm = &rows[1].1;
    let rss0 = max_rss_kib();
    let t = Instant::now();
    let _ = min2phase::solve(warm, 21); // first call builds the tables
    let first = t.elapsed().as_micros();
    let t = Instant::now();
    let _ = min2phase::solve(warm, 21);
    let second = t.elapsed().as_micros();
    let rss1 = max_rss_kib();
    let summary = format!("init_us={} (first {} - warm {}) rss_before_kib={} rss_after_kib={}",
                          first - second, first, second, rss0, rss1);
    let mut out = String::new();
    for max_len in [21u8, 20u8] {
        for (label, f) in &rows {
            let t = Instant::now();
            let s = min2phase::solve(f, max_len);
            let us = t.elapsed().as_micros();
            writeln!(out, "{}\t{}\t{}\t{}", label, max_len, us, s.trim()).unwrap();
        }
    }
    (summary, out)
}

/// C entry point for the iOS harness: reads `states_path`, writes the result rows to
/// `results_path`, and the init summary to `summary_path`. Returns 0 on success.
#[no_mangle]
pub extern "C" fn solver_eval_run(states_path: *const c_char, results_path: *const c_char,
                                  summary_path: *const c_char) -> i32 {
    let path = |p: *const c_char| unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned();
    let result = std::panic::catch_unwind(|| -> std::io::Result<()> {
        let states = std::fs::read_to_string(path(states_path))?;
        let (summary, rows) = run(&states);
        std::fs::write(path(results_path), rows)?;
        std::fs::write(path(summary_path), summary + "\n")
    });
    match result { Ok(Ok(())) => 0, Ok(Err(_)) => 1, Err(_) => 2 }
}
