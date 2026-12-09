// Desktop benchmark: prints result rows to stdout and the init summary to stderr.
fn main() {
    let path = std::env::args().nth(1).expect("states file");
    let (summary, rows) = solver_eval::run(&std::fs::read_to_string(path).unwrap());
    eprintln!("{}", summary);
    print!("{}", rows);
}
