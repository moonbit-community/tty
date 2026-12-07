///|
fn tests_path(name : String) -> String {
  match @env.current_dir() {
    Some(cwd) if cwd.has_suffix("/tests") || cwd.has_suffix("\\tests") => name
    _ => "tests/\{name}"
  }
}

///|
fn target_dir(name : String) -> String {
  tests_path("_build/\{name}-run")
}

///|
/// Arguments for a runner. Native runners use `moonbitlang/core/async/tty`
/// directly; wasm runners use the embedded sidecar for this host (unless
/// `TTY_SIDECAR` is set in the environment).
fn runner_args(name : String, target~ : String = "native") -> Array[String] {
  [
    "moon",
    "-C",
    tests_path(name),
    "run",
    ".",
    "--target",
    target,
    "--target-dir",
    target_dir(name),
  ]
}

///|
fn is_windows() -> Bool {
  @async.platform is Windows
}

///|
async fn build_runner(name : String, target~ : String = "native") -> Unit {
  let (exit, _, stderr) = @process.collect_output("moon", [
    "-C",
    tests_path(name),
    "run",
    ".",
    "--build-only",
    "--target",
    target,
    "--target-dir",
    target_dir(name),
  ])
  guard exit is 0 else { fail("build \{name} runner failed: \{stderr.text()}") }
}

///|
async fn read_until_or_fail(
  pty : @pty.Pty,
  sep : StringView,
  timeout_ms~ : Int32 = 10000,
) -> String {
  let reader = pty.reader()
  match @async.with_timeout(timeout_ms, () => reader.read_until(sep)) {
    Some(text) => text
    None => fail("pty closed before matching \{sep}")
  }
}

///|
async fn run_query_test(
  group : @async.TaskGroup[Unit],
  target~ : String = "native",
  start_timeout_ms~ : Int32 = 10000,
) -> Unit {
  if is_windows() {
    // Windows ConPTY intercepts CPR/DA1/OSC queries and synthesizes its own
    // replies instead of forwarding the raw query bytes to the PTY master.
    return
  }
  build_runner("query", target~)
  let pty = @pty.spawn(
    group,
    runner_args("query", target~),
    cols=100,
    rows=30,
    no_wait=true,
  )
  defer pty.close()
  ignore(read_until_or_fail(pty, "\u{1B}[6n", timeout_ms=start_timeout_ms))
  pty.write(b"a\x1b[7;9R")
  let cpr = read_until_or_fail(pty, "\u{1B}]10;?\u{1B}\\")
  pty.write(b"\x1b[I\x1b]10;rgb:ff/00/80\x07")
  ignore(read_until_or_fail(pty, "\u{1B}]11;?\u{1B}\\"))
  pty.write(b"\x1b]11;rgb:0000/ffff/0000\x1b\\")
  ignore(read_until_or_fail(pty, "\u{1B}]12;?\u{1B}\\"))
  pty.write(b"\x1b]12;rgb:0/0/f\x07")
  let colors = read_until_or_fail(pty, "\u{1B}[?u\u{1B}[c")
  pty.write(b"b\x1b[?1u")
  let kitty_yes = read_until_or_fail(pty, "\u{1B}[?u\u{1B}[c")
  pty.write(b"\x1b[?1;2c")
  let kitty_no = read_until_or_fail(pty, "\n")
  assert_true(cpr.contains("cpr: row=7 col=9"))
  assert_true(cpr.contains("after-cpr: char=a"))
  assert_true(
    colors.contains("colors: fg=65535,0,32896 bg=0,65535,0 cursor=0,0,65535"),
  )
  assert_true(colors.contains("after-colors: focus-in"))
  assert_true(kitty_yes.contains("kitty-yes: true"))
  assert_true(kitty_yes.contains("after-kitty: char=b"))
  assert_true(kitty_no.contains("kitty-no: false"))
  debug_inspect(pty.wait(), content="0")
}

///|
async test "terminal queries preserve interleaved input" {
  @async.with_task_group() <| group => { run_query_test(group) }
}

///|
async test "terminal queries preserve interleaved input on wasm through the sidecar" {
  @async.with_task_group() <| group => {
    run_query_test(group, target="wasm", start_timeout_ms=30000)
  }
}

///|
async fn run_open_test(
  group : @async.TaskGroup[Unit],
  target~ : String = "native",
  start_timeout_ms~ : Int32 = 10000,
) -> Unit {
  build_runner("open", target~)
  let pty = @pty.spawn(
    group,
    runner_args("open", target~),
    cols=100,
    rows=30,
    no_wait=true,
  )
  defer pty.close()
  let output = read_until_or_fail(
    pty,
    "open-write: ok",
    timeout_ms=start_timeout_ms,
  )
  assert_true(output.contains("open: ok"))
  assert_true(output.contains("rows: 30"))
  assert_true(output.contains("cols: 100"))
  if target == "native" {
    ignore(read_until_or_fail(pty, "reopen-ready"))
    pty.write(b"ab")
    let reopen = read_until_or_fail(pty, "reopen-done")
    assert_true(reopen.contains("reopen: a,b"))
  }
  debug_inspect(pty.wait(), content="0")
}

///|
async fn run_resize_test(
  group : @async.TaskGroup[Unit],
  target~ : String = "native",
  start_timeout_ms~ : Int32 = 10000,
) -> Unit {
  build_runner("resize", target~)
  let pty = @pty.spawn(
    group,
    runner_args("resize", target~),
    cols=100,
    rows=30,
    no_wait=true,
  )
  defer pty.close()
  ignore(read_until_or_fail(pty, "ready", timeout_ms=start_timeout_ms))
  pty.write(b"x")
  ignore(read_until_or_fail(pty, "armed"))
  pty.resize(cols=101, rows=31)
  ignore(read_until_or_fail(pty, "resize: rows=31 cols=101"))
  debug_inspect(pty.wait(), content="0")
}

///|
async test "Tty::open" {
  @async.with_task_group() <| group => { run_open_test(group) }
}

///|
async test "resize event" {
  @async.with_task_group() <| group => { run_resize_test(group) }
}

///|
async test "Tty::open on wasm through the sidecar" {
  @async.with_task_group() <| group => {
    run_open_test(group, target="wasm", start_timeout_ms=30000)
  }
}

///|
async test "resize event on wasm through the sidecar" {
  @async.with_task_group() <| group => {
    run_resize_test(group, target="wasm", start_timeout_ms=30000)
  }
}
