//! Local world supervisor. Only the host owns the control pipe. Long operations
//! run off that pipe, and only one worker can hold the private database at a time.
use serde_json::{json, Value};
use std::{
    env, fs,
    io::{self, BufRead, Read, Seek, SeekFrom, Write},
    path::{Path, PathBuf},
    process::{Command, Stdio},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc,
    },
    thread::{self, JoinHandle},
    time::{Duration, Instant},
};

const LIMIT: u64 = 128 * 1024;
const VERSION: &str = match option_env!("BEZGELOR_SERVER_VERSION") {
    Some(value) => value,
    None => env!("CARGO_PKG_VERSION"),
};
const BAD: &str = "Local Server could not complete the request. Check disk space and try again.";

fn quiet(path: PathBuf) -> Command {
    let mut cmd = Command::new(path);
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x08000000);
    }
    cmd.stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    cmd
}

// The signed executable ends with an archive followed by its little-endian length.
// Never unpack into a saved world or reuse a partially extracted installation.
fn unpack() -> io::Result<()> {
    if Path::new("package").is_dir() {
        return Ok(());
    }
    let mut exe = fs::File::open(env::current_exe()?)?;
    let end = exe.seek(SeekFrom::End(-8))?;
    let mut len = [0; 8];
    exe.read_exact(&mut len)?;
    let size = u64::from_le_bytes(len);
    exe.seek(SeekFrom::Start(
        end.checked_sub(size).ok_or(io::ErrorKind::InvalidData)?,
    ))?;
    let stage = Path::new("unpacking");
    if stage.try_exists()? {
        fs::remove_dir_all(stage)?;
    }
    fs::create_dir(stage)?;
    let mut zip = fs::File::create_new("unpacking/payload.archive")?;
    io::copy(&mut exe.take(size), &mut zip)?;
    drop(zip);
    #[cfg(windows)]
    let tar = PathBuf::from(env::var_os("SystemRoot").ok_or(io::ErrorKind::NotFound)?)
        .join("System32/tar.exe");
    #[cfg(not(windows))]
    let tar = PathBuf::from("/usr/bin/tar");
    let mut extract = quiet(tar);
    #[cfg(not(windows))]
    extract.env_clear().env("PATH", "/usr/bin:/bin");
    if !extract
        .args(["-xf", "payload.archive"])
        .current_dir(stage)
        .status()?
        .success()
    {
        return Err(io::ErrorKind::InvalidData.into());
    }
    fs::remove_file("unpacking/payload.archive")?;
    fs::rename(stage, "package")
}

fn python(op: &str) -> io::Result<Command> {
    #[cfg(windows)]
    let mut cmd = quiet(env::current_dir()?.join("package/python/python.exe"));
    #[cfg(not(windows))]
    let mut cmd = quiet(PathBuf::from("/usr/bin/python3"));
    cmd.args(["-I", "-B", "package/local.py", op]);
    Ok(cmd)
}

fn worker(op: String, folder: Value, stop: Arc<AtomicBool>) -> io::Result<bool> {
    if matches!(op.as_str(), "setup" | "create_test" | "upgrade") {
        unpack()?;
    }
    let mut child = python(&op)?.stdin(Stdio::piped()).spawn()?;
    let mut pipe = child.stdin.take().unwrap();
    if writeln!(pipe, "{folder}").is_err() {
        drop(pipe);
        child.wait()?;
        return Ok(false);
    }
    while !stop.load(Ordering::Acquire) {
        if let Some(status) = child.try_wait()? {
            return Ok(status.success() && !matches!(op.as_str(), "start" | "start_test"));
        }
        thread::sleep(Duration::from_millis(150));
    }
    drop(pipe); // EOF tells the worker to stop the release, then PostgreSQL.
    Ok(child.wait()?.success())
}

struct Job {
    test: bool,
    op: String,
    stop: Arc<AtomicBool>,
    thread: JoinHandle<io::Result<bool>>,
}

#[derive(Default)]
struct Server {
    job: Option<Job>,
    since: Option<Instant>,
    events: Vec<String>,
    checks: Option<Value>,
}

fn idle(installed: bool, account: bool) -> (&'static str, &'static str, &'static str) {
    if !installed {
        (
            "missing",
            "setup",
            "Prepare the server from your own WildStar files.",
        )
    } else if !account {
        (
            "stopped",
            "create_account",
            "Create a separate login for your private world.",
        )
    } else {
        ("stopped", "start", "Your world is saved on this computer.")
    }
}

