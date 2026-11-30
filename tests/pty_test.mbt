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
/// Whether the runners use the sidecar embedded in `internal/sidecar` for
/// this host instead of one built by `build_sidecar`. Set by
/// `TTY_TEST_SIDECAR=embedded`, which the `embedded-sidecars` workflow uses
/// to run the pty tests against the committed executables.
fn embedded_sidecar() -> Bool {
  @env.get_env_var("TTY_TEST_SIDECAR") is Some("embedded")
}

///|
/// Arguments for a runner. Native runners use `moonbitlang/core/async/tty`
/// directly; wasm runners reach the terminal through the sidecar built by
/// `build_sidecar` (via `TTY_SIDECAR`) or the embedded one if
/// `embedded_sidecar()`.
fn runner_args(
  name : String,
  target~ : String = "native",
) -> Array[String] raise {
  let moon = [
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
  if target != "wasm" {
    return moon
  }
  if embedded_sidecar() {
    // An inherited `TTY_SIDECAR` would silently replace the embedded one.
    if @env.get_env_var("TTY_SIDECAR") is Some(path) && path != "" {
      fail("TTY_TEST_SIDECAR=embedded, but TTY_SIDECAR is set to \{path}")
    }
    moon
  } else if is_windows() {
    ["cmd", "/c", "set TTY_SIDECAR=\{sidecar_path()}&& \{moon.join(" ")}"]
  } else {
    ["env", "TTY_SIDECAR=\{sidecar_path()}", ..moon]
  }
}

///|
fn is_windows() -> Bool {
  @async.platform is Windows
}

///|
fn sidecar_path() -> String {
  let cwd = @env.current_dir().unwrap_or(".")
  let name = if is_windows() { "sidecar.exe" } else { "sidecar" }
  "\{cwd}/\{tests_path("_build/\{name}")}"
}

///|
/// Compile the sidecar for this host with the system C compiler. Every pty
/// test does this into the same directory, which is why `moon.pkg` sets
/// `max_concurrent_tests = 1`: concurrent compilers trample each other's
/// object files. Nothing to build if `embedded_sidecar()`.
async fn build_sidecar() -> Unit {
  if embedded_sidecar() {
    return
  }
  @fs.mkdir(tests_path("_build"), allow_exist=true)
  // `cl` reports errors on stdout, so keep both streams for the message.
  let (exit, output) = if is_windows() {
    @process.collect_output_merged("cl", [
      "/nologo",
      "/O2",
      "/Fe:\{sidecar_path()}",
      "/Fo:\{tests_path("_build")}\\",
      tests_path("../sidecar/sidecar.c"),
    ])
  } else {
    @process.collect_output_merged("cc", [
      "-O2",
      "-o",
      sidecar_path(),
      tests_path("../sidecar/sidecar.c"),
    ])
  }
  guard exit is 0 else { fail("build sidecar failed: \{output.text()}") }
}

///|
async fn read_until_text(
  pty : @pty.Pty,
  text : String,
  timeout_ms~ : Int32 = 10000,
) -> String {
  let reader = pty.reader()
  let needle = @utf8.encode(text)
  let buf = Buffer()
  @async.with_timeout(timeout_ms, () => {
    for ;; {
      let tmp = FixedArray::make(1024, b'\x00')
      guard reader.read(tmp) is n && n > 0 else { break }
      buf.write_bytesview(tmp.unsafe_reinterpret_as_bytes()[:n])
      if buf.to_bytes().find(needle) is Some(_) {
        break
      }
    }
  })
  @utf8.decode(buf.to_bytes())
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
  if target == "wasm" {
    build_sidecar()
  }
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
async test "Tty::open" {
  @async.with_task_group() <| group => {
    build_runner("open")
    let pty = @pty.spawn(
      group,
      runner_args("open"),
      cols=100,
      rows=30,
      no_wait=true,
    )
    defer pty.close()
    let output = read_until_text(pty, "open-write: ok")
    assert_true(output.contains("open: ok"))
    assert_true(output.contains("rows: 30"))
    assert_true(output.contains("cols: 100"))
    assert_true(output.contains("open-write: ok"))
    debug_inspect(pty.wait(), content="0")
  }
}

///|
async test "resize event" {
  @async.with_task_group() <| group => {
    build_runner("resize")
    let pty = @pty.spawn(
      group,
      runner_args("resize"),
      cols=100,
      rows=30,
      no_wait=true,
    )
    defer pty.close()
    assert_true(read_until_text(pty, "ready").contains("ready"))
    pty.write(b"x")
    assert_true(read_until_text(pty, "armed").contains("armed"))
    pty.resize(cols=101, rows=31)
    let output = read_until_text(pty, "resize:")
    assert_true(output.contains("resize: rows=31 cols=101"))
    debug_inspect(pty.wait(), content="0")
  }
}

///|
async test "Tty::open on wasm through the sidecar" {
  @async.with_task_group() <| group => {
    build_runner("open", target="wasm")
    build_sidecar()
    let pty = @pty.spawn(
      group,
      runner_args("open", target="wasm"),
      cols=100,
      rows=30,
      no_wait=true,
    )
    defer pty.close()
    let output = read_until_text(pty, "open-write: ok", timeout_ms=30000)
    assert_true(output.contains("open: ok"))
    assert_true(output.contains("rows: 30"))
    assert_true(output.contains("cols: 100"))
    assert_true(output.contains("open-write: ok"))
    debug_inspect(pty.wait(), content="0")
  }
}

///|
async test "resize event on wasm through the sidecar" {
  @async.with_task_group() <| group => {
    build_runner("resize", target="wasm")
    build_sidecar()
    let pty = @pty.spawn(
      group,
      runner_args("resize", target="wasm"),
      cols=100,
      rows=30,
      no_wait=true,
    )
    defer pty.close()
    assert_true(
      read_until_text(pty, "ready", timeout_ms=30000).contains("ready"),
    )
    pty.write(b"x")
    assert_true(read_until_text(pty, "armed").contains("armed"))
    pty.resize(cols=101, rows=31)
    let output = read_until_text(pty, "resize:")
    assert_true(output.contains("resize: rows=31 cols=101"))
    debug_inspect(pty.wait(), content="0")
  }
}
