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
  let kitty_gfx_query = "\u{1B}_Gi=2147483647,s=1,v=1,a=q,t=d,f=24;AAAA\u{1B}\\\u{1B}[c"
  let kitty_no = read_until_or_fail(pty, kitty_gfx_query)
  // Send interleaved key + Kitty OK + trailing Primary DA; the query must drain
  // the DA so the subsequent kitty keyboard query still observes its own reply.
  pty.write(b"g\x1b_Gi=2147483647;OK\x1b\\\x1b[?1;2c")
  let gfx_yes = read_until_or_fail(pty, "\u{1B}[?u\u{1B}[c")
  pty.write(b"\x1b[?1u")
  let kitty_after_gfx = read_until_or_fail(pty, kitty_gfx_query)
  pty.write(b"\x1b[?1;2c")
  let gfx_no = read_until_or_fail(pty, kitty_gfx_query)
  pty.write(b"\x1b_Gi=2147483647;EINVAL\x1b\\\x1b[?1;2c")
  let gfx_err = read_until_or_fail(pty, "\u{1B}[14t\u{1B}[c")
  pty.write(b"w\x1b[4;720;1280t\x1b[?1;2c")
  let win_px = read_until_or_fail(pty, "\u{1B}[16t\u{1B}[c")
  pty.write(b"c\x1b[6;18;9t\x1b[?1;2c")
  let cell_px = read_until_or_fail(pty, "\u{1B}[14t\u{1B}[c")
  pty.write(b"\x1b[?1;2c")
  let win_px_none = read_until_or_fail(pty, "\u{1B}[16t\u{1B}[c")
  pty.write(b"\x1b[6;0;0t\x1b[?1;2cz")
  let cell_px_zero_and_writes = read_until_or_fail(pty, "gfx-writes: done\n")
  let expected_chunked = "\u{1B}_Ga=t,f=100,t=d,q=2,m=1,i=42;" +
    "QUFB".repeat(1024) +
    "\u{1B}\\\u{1B}_Gq=2,m=0;QQ==\u{1B}\\"
  let expected_writes = expected_chunked +
    "\u{1B}_Ga=T,f=100,t=d,q=2,i=7,c=4,r=2,C=1;YWJj\u{1B}\\" +
    "\u{1B}_Ga=p,q=2,i=7,p=1,z=-1\u{1B}\\" +
    "\u{1B}_Ga=d,d=I,i=7,p=1,q=2\u{1B}\\" +
    "\u{1B}_Ga=t,f=24,s=1,v=1,t=d,o=z,q=2,i=8;AQID\u{1B}\\" +
    "\u{1B}_Ga=d,d=A,q=2\u{1B}\\"
  assert_true(cpr.contains("cpr: row=7 col=9"))
  assert_true(cpr.contains("after-cpr: char=a"))
  assert_true(
    colors.contains("colors: fg=65535,0,32896 bg=0,65535,0 cursor=0,0,65535"),
  )
  assert_true(colors.contains("after-colors: focus-in"))
  assert_true(kitty_yes.contains("kitty-yes: true"))
  assert_true(kitty_yes.contains("after-kitty: char=b"))
  assert_true(kitty_no.contains("kitty-no: false"))
  assert_true(gfx_yes.contains("gfx-yes: true"))
  assert_true(gfx_yes.contains("after-gfx: char=g"))
  assert_true(kitty_after_gfx.contains("kitty-after-gfx: true"))
  assert_true(gfx_no.contains("gfx-no: false"))
  assert_true(gfx_err.contains("gfx-err: false"))
  assert_true(win_px.contains("win-px: width=1280 height=720"))
  assert_true(win_px.contains("after-win-px: char=w"))
  assert_true(cell_px.contains("cell-px: width=9 height=18"))
  assert_true(cell_px.contains("after-cell-px: char=c"))
  assert_true(win_px_none.contains("win-px-none: none"))
  assert_true(cell_px_zero_and_writes.contains("cell-px-zero: none"))
  assert_true(cell_px_zero_and_writes.contains("after-cell-px-zero: char=z"))
  assert_true(cell_px_zero_and_writes.contains(expected_writes))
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