fn valid(req: &Value, seq: u64) -> bool {
    let action = &req["action"];
    let Some(op) = action["op"].as_str() else {
        return false;
    };
    let world = match op {
        "test_status" | "create_test" | "start_test" | "test_account" | "play_test"
        | "end_test" | "smoke" | "report" | "snapshot" | "reset" => "disposable",
        "setup" | "create_account" | "start" | "stop" | "play" | "portal" | "status" | "logs"
        | "backup" | "restore" => "personal",
        _ => return false,
    };
    let point = matches!(op, "restore" | "reset");
    req["protocol"] == 1
        && req["world"] == world
        && req["request"] == seq
        && action
            .as_object()
            .is_some_and(|a| a.len() == if point { 2 } else { 1 })
        && (!point
            || action["id"]
                .as_u64()
                .is_some_and(|n| (1..=u32::MAX as u64).contains(&n)))
        && if matches!(op, "setup" | "create_test") {
            req["selected"]
                .as_str()
                .is_some_and(|p| Path::new(p).is_absolute())
        } else {
            req["selected"].is_null()
        }
}

// Only numeric, complete snapshots can be selected. Never accept paths on the pipe.
fn points(test: bool) -> Vec<Value> {
    let folder = if test { "../snapshots" } else { "../backups" };
    let mut rows = vec![];
    if let Ok(entries) = fs::read_dir(folder) {
        for entry in entries.flatten() {
            let Ok(id) = entry.file_name().to_string_lossy().parse::<u32>() else {
                continue;
            };
            let Ok(meta) = entry.metadata() else {
                continue;
            };
            if !meta.is_dir() || !entry.path().join("db/PG_VERSION").is_file() {
                continue;
            }
            let time = meta
                .modified()
                .ok()
                .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
                .map_or(0, |d| d.as_secs());
            rows.push(json!({"id":id,"time":time,"size":0}));
        }
    }
    rows.sort_by_key(|r| std::cmp::Reverse(r["id"].as_u64()));
    rows.truncate(100);
    rows
}

fn smoke() -> Value {
    use std::net::{Ipv4Addr, TcpStream};
    let mut results = Vec::new();
    for (step, port) in [
        ("ready", 4002),
        ("auth_listener", 6600),
        ("realm_listener", 23115),
        ("world_listener", 24000),
    ] {
        let start = Instant::now();
        let ok =
            TcpStream::connect_timeout(&(Ipv4Addr::LOCALHOST, port).into(), Duration::from_secs(1))
                .is_ok();
        results.push(json!({"step":step,"outcome":if ok {"pass"} else {"fail"},"ms":start.elapsed().as_millis()}));
    }
    json!(results)
}

impl Server {
    fn finish(&mut self) -> bool {
        self.since = None;
        let job = self.job.take().unwrap();
        let ok = matches!(job.thread.join(), Ok(Ok(true)));
        let event = match (ok, job.op.as_str()) {
            (true, "snapshot" | "backup") => "Recovery point saved.",
            (true, "reset" | "restore") => "World restored.",
            (true, "create_test") => "Test world prepared.",
            (true, "test_account") => "Test login created.",
            (true, "setup") => "World prepared.",
            (true, "create_account") => "Local account created.",
            (true, _) => "Server stopped.",
            _ => "The last operation failed.",
        };
        self.events.push(event.into());
        if self.events.len() > 20 {
            self.events.remove(0);
        }
        ok
    }

    fn handle(&mut self, req: &Value, seq: u64) -> Result<Value, &'static str> {
        if !valid(req, seq) {
            return Err("Unsupported Local Server request.");
        }
        let op = req["action"]["op"].as_str().ok_or(BAD)?;
        if self.job.as_ref().is_some_and(|j| j.thread.is_finished()) && !self.finish() {
            return Err(match fs::read_to_string("step").unwrap_or_default().as_str() {
                "client" => "Choose a WildStar build 16042 Client64 folder with its matching Patch folder in Settings.",
                "extract" => "Could not extract the game tables and terrain. Check the client and available disk space.",
                "ports" => "A required loopback port is busy. Stop other local servers and retry.",
                "account" => "Local account setup failed or timed out. Try again with a new password.",
                "database" => "The private PostgreSQL database could not start or stop. Check free space and port 55436.",
                "server" => "Bezgelor did not start or stopped unexpectedly. Check the local server ports and retry.",
                _ => BAD,
            });
        }
        let test = req["world"] == "disposable";
        let stopped = if test { "end_test" } else { "stop" };
        let play = if test { "play_test" } else { "play" };
        let save = if test { "snapshot" } else { "backup" };
        let restore = if test { "reset" } else { "restore" };
        let dir = Path::new(if test { "../disposable" } else { "../personal" });
        let (stage, next, message) = idle(dir.is_dir(), dir.join("account").is_file());
        let next = match (test, next) {
            (true, "setup") => "create_test",
            (true, "create_account") => "test_account",
            (true, _) => "start_test",
            _ => next,
        };
        if self.job.as_ref().is_some_and(|job| job.test != test) {
            if matches!(op, "status" | "test_status" | "logs") {
                return Ok(
                    json!({"stage":stage,"message":"Stop the other world before using this one."}),
                );
            }
            return Err("The other world is active.");
        }
        let rows = points(test);
        let ready = matches!(next, "start" | "start_test");
        let point = req["action"]["id"].as_u64();
        if !matches!(op, "status" | "logs" | "test_status") {
            match (&self.job, op) {
                (None, action)
                    if action == next
                        || (ready
                            && (action == save
                                || (action == restore
                                    && rows.iter().any(|r| r["id"].as_u64() == point)))) =>
                {
                    let selected = if action == save {
                        let id = rows.first().and_then(|p| p["id"].as_u64()).unwrap_or(0) + 1;
                        json!(id)
                    } else if action == restore {
                        json!(point)
                    } else {
                        req["selected"].clone()
                    };
                    if test {
                        self.checks = None;
                    }
                    for path in ["ready", "step"] {
                        if Path::new(path).try_exists().map_err(|_| BAD)? {
                            fs::remove_file(path).map_err(|_| BAD)?;
                        }
                    }
                    let stop = Arc::new(AtomicBool::new(false));
                    let args = (op.to_owned(), selected, stop.clone());
                    let thread = thread::spawn(move || worker(args.0, args.1, args.2));
                    self.job = Some(Job {
                        test,
                        op: op.into(),
                        stop,
                        thread,
                    });
                }
                (Some(job), action)
                    if action == stopped && matches!(job.op.as_str(), "start" | "start_test") =>
                {
                    job.stop.store(true, Ordering::Release)
                }
                (Some(job), "smoke")
                    if test && self.since.is_some() && !job.stop.load(Ordering::Acquire) =>
                {
                    self.checks = Some(smoke())
                }
                (_, "report") if test && self.checks.is_some() => {}
                (Some(job), "play" | "play_test" | "portal")
                    if self.since.is_some() && !job.stop.load(Ordering::Acquire) =>
                {
                    if !python(op)
                        .and_then(|mut cmd| cmd.status())
                        .is_ok_and(|s| s.success())
                    {
                        return Err("Could not open WildStar or the local portal. Check your game folder and default browser.");
                    }
                }
                _ => return Err("This operation is unavailable in the current server state."),
            }
        }
        let mut caps = if test { vec![] } else { vec!["logs"] };
        let (stage, message) = match &self.job {
            None => {
                caps.push(next);
                if ready {
                    caps.push(save);
                    if !rows.is_empty() {
                        caps.push(restore);
                    }
                }
                (stage, message)
            }
            Some(j) if j.stop.load(Ordering::Acquire) => {
                ("stopping", "Saving the world and stopping local services…")
            }
            Some(j) if matches!(j.op.as_str(), "start" | "start_test") => {
                caps.push(stopped);
                if Path::new("ready").is_file() {
                    if self.since.is_none() {
                        self.since = Some(Instant::now());
                        self.events.push("Server ready on this computer.".into());
                    }
                    caps.extend([play, if test { "smoke" } else { "portal" }]);
                    ("running", "Ready to play on this computer.")
                } else {
                    (
                        "starting",
                        "Starting PostgreSQL and checking the game services…",
                    )
                }
            }
            Some(j) if matches!(j.op.as_str(), "backup" | "snapshot") => {
                ("busy", "Saving a recovery point…")
            }
            Some(j) if matches!(j.op.as_str(), "restore" | "reset") => {
                ("busy", "Restoring the selected copy…")
            }
            Some(j) if matches!(j.op.as_str(), "create_account" | "test_account") => (
                "busy",
                "Finish creating your account in the browser within five minutes.",
            ),
            _ => (
                "busy",
                match fs::read_to_string("step").unwrap_or_default().as_str() {
                    "extract" => "Extracting game data and terrain…",
                    "database" => "Preparing your private database…",
                    _ => "Preparing the server package…",
                },
            ),
        };
        let results = if test { self.checks.as_ref() } else { None };
        if results.is_some() {
            caps.push("report");
        }
        Ok(
            json!({"points":rows,"results":results.cloned().unwrap_or_else(||json!([])),"run":seq,"stage":stage,"message":message,"capabilities":caps,"events":self.events,
            "uptime":self.since.map(|s|s.elapsed().as_secs())}),
        )
    }
}

impl Drop for Server {
    fn drop(&mut self) {
        if let Some(job) = &self.job {
            job.stop.store(true, Ordering::Release);
            self.finish();
        }
    }
}

fn main() -> io::Result<()> {
    let preparing = env::args().skip(1).eq(["--prepare-update"]);
    if !preparing && env::args().skip(1).ne(["--control-stdio"]) {
        return Err(io::ErrorKind::InvalidInput.into());
    }
    env::set_current_dir(env::current_exe()?.parent().unwrap())?;
    let lock = fs::File::options()
        .write(true)
        .create(true)
        .truncate(false)
        .open("../personal.lock")?;
    let exclusive = lock.try_lock().is_ok();
    if preparing {
        // The host holds the old supervisor lock. Work only in a fresh directory.
        let source: PathBuf = serde_json::from_reader(io::stdin().lock().take(LIMIT))?;
        if !exclusive
            || !source.is_absolute()
            || !source.ends_with("personal")
            || Path::new("../personal").try_exists()?
            || Path::new("../disposable").try_exists()?
        {
            return Err(io::ErrorKind::InvalidInput.into());
        }
        if (source.try_exists()? || source.with_file_name("disposable").try_exists()?)
            && !worker(
                "upgrade".into(),
                json!(source),
                Arc::new(AtomicBool::new(false)),
            )?
        {
            return Err(io::Error::other("Server upgrade failed"));
        }
        io::stdout().write_all(b"prepared-v1\n")?;
        return Ok(());
    }
    let mut server = Server::default();
    let mut input = io::stdin().lock();
    for seq in 1u64.. {
        let mut line = Vec::new();
        (&mut input).take(LIMIT + 1).read_until(b'\n', &mut line)?;
        if line.len() as u64 > LIMIT || line.last() != Some(&b'\n') {
            break;
        }
        let req: Value = serde_json::from_slice(&line)?;
        let result = if exclusive {
            server.handle(&req, seq)
        } else {
            Err("Another Local Server is already managing this world.")
        };
        let mut reply = result.unwrap_or_else(|e| json!({"stage":"failed","message":e}));
        reply["request"] = seq.into();
        reply["version"] = VERSION.into();
        reply["protocol"] = 1.into();
        writeln!(io::stdout(), "{reply}")?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn reject_cross_world_and_replayed_requests() {
        let mut r = json!({"protocol":1,"world":"personal","request":1,"action":{"op":"status"},"selected":null});
        assert!(valid(&r, 1));
        assert!(!valid(&r, 2));
        r["world"] = "disposable".into();
        assert!(!valid(&r, 1));
        r["action"]["op"] = "test_status".into();
        assert!(valid(&r, 1));
        r["action"] = json!({"op":"reset","id":42});
        assert!(valid(&r, 1));
        r["action"]["id"] = "../personal".into();
        assert!(!valid(&r, 1));
        r["action"] = json!({"op":"snapshot"});
        r["world"] = "personal".into();
        assert!(!valid(&r, 1));
        r["action"]["op"] = "setup".into();
        assert!(!valid(&r, 1));
        r["selected"] = "relative".into();
        assert!(!valid(&r, 1));
    }
    #[test]
    fn require_setup_then_bootstrap() {
        assert_eq!(idle(false, false).1, "setup");
        assert_eq!(idle(true, false).1, "create_account");
        assert_eq!(idle(true, true).1, "start");
    }
}
