///|
const CliBaseUrl : String = "https://cli.moonbitlang.com"

///|
const SiteUrl : String = "https://www.moonbitlang.com"

///|
const UpdatesUrl : String = "https://www.moonbitlang.com/updates/"

///|
const DocsUrl : String = "https://docs.moonbitlang.com"

///|
const DownloadUrl : String = "https://www.moonbitlang.com/download/"

///|
const DefaultPinnedVersion : String = "1.0.0-rc1+3c0520448"

///|
const EscTimeoutMs : Int32 = 50

///|
const SpinnerTickMs : Int32 = 80

///|
const ProgressEmitIntervalMs : Int64 = 60

///|
const MaxHttpRedirects : Int32 = 5

///|
let spinner_frames : Array[String] = [
  "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏",
]

///|
priv suberror InstallerError {
  UnsupportedPlatform(String)
  MissingMoonHome
  HttpStatus(url~ : String, code~ : Int32, reason~ : String)
  TooManyRedirects(String)
  ChecksumMismatch(expected~ : String, actual~ : String)
  InvalidChecksum(String)
  CommandFailed(command~ : String, exit_code~ : Int32, output~ : String)
}

///|
fn InstallerError::message(self : InstallerError) -> String {
  match self {
    UnsupportedPlatform(name) => "Unsupported platform: \{name}"
    MissingMoonHome => "MOON_HOME / HOME is not set"
    HttpStatus(url~, code~, reason~) =>
      "HTTP \{code} \{reason} while fetching \{url}"
    TooManyRedirects(url) => "Too many redirects while fetching \{url}"
    ChecksumMismatch(expected~, actual~) =>
      "SHA-256 mismatch: expected \{short_sha256(expected)}, got \{short_sha256(actual)}"
    InvalidChecksum(raw) =>
      "Invalid SHA-256 output: \{first_non_empty_line(raw)}"
    CommandFailed(command~, exit_code~, output~) => {
      let summary = first_non_empty_line(output)
      if summary.length() == 0 {
        "\{command} exited with status \{exit_code}"
      } else {
        "\{command} failed (\{exit_code}): \{summary}"
      }
    }
  }
}

///|
priv struct Palette {
  muted : @color.Color
  accent : @color.Color
  brand : @color.Color
  link : @color.Color
  success : @color.Color
  warning : @color.Color
  error : @color.Color
}

///|
fn is_light_background(bg : @color.Rgb16) -> Bool {
  // Rec. 709 relative luminance scaled by 10_000 against 50% of 65_535.
  let luma = bg.red * 2126 + bg.green * 7152 + bg.blue * 722
  luma >= 327_675_000
}

///|
fn palette_for_background(bg : @color.Rgb16?) -> Palette {
  match bg {
    Some(rgb) if is_light_background(rgb) =>
      {
        muted: Basic(BrightBlack),
        accent: Basic(Blue),
        brand: Basic(Magenta),
        link: Basic(Blue),
        success: Basic(Green),
        warning: Rgb(180, 83, 9),
        error: Basic(Red),
      }
    Some(_) =>
      {
        muted: Basic(BrightBlack),
        accent: Basic(BrightCyan),
        brand: Basic(BrightMagenta),
        link: Basic(Cyan),
        success: Basic(BrightGreen),
        warning: Basic(BrightYellow),
        error: Basic(BrightRed),
      }
    None =>
      {
        muted: Basic(BrightBlack),
        accent: Basic(Cyan),
        brand: Basic(Magenta),
        link: Basic(Cyan),
        success: Basic(Green),
        warning: Basic(Yellow),
        error: Basic(Red),
      }
  }
}

///|
async fn detect_palette(tty : @tty.Tty) -> Palette {
  let bg = tty.query_default_background_color(timeout_ms=100) catch {
    _ => None
  }
  palette_for_background(bg)
}

///|
priv struct CliConfig {
  moon_home_override : String?
  version_override : String?
  dev_target : Bool
  force : Bool
  dry_run : Bool
}

///|
priv struct ChannelOption {
  name : String
  version : String
  description : String
  is_nightly : Bool
  editable : Bool
}

///|
priv struct SelectorFrame {
  commands : Array[@tty.Command]
  total_lines : Int32
  cursor_row : Int32
}

///|
priv struct InstallPlan {
  version : String
  target : String
  moon_home : String
  toolchain_url : String
  sha256_url : String
  bin_sha256_url : String
  core_url : String
  toolchain_filename : String
  core_filename : String
  is_nightly : Bool
  force : Bool
  dry_run : Bool
}

///|
priv enum StepStatus {
  Pending
  Active(String)
  Done(String)
  Failed
}

///|
priv struct StepRow {
  title : String
  link_label : String?
  link_url : String?
  mut status : StepStatus
}

///|
priv struct InstallUiState {
  plan : InstallPlan
  steps : Array[StepRow]
  mut overall_percent : Int32
  mut indeterminate : Bool
  mut failed_message : String?
  mut spinner_index : Int32
  mut rendered_lines : Int32
  mut cols : Int32
}

///|
priv struct VerifiedVersions {
  lines : Array[String]
}

///|
priv enum InstallMsg {
  Tick
  Resize(Int32)
  CancelRequested
  StepStarted(
    index~ : Int32,
    detail~ : String,
    percent~ : Int32,
    indeterminate~ : Bool,
  )
  StepProgress(
    index~ : Int32,
    detail~ : String,
    percent~ : Int32,
    indeterminate~ : Bool,
  )
  StepDone(index~ : Int32, detail~ : String, percent~ : Int32)
  StepFailed(index~ : Int32, message~ : String)
  Finished(VerifiedVersions)
}

///|
priv enum InstallOutcome {
  Completed(VerifiedVersions)
  Failed(percent~ : Int32)
  Cancelled
}

///|
priv enum UpToDateStatus {
  UpToDate(VerifiedVersions)
  NeedsInstall
}

///|
priv enum SelectionOutcome {
  Chosen(ChannelOption)
  Quit
}

///|
fn parse_cli(argv : ArrayView[String]) -> CliConfig raise {
  let cmd = @argparse.Command(
    "installer",
    about="MoonBit toolchain installer frontend powered by moonbit-community/tty.",
    flags=[
      @argparse.FlagArg(
        "dev",
        long="dev",
        about="Append -dev to the target triple (same as MOONBIT_INSTALL_DEV=1)",
      ),
      @argparse.FlagArg(
        "force",
        short='f',
        long="force",
        about="Force reinstall even if the target version is already installed",
      ),
      @argparse.FlagArg(
        "dry-run",
        long="dry-run",
        about="Simulate installation without network or filesystem writes",
      ),
    ],
    options=[
      @argparse.OptionArg(
        "moon-home",
        long="moon-home",
        about="Override installation directory (defaults to MOON_HOME or ~/.moon)",
      ),
      @argparse.OptionArg(
        "version",
        short='v',
        long="version",
        about="Pin an explicit MoonBit version as the default channel",
      ),
    ],
  )
  let matches = cmd.parse(argv~)
  let dev_env = match @env.get_env_var("MOONBIT_INSTALL_DEV") {
    Some(value) => value.trim().length() > 0
    None => false
  }
  {
    moon_home_override: matches.values.get("moon-home").map(vs => vs[0]),
    version_override: matches.values.get("version").map(vs => vs[0]),
    dev_target: matches.flags.get("dev").unwrap_or(false) || dev_env,
    force: matches.flags.get("force").unwrap_or(false),
    dry_run: matches.flags.get("dry-run").unwrap_or(false),
  }
}

///|
fn encode_version_for_url(version : String) -> String {
  let builder = StringBuilder()
  for ch in version {
    if ch == '+' {
      builder.write_string("%2B")
    } else {
      builder.write_char(ch)
    }
  }
  builder.to_string()
}

///|
fn target_from_uname(uname_ms : String, dev_target~ : Bool = false) -> String? {
  let base = match uname_ms.trim().to_owned() {
    "Darwin arm64" => Some("darwin-aarch64")
    "Linux x86_64" => Some("linux-x86_64")
    "Linux aarch64" => Some("linux-aarch64")
    _ => None
  }
  match base {
    Some(triple) =>
      if dev_target {
        Some("\{triple}-dev")
      } else {
        Some(triple)
      }
    None => None
  }
}

///|
fn build_install_plan(
  channel : ChannelOption,
  target : String,
  moon_home : String,
  force : Bool,
  dry_run : Bool,
) -> InstallPlan {
  let encoded_version = encode_version_for_url(channel.version)
  let toolchain_filename = "moonbit-\{target}.tar.gz"
  let core_filename = "core-\{channel.version}.tar.gz"
  let toolchain_url = "\{CliBaseUrl}/binaries/\{encoded_version}/\{toolchain_filename}"
  let sha256_url = "\{toolchain_url}.sha256"
  let bin_sha256_url = "\{CliBaseUrl}/binaries/\{encoded_version}/moonbit-\{target}.sha256"
  let core_url = "\{CliBaseUrl}/cores/core-\{encoded_version}.tar.gz"
  {
    version: channel.version,
    target,
    moon_home,
    toolchain_url,
    sha256_url,
    bin_sha256_url,
    core_url,
    toolchain_filename,
    core_filename,
    is_nightly: channel.is_nightly,
    force,
    dry_run,
  }
}

///|
fn default_channels(
  pinned_version : String,
  version_override : String?,
) -> Array[ChannelOption] {
  let channels : Array[ChannelOption] = []
  match version_override {
    Some(ver) =>
      channels.push({
        name: ver,
        version: ver,
        description: "Requested via --version",
        is_nightly: ver == "nightly",
        editable: false,
      })
    None => ()
  }
  channels.push({
    name: "latest",
    version: "latest",
    description: "Recommended stable release",
    is_nightly: false,
    editable: false,
  })
  channels.push({
    name: "nightly",
    version: "nightly",
    description: "Daily build (+ LLVM core bundle)",
    is_nightly: true,
    editable: false,
  })
  channels.push({
    name: "custom",
    version: pinned_version,
    description: "Enter version (default: \{pinned_version})",
    is_nightly: pinned_version == "nightly",
    editable: true,
  })
  channels
}

///|
fn sanitize_version_input(text : StringView) -> String {
  let builder = StringBuilder()
  for ch in text {
    let code = ch.to_int()
    if code >= 0x21 && code != 0x7F {
      builder.write_char(ch)
    }
  }
  builder.to_string()
}

///|
fn pop_last_char(text : String) -> String {
  let chars = text.iter().collect()
  if chars.length() == 0 {
    ""
  } else {
    let builder = StringBuilder()
    for i in 0..<(chars.length() - 1) {
      builder.write_char(chars[i])
    }
    builder.to_string()
  }
}

///|
fn tildify(path : String, home : String?) -> String {
  match home {
    Some(home_dir) if home_dir.length() > 0 => {
      let prefix = if home_dir.has_suffix("/") {
        home_dir
      } else {
        "\{home_dir}/"
      }
      if path == home_dir {
        "~"
      } else if path.has_prefix(prefix) {
        let rest = path[prefix.length():].to_owned()
        "~/\{rest}"
      } else {
        path
      }
    }
    _ => path
  }
}

///|
fn file_uri(path : String) -> String {
  if path.has_prefix("/") {
    "file://\{path}"
  } else {
    "file:///\{path}"
  }
}

///|
fn clamp_percent(value : Int32) -> Int32 {
  if value < 0 {
    0
  } else if value > 100 {
    100
  } else {
    value
  }
}

///|
fn interpolate_percent(
  start_pct : Int32,
  end_pct : Int32,
  downloaded : Int64,
  total : Int64?,
) -> Int32 {
  match total {
    Some(total_bytes) if total_bytes > 0L => {
      let span = (end_pct - start_pct).to_int64()
      let clamped = if downloaded > total_bytes {
        total_bytes
      } else if downloaded < 0L {
        0L
      } else {
        downloaded
      }
      let offset = (clamped * span / total_bytes).to_int()
      clamp_percent(start_pct + offset)
    }
    _ => clamp_percent(start_pct)
  }
}

///|
fn format_bytes(bytes : Int64) -> String {
  if bytes < 1024L {
    "\{bytes} B"
  } else if bytes < 1024L * 1024L {
    let tenths = bytes * 10L / 1024L
    let whole = tenths / 10L
    let frac = tenths % 10L
    "\{whole}.\{frac} KB"
  } else {
    let tenths = bytes * 10L / (1024L * 1024L)
    let whole = tenths / 10L
    let frac = tenths % 10L
    "\{whole}.\{frac} MB"
  }
}

///|
fn format_duration_ms(ms : Int64) -> String {
  let clamped = if ms < 0L { 0L } else { ms }
  let tenths = clamped / 100L
  let whole = tenths / 10L
  let frac = tenths % 10L
  "\{whole}.\{frac}s"
}

///|
fn format_download_detail(
  downloaded : Int64,
  total : Int64?,
  elapsed_ms : Int64,
) -> String {
  let speed = if elapsed_ms >= 200L {
    let bps = downloaded * 1000L / elapsed_ms
    "  \{format_bytes(bps)}/s"
  } else {
    ""
  }
  match total {
    Some(total_bytes) if total_bytes > 0L => {
      let pct = clamp_percent((downloaded * 100L / total_bytes).to_int())
      "\{format_bytes(downloaded)} / \{format_bytes(total_bytes)} (\{pct}%)\{speed}"
    }
    _ => "\{format_bytes(downloaded)}\{speed}"
  }
}

///|
fn render_bar(
  percent : Int32,
  width : Int32,
  indeterminate : Bool,
  tick : Int32,
) -> String {
  let safe_width = if width < 8 { 8 } else { width }
  let builder = StringBuilder()
  if indeterminate {
    let span = 6
    let pos = tick % (safe_width + span)
    for i in 0..<safe_width {
      if i >= pos - span && i < pos {
        builder.write_char('━')
      } else {
        builder.write_char('─')
      }
    }
  } else {
    let clamped = clamp_percent(percent)
    let filled = clamped * safe_width / 100
    for i in 0..<safe_width {
      if i < filled {
        builder.write_char('█')
      } else {
        builder.write_char('░')
      }
    }
  }
  builder.to_string()
}

///|
fn pad_right(text : String, width : Int32) -> String {
  if text.length() >= width {
    text
  } else {
    text + String::make(width - text.length(), ' ')
  }
}

///|
fn parse_non_empty_lines(text : String) -> Array[String] {
  let lines : Array[String] = []
  for line in text.split("\n") {
    let trimmed = line.trim().to_owned()
    if trimmed.length() > 0 {
      lines.push(trimmed)
    }
  }
  lines
}

///|
fn parse_sha256_hex(text : String) -> String? {
  let line = first_non_empty_line(text)
  let builder = StringBuilder()
  for ch in line {
    if ch == ' ' || ch == '\t' {
      break
    }
    if (ch >= '0' && ch <= '9') || (ch >= 'a' && ch <= 'f') {
      builder.write_char(ch)
    } else if ch >= 'A' && ch <= 'F' {
      builder.write_char((ch.to_int() + 32).unsafe_to_char())
    } else {
      return None
    }
  }
  let hex = builder.to_string()
  if hex.length() == 64 {
    Some(hex)
  } else {
    None
  }
}

///|
fn parse_sha256_manifest(text : String) -> Map[String, String] {
  let entries : Map[String, String] = Map([])
  for raw_line in text.split("\n") {
    let line = raw_line.trim().to_owned()
    if line.length() == 0 {
      continue
    }
    guard parse_sha256_hex(line) is Some(hex) else { continue }
    let rest = line[64:].trim().to_owned()
    if rest.length() == 0 {
      continue
    }
    let normalized = if rest.has_prefix("./") {
      rest[2:].to_owned()
    } else if rest.has_prefix("*") {
      rest[1:].to_owned()
    } else {
      rest
    }
    if normalized.length() > 0 {
      entries[normalized] = hex
    }
  }
  entries
}

///|
fn short_sha256(hex : String) -> String {
  if hex.length() <= 20 {
    hex
  } else {
    let head = hex[:10].to_owned()
    let tail = hex[hex.length() - 6:].to_owned()
    "\{head}…\{tail}"
  }
}

///|
fn first_non_empty_line(text : String) -> String {
  for line in text.split("\n") {
    let trimmed = line.trim().to_owned()
    if trimmed.length() > 0 {
      return trimmed
    }
  }
  ""
}

///|
fn progress_state_for(state : InstallUiState) -> @tty.ProgressState {
  if state.failed_message is Some(_) {
    Error(clamp_percent(state.overall_percent))
  } else if state.indeterminate {
    Indeterminate
  } else {
    Normal(clamp_percent(state.overall_percent))
  }
}

///|
fn make_steps(plan : InstallPlan) -> Array[StepRow] {
  [
    {
      title: "Download",
      link_label: Some(plan.toolchain_filename),
      link_url: Some(plan.toolchain_url),
      status: Pending,
    },
    {
      title: "Verify checksum",
      link_label: Some("sha256"),
      link_url: Some(plan.sha256_url),
      status: Pending,
    },
    {
      title: "Extract toolchain & symlinks",
      link_label: None,
      link_url: None,
      status: Pending,
    },
    {
      title: "Download",
      link_label: Some(plan.core_filename),
      link_url: Some(plan.core_url),
      status: Pending,
    },
    {
      title: "Extract moonbitlang/core",
      link_label: None,
      link_url: None,
      status: Pending,
    },
    {
      title: "Bundle standard library (moon bundle)",
      link_label: None,
      link_url: None,
      status: Pending,
    },
    {
      title: "Check moon version --all",
      link_label: None,
      link_url: None,
      status: Pending,
    },
  ]
}

///|
fn new_ui_state(plan : InstallPlan, cols : Int32) -> InstallUiState {
  {
    plan,
    steps: make_steps(plan),
    overall_percent: 0,
    indeterminate: true,
    failed_message: None,
    spinner_index: 0,
    rendered_lines: 0,
    cols,
  }
}

///|
fn push_link(
  cmds : Array[@tty.Command],
  url : String,
  label : String,
  fg : @color.Color,
  underline~ : Bool = true,
) -> Unit {
  cmds.push(BeginHyperlink(url, id=None))
  cmds.push(SetForeground(fg))
  if underline {
    cmds.push(SetUnderline)
  }
  cmds.push(Print(label))
  cmds.push(ResetStyle)
  cmds.push(EndHyperlink)
}

///|
fn build_header_commands(
  dry_run : Bool,
  palette : Palette,
) -> Array[@tty.Command] {
  let cmds : Array[@tty.Command] = [
    Print("\r\n  "),
    SetBold,
    SetForeground(palette.brand),
    Print("◐  "),
    BeginHyperlink(SiteUrl, id=None),
    SetForeground(palette.accent),
    Print("MoonBit"),
    EndHyperlink,
    ResetForeground,
    Print(" Toolchain Installer"),
    ResetStyle,
  ]
  if dry_run {
    cmds.push(Print("  "))
    cmds.push(SetForeground(palette.warning))
    cmds.push(Print("[dry-run]"))
    cmds.push(ResetStyle)
  }
  cmds.push(Print("   "))
  push_link(cmds, UpdatesUrl, "Updates ↗", palette.link)
  cmds.push(SetForeground(palette.muted))
  cmds.push(Print(" · "))
  cmds.push(ResetStyle)
  push_link(cmds, DocsUrl, "Docs ↗", palette.link)
  cmds.push(Print("\r\n\r\n"))
  cmds
}

///|
fn build_selector_commands(
  channels : Array[ChannelOption],
  selected : Int32,
  editing : Bool,
  custom_input : String,
  input_error : String?,
  prev_lines : Int32,
  prev_cursor_row : Int32,
  palette : Palette,
) -> SelectorFrame {
  let cmds : Array[@tty.Command] = [
    BeginSynchronizedUpdate,
    DisableAutoWrap,
    HideCursor,
  ]
  if prev_cursor_row > 0 {
    cmds.push(CursorUp(prev_cursor_row))
  }
  if prev_lines > 0 {
    cmds.push(CursorHorizontalAbsolute(1))
  }
  let mut lines = 0
  cmds.push(SetBold)
  if editing {
    cmds.push(
      Print(
        "  Enter custom version (Enter to install, Ctrl-U to clear, Esc to go back):",
      ),
    )
  } else {
    cmds.push(
      Print(
        "  Select channel (↑/↓ or 1-\{channels.length()}, Enter to continue, q to quit):",
      ),
    )
  }
  cmds.push(ResetStyle)
  cmds.push(EraseLineRight)
  cmds.push(Print("\r\n"))
  lines = lines + 1
  for i in 0..<channels.length() {
    let ch = channels[i]
    let is_selected = i == selected
    if is_selected {
      cmds.push(SetBold)
      cmds.push(SetForeground(palette.accent))
      cmds.push(Print("    ❯ \{i + 1}. \{pad_right(ch.name, 10)}"))
      cmds.push(ResetStyle)
      cmds.push(Print(" \{ch.description}"))
    } else {
      cmds.push(SetForeground(palette.muted))
      cmds.push(
        Print("      \{i + 1}. \{pad_right(ch.name, 10)} \{ch.description}"),
      )
      cmds.push(ResetStyle)
    }
    cmds.push(EraseLineRight)
    cmds.push(Print("\r\n"))
    lines = lines + 1
  }
  let mut version_row : Int32? = None
  if editing {
    cmds.push(EraseLineRight)
    cmds.push(Print("\r\n"))
    lines = lines + 1
    version_row = Some(lines)
    cmds.push(SetBold)
    cmds.push(SetForeground(palette.accent))
    cmds.push(Print("  Version: "))
    cmds.push(ResetStyle)
    cmds.push(Print(custom_input))
    match input_error {
      Some(msg) => {
        cmds.push(Print("  "))
        cmds.push(SetForeground(palette.error))
        cmds.push(Print(msg))
        cmds.push(ResetStyle)
      }
      None => ()
    }
    cmds.push(EraseLineRight)
    cmds.push(Print("\r\n"))
    lines = lines + 1
  }
  if prev_lines > lines {
    let extra = prev_lines - lines
    for _ in 0..<extra {
      cmds.push(EraseLineRight)
      cmds.push(Print("\r\n"))
    }
    cmds.push(CursorUp(extra))
  }
  let cursor_row = match version_row {
    Some(row) => {
      let up = lines - row
      if up > 0 {
        cmds.push(CursorUp(up))
      }
      cmds.push(CursorHorizontalAbsolute(12 + custom_input.length()))
      cmds.push(ShowCursor)
      row
    }
    None => lines
  }
  cmds.push(EnableAutoWrap)
  cmds.push(EndSynchronizedUpdate)
  { commands: cmds, total_lines: lines, cursor_row, }
}

///|
fn build_install_frame_commands(
  state : InstallUiState,
  home : String?,
  palette : Palette,
) -> (Array[@tty.Command], Int32) {
  let cmds : Array[@tty.Command] = [
    BeginSynchronizedUpdate,
    DisableAutoWrap,
    SetProgress(progress_state_for(state)),
  ]
  if state.rendered_lines > 0 {
    cmds.push(CursorUp(state.rendered_lines))
    cmds.push(CursorHorizontalAbsolute(1))
  }
  let mut lines = 0
  // Summary line
  cmds.push(Print("  "))
  cmds.push(SetBold)
  cmds.push(Print("Installing "))
  cmds.push(SetForeground(palette.accent))
  cmds.push(Print(state.plan.version))
  cmds.push(ResetStyle)
  cmds.push(SetForeground(palette.muted))
  cmds.push(Print("  →  "))
  cmds.push(ResetStyle)
  push_link(
    cmds,
    file_uri(state.plan.moon_home),
    tildify(state.plan.moon_home, home),
    palette.success,
  )
  cmds.push(SetForeground(palette.muted))
  cmds.push(Print("  [\{state.plan.target}]"))
  cmds.push(ResetStyle)
  cmds.push(EraseLineRight)
  cmds.push(Print("\r\n"))
  lines = lines + 1
  cmds.push(EraseLineRight)
  cmds.push(Print("\r\n"))
  lines = lines + 1
  // Step rows
  let spinner = spinner_frames[state.spinner_index % spinner_frames.length()]
  for step in state.steps {
    cmds.push(Print("    "))
    match step.status {
      Pending => {
        cmds.push(SetForeground(palette.muted))
        cmds.push(Print("·  "))
      }
      Active(_) => {
        cmds.push(SetForeground(palette.accent))
        cmds.push(Print("\{spinner}  "))
      }
      Done(_) => {
        cmds.push(SetForeground(palette.success))
        cmds.push(Print("✓  "))
      }
      Failed => {
        cmds.push(SetForeground(palette.error))
        cmds.push(Print("✗  "))
      }
    }
    cmds.push(ResetStyle)
    match (step.link_label, step.link_url) {
      (Some(label), Some(url)) => {
        cmds.push(Print("\{step.title} "))
        push_link(cmds, url, label, palette.link)
        let used = step.title.length() + 1 + label.length()
        if used < 38 {
          cmds.push(Print(String::make(38 - used, ' ')))
        } else {
          cmds.push(Print("  "))
        }
      }
      _ => cmds.push(Print(pad_right(step.title, 38)))
    }
    match step.status {
      Pending => {
        cmds.push(SetForeground(palette.muted))
        cmds.push(Print("pending"))
        cmds.push(ResetStyle)
      }
      Active(detail) => cmds.push(Print(detail))
      Done(detail) => {
        cmds.push(SetForeground(palette.success))
        cmds.push(Print(detail))
        cmds.push(ResetStyle)
      }
      Failed => {
        cmds.push(SetForeground(palette.error))
        cmds.push(Print("failed"))
        cmds.push(ResetStyle)
      }
    }
    cmds.push(EraseLineRight)
    cmds.push(Print("\r\n"))
    lines = lines + 1
  }
  cmds.push(EraseLineRight)
  cmds.push(Print("\r\n"))
  lines = lines + 1
  // Progress bar row
  let bar_width = if state.cols > 64 { 32 } else { 20 }
  let bar = render_bar(
    state.overall_percent,
    bar_width,
    state.indeterminate,
    state.spinner_index,
  )
  cmds.push(Print("    "))
  match state.failed_message {
    Some(err_msg) => {
      cmds.push(SetForeground(palette.error))
      cmds.push(Print(bar))
      cmds.push(Print("  ERROR"))
      cmds.push(ResetStyle)
      cmds.push(EraseLineRight)
      cmds.push(Print("\r\n"))
      lines = lines + 1
      cmds.push(Print("    "))
      cmds.push(SetForeground(palette.error))
      cmds.push(Print(err_msg))
      cmds.push(ResetStyle)
      cmds.push(EraseLineRight)
      cmds.push(Print("\r\n"))
      lines = lines + 1
    }
    None => {
      cmds.push(SetForeground(palette.accent))
      cmds.push(Print(bar))
      cmds.push(ResetStyle)
      if state.indeterminate {
        cmds.push(SetForeground(palette.warning))
        cmds.push(Print("  working..."))
      } else {
        cmds.push(SetBold)
        cmds.push(Print("  \{clamp_percent(state.overall_percent)}%"))
      }
      cmds.push(ResetStyle)
      cmds.push(SetForeground(palette.muted))
      cmds.push(Print("   (Ctrl-C to cancel)"))
      cmds.push(ResetStyle)
      cmds.push(EraseLineRight)
      cmds.push(Print("\r\n"))
      lines = lines + 1
    }
  }
  cmds.push(EnableAutoWrap)
  cmds.push(EndSynchronizedUpdate)
  (cmds, lines)
}

///|
fn build_up_to_date_commands(
  plan : InstallPlan,
  versions : VerifiedVersions,
  palette : Palette,
) -> Array[@tty.Command] {
  let cmds : Array[@tty.Command] = [
    BeginSynchronizedUpdate,
    CursorHorizontalAbsolute(1),
    EraseLineRight,
    Print("  "),
    SetBold,
    SetForeground(palette.success),
    Print("✓  MoonBit (\{plan.version}) is already up to date!"),
    ResetStyle,
    Print("\r\n\r\n"),
  ]
  for line in versions.lines {
    cmds.push(Print("    \{line}\r\n"))
  }
  cmds.push(Print("\r\n"))
  cmds.push(SetForeground(palette.muted))
  cmds.push(Print("    Use --force (-f) to reinstall anyway.\r\n\r\n"))
  cmds.push(ResetStyle)
  cmds.push(EndSynchronizedUpdate)
  cmds
}

///|
fn build_completion_commands(
  versions : VerifiedVersions,
  path_export : String,
  palette : Palette,
) -> Array[@tty.Command] {
  let cmds : Array[@tty.Command] = [
    BeginSynchronizedUpdate,
    Print("\r\n  "),
    SetBold,
    SetForeground(palette.success),
    Print("✓  MoonBit installed successfully!"),
    ResetStyle,
    Print("\r\n\r\n"),
  ]
  for line in versions.lines {
    cmds.push(Print("    \{line}\r\n"))
  }
  cmds.push(Print("\r\n"))
  cmds.push(SetBold)
  cmds.push(Print("    Add to your shell profile:\r\n"))
  cmds.push(ResetStyle)
  cmds.push(SetBold)
  cmds.push(SetForeground(palette.warning))
  cmds.push(Print("      \{path_export}\r\n"))
  cmds.push(ResetStyle)
  cmds.push(SetForeground(palette.muted))
  cmds.push(Print("      moon help\r\n\r\n"))
  cmds.push(ResetStyle)
  cmds.push(EndSynchronizedUpdate)
  cmds
}

///|
fn shell_path_export(moon_home : String, home : String?) -> String {
  let bin_dir = "\{moon_home}/bin"
  let rendered = match home {
    Some(home_dir) if home_dir.length() > 0 => {
      let prefix = if home_dir.has_suffix("/") {
        home_dir
      } else {
        "\{home_dir}/"
      }
      if bin_dir.has_prefix(prefix) {
        let rest = bin_dir[prefix.length():].to_owned()
        "$HOME/\{rest}"
      } else {
        bin_dir
      }
    }
    _ => bin_dir
  }
  let shell = @env.get_env_var("SHELL").unwrap_or("")
  if shell.has_suffix("/fish") || shell == "fish" {
    "fish_add_path \"\{rendered}\""
  } else {
    "export PATH=\"\{rendered}:$PATH\""
  }
}

///|
async fn detect_host_target(dev_target : Bool) -> String {
  let result = @process.run(
    "uname",
    ["-ms"],
    stdin=Empty,
    stdout=Collect,
    stderr=DuplicateStdout,
    accepted_exit_code=_ => true,
  ) catch {
    _ => raise UnsupportedPlatform("non-Unix host")
  }
  let text = result.stdout_text() catch { _ => "" }
  if result.exit_code != 0 {
    raise UnsupportedPlatform(text.trim().to_owned())
  }
  match target_from_uname(text, dev_target~) {
    Some(triple) => triple
    None => raise UnsupportedPlatform(text.trim().to_owned())
  }
}

///|
async fn detect_pinned_version() -> String {
  try {
    let text = @fs.read_text(".moonbit-version").trim().to_owned()
    if text.length() > 0 {
      text
    } else {
      DefaultPinnedVersion
    }
  } catch {
    _ => DefaultPinnedVersion
  }
}

///|
fn resolve_moon_home(
  config : CliConfig,
  home : String?,
) -> String raise InstallerError {
  match config.moon_home_override {
    Some(dir) if dir.trim().length() > 0 => dir.trim().to_owned()
    _ =>
      match @env.get_env_var("MOON_HOME") {
        Some(dir) if dir.trim().length() > 0 => dir.trim().to_owned()
        _ =>
          match home {
            Some(home_dir) if home_dir.trim().length() > 0 =>
              "\{home_dir.trim()}/.moon"
            _ => raise MissingMoonHome
          }
      }
  }
}

///|
fn query_cols(tty : @tty.Tty) -> Int32 {
  try tty.window_size() catch {
    _ => 80
  } noraise {
    size => if size.cols < 40 { 80 } else { size.cols }
  }
}

///|
async fn open_stream_following_redirects(
  url : String,
) -> (@http.ResponseHeader, @http.ClientConnection) {
  let mut current = url
  for _ in 0..<MaxHttpRedirects {
    let (response, conn) = @http.get_stream(current)
    let code = response.code
    if code == 301 || code == 302 || code == 303 || code == 307 || code == 308 {
      conn.close()
      match response.headers.get(@http.CaseInsensitiveString("location")) {
        Some(next_url) if next_url.length() > 0 => {
          current = next_url
          continue
        }
        _ => raise HttpStatus(url=current, code~, reason=response.reason)
      }
    }
    if code < 200 || code >= 300 {
      conn.close()
      raise HttpStatus(url=current, code~, reason=response.reason)
    }
    return (response, conn)
  }
  raise TooManyRedirects(url)
}

///|
fn parse_content_length(response : @http.ResponseHeader) -> Int64? {
  match response.headers.get(@http.CaseInsensitiveString("content-length")) {
    Some(raw) =>
      try @string.parse_int64(raw.trim()) catch {
        _ => None
      } noraise {
        value => if value > 0L { Some(value) } else { None }
      }
    None => None
  }
}

///|
async fn download_archive(
  url : String,
  dest_path : String,
  step_index : Int32,
  start_pct : Int32,
  end_pct : Int32,
  events : @aqueue.Queue[InstallMsg],
) -> String {
  events.put(
    StepStarted(
      index=step_index,
      detail="connecting...",
      percent=start_pct,
      indeterminate=true,
    ),
  )
  let (response, conn) = open_stream_following_redirects(url)
  defer conn.close()
  let total = parse_content_length(response)
  let file = @fs.create(dest_path, allow_existing=true, permission=0o644)
  defer file.close()
  let started_at = @async.now()
  let mut last_emit = started_at - ProgressEmitIntervalMs
  let mut downloaded = 0L
  while true {
    match conn.read() {
      Some(chunk) => {
        file.write(chunk[:])
        downloaded = downloaded + chunk.length().to_int64()
        let now = @async.now()
        if now - last_emit >= ProgressEmitIntervalMs {
          last_emit = now
          let elapsed = now - started_at
          let pct = interpolate_percent(start_pct, end_pct, downloaded, total)
          events.put(
            StepProgress(
              index=step_index,
              detail=format_download_detail(downloaded, total, elapsed),
              percent=pct,
              indeterminate=total is None,
            ),
          )
        }
      }
      None => break
    }
  }
  let elapsed = @async.now() - started_at
  let speed = if elapsed >= 100L {
    " (\{format_bytes(downloaded * 1000L / elapsed)}/s)"
  } else {
    ""
  }
  "\{format_bytes(downloaded)} in \{format_duration_ms(elapsed)}\{speed}"
}

///|
async fn fetch_text_following_redirects(url : String) -> String {
  let (_, conn) = open_stream_following_redirects(url)
  defer conn.close()
  let bytes = conn.read_all()
  @utf8.decode(bytes)
}

///|
async fn compute_file_sha256(path : String) -> String {
  let output = run_checked_command("shasum", ["-a", "256", path]) catch {
    _ => run_checked_command("sha256sum", [path])
  }
  match parse_sha256_hex(output) {
    Some(hex) => hex
    None => raise InvalidChecksum(output)
  }
}

///|
async fn verify_archive_sha256(
  sha256_url : String,
  archive_path : String,
) -> String {
  let raw_expected = fetch_text_following_redirects(sha256_url) catch {
    InstallerError::HttpStatus(code=403 | 404, ..) =>
      return "skipped (not published)"
    err => raise err
  }
  let expected = match parse_sha256_hex(raw_expected) {
    Some(hex) => hex
    None => raise InvalidChecksum(raw_expected)
  }
  let actual = compute_file_sha256(archive_path)
  if actual != expected {
    raise ChecksumMismatch(expected~, actual~)
  }
  short_sha256(actual)
}

///|
async fn run_checked_command(
  program : String,
  args : Array[String],
  extra_env~ : Map[String, String] = Map([]),
) -> String {
  let result = @process.run(
    program,
    args,
    extra_env~,
    stdin=Empty,
    stdout=Collect,
    stderr=DuplicateStdout,
    accepted_exit_code=_ => true,
  )
  let text = result.stdout_text() catch { _ => "" }
  if result.exit_code != 0 {
    raise CommandFailed(
      command=program,
      exit_code=result.exit_code,
      output=text,
    )
  }
  text
}

///|
async fn chmod_bin_dir(bin_dir : String) -> Unit {
  let entries = @fs.readdir(bin_dir)
  for entry in entries {
    let path = "\{bin_dir}/\{entry}"
    let kind = @fs.kind(path) catch { _ => continue }
    if kind is Regular {
      @fs.chmod(path, 0o755)
    }
  }
  let tcc_path = "\{bin_dir}/internal/tcc"
  if @fs.exists(tcc_path) {
    @fs.chmod(tcc_path, 0o755)
  }
}

///|
fn build_path_env(bin_dir : String) -> Map[String, String] {
  let path_val = match @env.get_env_var("PATH") {
    Some(existing) if existing.length() > 0 => "\{bin_dir}:\{existing}"
    _ => bin_dir
  }
  { "PATH": path_val }
}

///|
async fn run_dry_install_pipeline(
  plan : InstallPlan,
  events : @aqueue.Queue[InstallMsg],
) -> Unit {
  // Step 0: Simulated toolchain download
  let total_tc : Int64 = 93_714_025L
  events.put(
    StepStarted(index=0, detail="connecting...", percent=0, indeterminate=true),
  )
  @async.sleep(320)
  for tick in 1..<=22 {
    let dl = total_tc * tick.to_int64() / 22L
    let pct = interpolate_percent(0, 52, dl, Some(total_tc))
    events.put(
      StepProgress(
        index=0,
        detail=format_download_detail(dl, Some(total_tc), tick.to_int64() * 90L),
        percent=pct,
        indeterminate=false,
      ),
    )
    @async.sleep(75)
  }
  events.put(
    StepDone(index=0, detail="89.4 MB in 1.7s (52.6 MB/s)", percent=52),
  )
  // Step 1: Verify SHA-256
  events.put(
    StepStarted(
      index=1,
      detail="checking sha256...",
      percent=54,
      indeterminate=false,
    ),
  )
  @async.sleep(260)
  events.put(StepDone(index=1, detail="2f7c2a55ef…7ce0b5", percent=56))
  // Step 2: Extract toolchain
  events.put(
    StepStarted(
      index=2,
      detail="extracting binaries & moonx symlink...",
      percent=59,
      indeterminate=false,
    ),
  )
  @async.sleep(450)
  events.put(
    StepDone(index=2, detail="moon, moonc, moonrun, moonx", percent=65),
  )
  // Step 3: Simulated core download
  let total_core : Int64 = 2_971_498L
  events.put(
    StepStarted(index=3, detail="connecting...", percent=65, indeterminate=true),
  )
  @async.sleep(200)
  for tick in 1..<=10 {
    let dl = total_core * tick.to_int64() / 10L
    let pct = interpolate_percent(65, 82, dl, Some(total_core))
    events.put(
      StepProgress(
        index=3,
        detail=format_download_detail(
          dl,
          Some(total_core),
          tick.to_int64() * 70L,
        ),
        percent=pct,
        indeterminate=false,
      ),
    )
    @async.sleep(65)
  }
  events.put(StepDone(index=3, detail="2.8 MB in 0.7s (4.0 MB/s)", percent=82))
  // Step 4: Extract core
  events.put(
    StepStarted(
      index=4,
      detail="extracting to lib/core...",
      percent=84,
      indeterminate=false,
    ),
  )
  @async.sleep(320)
  events.put(StepDone(index=4, detail="extracted lib/core", percent=86))
  // Step 5: Bundle core (OSC 9;4 Indeterminate)
  events.put(
    StepStarted(
      index=5,
      detail="moon bundle --all",
      percent=86,
      indeterminate=true,
    ),
  )
  @async.sleep(1100)
  events.put(
    StepDone(
      index=5,
      detail=if plan.is_nightly {
        "bundled all + llvm + wasm-gc"
      } else {
        "bundled all + wasm-gc"
      },
      percent=96,
    ),
  )
  // Step 6: Check moon version --all
  events.put(
    StepStarted(
      index=6,
      detail="running moon version --all...",
      percent=98,
      indeterminate=false,
    ),
  )
  @async.sleep(240)
  events.put(StepDone(index=6, detail="ok (dry-run)", percent=100))
  events.put(
    Finished({
      lines: [
        "moon 0.1.20261207 (dry-run) \{plan.moon_home}/bin/moon",
        "moonc v\{plan.version} (dry-run) \{plan.moon_home}/bin/moonc",
        "moonrun 0.1.20261207 (dry-run) \{plan.moon_home}/bin/moonrun",
      ],
    }),
  )
}

///|
async fn run_real_install_pipeline(
  plan : InstallPlan,
  events : @aqueue.Queue[InstallMsg],
) -> Unit {
  let moon_home = plan.moon_home
  let bin_dir = "\{moon_home}/bin"
  let lib_dir = "\{moon_home}/lib"
  let moon_exe = "\{bin_dir}/moon"
  let toolchain_dest = "\{moon_home}/.moonbit.tar.gz"
  let core_dest = "\{lib_dir}/.core.tar.gz"
  @fs.mkdir(moon_home, recursive=true, allow_existing=true)
  defer (@fs.remove(toolchain_dest, allow_missing=true) catch { _ => () })
  defer (@fs.remove(core_dest, allow_missing=true) catch { _ => () })
  // Step 0: Download toolchain
  let tc_summary = download_archive(
    plan.toolchain_url,
    toolchain_dest,
    0,
    0,
    52,
    events,
  ) catch {
    err => {
      events.put(StepFailed(index=0, message=format_error(err)))
      return
    }
  }
  events.put(StepDone(index=0, detail=tc_summary, percent=52))
  // Step 1: Verify SHA-256 checksum
  events.put(
    StepStarted(
      index=1,
      detail="fetching .sha256 & hashing archive...",
      percent=54,
      indeterminate=false,
    ),
  )
  let sha_summary = verify_archive_sha256(plan.sha256_url, toolchain_dest) catch {
    err => {
      events.put(StepFailed(index=1, message=format_error(err)))
      return
    }
  }
  events.put(StepDone(index=1, detail=sha_summary, percent=56))
  // Step 2: Extract toolchain & permissions
  events.put(
    StepStarted(
      index=2,
      detail="clearing old lib/include & extracting...",
      percent=58,
      indeterminate=false,
    ),
  )
  try {
    @fs.remove(lib_dir, recursive=true, allow_missing=true)
    @fs.remove("\{moon_home}/include", recursive=true, allow_missing=true)
    ignore(
      run_checked_command("tar", [
        "xf",
        toolchain_dest,
        "--directory=\{moon_home}",
      ]),
    )
    @fs.remove("\{bin_dir}/moonx", allow_missing=true)
    @fs.symlink(target="moon", "\{bin_dir}/moonx")
    @fs.remove(toolchain_dest, allow_missing=true)
    chmod_bin_dir(bin_dir)
  } catch {
    err => {
      events.put(StepFailed(index=2, message=format_error(err)))
      return
    }
  }
  events.put(
    StepDone(index=2, detail="extracted binaries + moonx symlink", percent=65),
  )
  // Step 3: Download core
  @fs.mkdir(lib_dir, recursive=true, allow_existing=true)
  let core_summary = download_archive(
    plan.core_url,
    core_dest,
    3,
    65,
    82,
    events,
  ) catch {
    err => {
      events.put(StepFailed(index=3, message=format_error(err)))
      return
    }
  }
  events.put(StepDone(index=3, detail=core_summary, percent=82))
  // Step 4: Extract core
  events.put(
    StepStarted(
      index=4,
      detail="extracting core into lib/core...",
      percent=84,
      indeterminate=false,
    ),
  )
  try {
    @fs.remove("\{lib_dir}/core", recursive=true, allow_missing=true)
    ignore(
      run_checked_command("tar", ["xf", core_dest, "--directory=\{lib_dir}"]),
    )
    @fs.remove(core_dest, allow_missing=true)
  } catch {
    err => {
      events.put(StepFailed(index=4, message=format_error(err)))
      return
    }
  }
  events.put(StepDone(index=4, detail="extracted lib/core", percent=86))
  // Step 5: Bundle core (indeterminate OSC 9;4)
  let env_with_bin = build_path_env(bin_dir)
  let core_dir = "\{lib_dir}/core"
  events.put(
    StepStarted(
      index=5,
      detail="moon bundle --all",
      percent=86,
      indeterminate=true,
    ),
  )
  let bundle_started = @async.now()
  try {
    ignore(
      run_checked_command(
        moon_exe,
        ["-C", core_dir, "bundle", "--warn-list", "-a", "--all"],
        extra_env=env_with_bin,
      ),
    )
    if plan.is_nightly {
      events.put(
        StepProgress(
          index=5,
          detail="moon bundle --target llvm",
          percent=91,
          indeterminate=true,
        ),
      )
      ignore(
        run_checked_command(
          moon_exe,
          ["-C", core_dir, "bundle", "--warn-list", "-a", "--target", "llvm"],
          extra_env=env_with_bin,
        ),
      )
    }
    events.put(
      StepProgress(
        index=5,
        detail="moon bundle --target wasm-gc",
        percent=94,
        indeterminate=true,
      ),
    )
    ignore(
      run_checked_command(
        moon_exe,
        [
          "-C", core_dir, "bundle", "--warn-list", "-a", "--target", "wasm-gc", "--quiet",
        ],
        extra_env=env_with_bin,
      ),
    )
  } catch {
    err => {
      events.put(StepFailed(index=5, message=format_error(err)))
      return
    }
  }
  let bundle_elapsed = @async.now() - bundle_started
  events.put(
    StepDone(
      index=5,
      detail="bundled in \{format_duration_ms(bundle_elapsed)}",
      percent=96,
    ),
  )
  // Step 6: Check moon version --all
  events.put(
    StepStarted(
      index=6,
      detail="running moon version --all...",
      percent=98,
      indeterminate=false,
    ),
  )
  let versions = try {
    let out = run_checked_command(
      moon_exe,
      ["version", "--all"],
      extra_env=env_with_bin,
    )
    { lines: parse_non_empty_lines(out), }
  } catch {
    err => {
      events.put(StepFailed(index=6, message=format_error(err)))
      return
    }
  }
  let summary = if versions.lines.length() > 0 {
    versions.lines[0]
  } else {
    "ok"
  }
  events.put(StepDone(index=6, detail=summary, percent=100))
  events.put(Finished(versions))
}

///|
fn format_error(err : Error) -> String {
  match err {
    InstallerError::UnsupportedPlatform(_) as e => e.message()
    InstallerError::MissingMoonHome as e => e.message()
    InstallerError::HttpStatus(..) as e => e.message()
    InstallerError::TooManyRedirects(_) as e => e.message()
    InstallerError::ChecksumMismatch(..) as e => e.message()
    InstallerError::InvalidChecksum(_) as e => e.message()
    InstallerError::CommandFailed(..) as e => e.message()
    other => "\{other}"
  }
}

///|
async fn park_below_selector(
  tty : @tty.Tty,
  total_lines : Int32,
  cursor_row : Int32,
) -> Unit {
  if cursor_row < total_lines {
    tty.execute([
      HideCursor,
      CursorDown(total_lines - cursor_row),
      CursorHorizontalAbsolute(1),
    ])
  }
}

///|
async fn select_channel(
  tty : @tty.Tty,
  channels : Array[ChannelOption],
  palette : Palette,
) -> SelectionOutcome {
  let mut selected : Int32 = 0
  let mut editing = false
  let mut custom_input = ""
  let mut input_error : String? = None
  let mut rendered_lines : Int32 = 0
  let mut cursor_row : Int32 = 0
  tty.with_bracketed_paste(() => {
    tty.with_cursor_style(SteadyBar, () => {
      tty.hide_cursor()
      defer @async.protect_from_cancel(() => tty.show_cursor())
      while true {
        let frame = build_selector_commands(
          channels, selected, editing, custom_input, input_error, rendered_lines,
          cursor_row, palette,
        )
        tty.execute(frame.commands)
        rendered_lines = frame.total_lines
        cursor_row = frame.cursor_row
        match tty.read_event(esc_timeout_ms=EscTimeoutMs) {
          None => {
            park_below_selector(tty, rendered_lines, cursor_row)
            return Quit
          }
          Some(Input(Key(key))) =>
            if editing {
              match key.code {
                Char('c') if key.modifiers.ctrl() => {
                  park_below_selector(tty, rendered_lines, cursor_row)
                  return Quit
                }
                Escape => {
                  editing = false
                  input_error = None
                }
                Enter => {
                  let ver = custom_input.trim().to_owned()
                  if ver.length() == 0 {
                    input_error = Some("version cannot be empty")
                  } else {
                    park_below_selector(tty, rendered_lines, cursor_row)
                    return Chosen({
                      name: "custom",
                      version: ver,
                      description: "Custom version (\{ver})",
                      is_nightly: ver == "nightly",
                      editable: true,
                    })
                  }
                }
                Backspace => {
                  custom_input = pop_last_char(custom_input)
                  input_error = None
                }
                Char('u') if key.modifiers.ctrl() => {
                  custom_input = ""
                  input_error = None
                }
                Text =>
                  match key.text {
                    Some(text) => {
                      let cleaned = sanitize_version_input(text)
                      if cleaned.length() > 0 {
                        custom_input = custom_input + cleaned
                        input_error = None
                      }
                    }
                    None => ()
                  }
                Char(ch) if !key.modifiers.ctrl() && !key.modifiers.alt() => {
                  let raw = key.text.unwrap_or([ch])
                  let cleaned = sanitize_version_input(raw)
                  if cleaned.length() > 0 {
                    custom_input = custom_input + cleaned
                    input_error = None
                  }
                }
                _ => ()
              }
            } else {
              match key.code {
                Char('c') if key.modifiers.ctrl() => return Quit
                Char('q') | Char('Q') | Escape => return Quit
                Enter => {
                  let chosen = channels[selected]
                  if chosen.editable {
                    editing = true
                    custom_input = chosen.version
                    input_error = None
                  } else {
                    return Chosen(chosen)
                  }
                }
                Up | Char('k') | Char('K') =>
                  selected = if selected == 0 {
                    channels.length() - 1
                  } else {
                    selected - 1
                  }
                Down | Char('j') | Char('J') =>
                  selected = (selected + 1) % channels.length()
                Char('1') => selected = 0
                Char('2') if channels.length() >= 2 => selected = 1
                Char('3') if channels.length() >= 3 => selected = 2
                Char('4') if channels.length() >= 4 => selected = 3
                _ => ()
              }
            }
          Some(Input(Paste(text))) if editing => {
            let cleaned = sanitize_version_input(text)
            if cleaned.length() > 0 {
              custom_input = custom_input + cleaned
              input_error = None
            }
          }
          Some(Resize(_)) => ()
          Some(_) => ()
        }
      }
      Quit
    })
  })
}

///|
async fn run_install_session(
  tty : @tty.Tty,
  plan : InstallPlan,
  home : String?,
  palette : Palette,
) -> InstallOutcome {
  let ui = new_ui_state(plan, query_cols(tty))
  let mut outcome : InstallOutcome = Cancelled
  tty.hide_cursor()
  defer @async.protect_from_cancel(() => tty.show_cursor())
  tty.with_progress(Indeterminate, () => {
    let events : @aqueue.Queue[InstallMsg] = @aqueue.Queue(kind=Blocking(64))
    @async.with_task_group(group => {
      group.spawn_bg(no_wait=true, () => {
        while true {
          let ev = tty.read_event(esc_timeout_ms=EscTimeoutMs) catch {
            _ => {
              events.put(CancelRequested)
              return
            }
          }
          match ev {
            None => {
              events.put(CancelRequested)
              return
            }
            Some(Input(Key(key))) =>
              match key.code {
                Char('c') if key.modifiers.ctrl() => {
                  events.put(CancelRequested)
                  return
                }
                Char('q') | Char('Q') => {
                  events.put(CancelRequested)
                  return
                }
                _ => ()
              }
            Some(Resize(size)) => events.put(Resize(size.cols))
            Some(_) => ()
          }
        }
      })
      group.spawn_bg(no_wait=true, () => {
        while true {
          @async.sleep(SpinnerTickMs)
          events.put(Tick)
        }
      })
      group.spawn_bg(no_wait=true, () => {
        if plan.dry_run {
          run_dry_install_pipeline(plan, events)
        } else {
          run_real_install_pipeline(plan, events)
        }
      })
      let (init_cmds, init_lines) = build_install_frame_commands(
        ui, home, palette,
      )
      tty.execute(init_cmds)
      ui.rendered_lines = init_lines
      while true {
        match events.get() {
          Tick => {
            ui.spinner_index = ui.spinner_index + 1
            let (cmds, lines) = build_install_frame_commands(ui, home, palette)
            tty.execute(cmds)
            ui.rendered_lines = lines
          }
          Resize(cols) => {
            ui.cols = if cols < 40 { 80 } else { cols }
            let (cmds, lines) = build_install_frame_commands(ui, home, palette)
            tty.execute(cmds)
            ui.rendered_lines = lines
          }
          StepStarted(index~, detail~, percent~, indeterminate~) => {
            ui.steps[index].status = Active(detail)
            ui.overall_percent = percent
            ui.indeterminate = indeterminate
            let (cmds, lines) = build_install_frame_commands(ui, home, palette)
            tty.execute(cmds)
            ui.rendered_lines = lines
          }
          StepProgress(index~, detail~, percent~, indeterminate~) => {
            ui.steps[index].status = Active(detail)
            ui.overall_percent = percent
            ui.indeterminate = indeterminate
            let (cmds, lines) = build_install_frame_commands(ui, home, palette)
            tty.execute(cmds)
            ui.rendered_lines = lines
          }
          StepDone(index~, detail~, percent~) => {
            ui.steps[index].status = Done(detail)
            ui.overall_percent = percent
            ui.indeterminate = false
            let (cmds, lines) = build_install_frame_commands(ui, home, palette)
            tty.execute(cmds)
            ui.rendered_lines = lines
          }
          StepFailed(index~, message~) => {
            ui.steps[index].status = Failed
            ui.failed_message = Some(message)
            ui.indeterminate = false
            let (cmds, lines) = build_install_frame_commands(ui, home, palette)
            tty.execute(cmds)
            ui.rendered_lines = lines
            outcome = Failed(percent=ui.overall_percent)
            break
          }
          Finished(versions) => {
            ui.overall_percent = 100
            ui.indeterminate = false
            let (cmds, lines) = build_install_frame_commands(ui, home, palette)
            tty.execute(cmds)
            ui.rendered_lines = lines
            outcome = Completed(versions)
            break
          }
          CancelRequested => {
            outcome = Cancelled
            break
          }
        }
      }
    })
  })
  outcome
}

///|
async fn wait_after_error(
  tty : @tty.Tty,
  percent : Int32,
  palette : Palette,
) -> Bool {
  tty.with_progress(Error(clamp_percent(percent)), () => {
    tty.execute([
      Print("    "),
      SetForeground(palette.warning),
      Print("Press r to retry, or q / Enter to exit."),
      ResetStyle,
      Print("\r\n"),
    ])
    while true {
      match tty.read_event(esc_timeout_ms=EscTimeoutMs) {
        None => return false
        Some(Input(Key(key))) =>
          match key.code {
            Char('r') | Char('R') => return true
            Char('q') | Char('Q') | Enter | Escape => return false
            Char('c') if key.modifiers.ctrl() => return false
            _ => ()
          }
        Some(_) => ()
      }
    }
    false
  })
}

///|
async fn check_up_to_date(plan : InstallPlan) -> UpToDateStatus {
  if plan.force || plan.dry_run {
    return NeedsInstall
  }
  let bin_dir = "\{plan.moon_home}/bin"
  let moon_exe = "\{bin_dir}/moon"
  let moonc_exe = "\{bin_dir}/moonc"
  let core_dir = "\{plan.moon_home}/lib/core"
  if !(@fs.exists(moon_exe) && @fs.exists(moonc_exe) && @fs.exists(core_dir)) {
    return NeedsInstall
  }
  let raw_manifest = fetch_text_following_redirects(plan.bin_sha256_url) catch {
    _ => return NeedsInstall
  }
  let manifest = parse_sha256_manifest(raw_manifest)
  let required = ["moon", "moonc"]
  for name in required {
    guard manifest.get(name) is Some(expected) else { return NeedsInstall }
    let actual = compute_file_sha256("\{bin_dir}/\{name}") catch {
      _ => return NeedsInstall
    }
    if actual != expected {
      return NeedsInstall
    }
  }
  match manifest.get("moonrun") {
    Some(expected) => {
      let actual = compute_file_sha256("\{bin_dir}/moonrun") catch {
        _ => return NeedsInstall
      }
      if actual != expected {
        return NeedsInstall
      }
    }
    None => ()
  }
  let env_with_bin = build_path_env(bin_dir)
  let out = run_checked_command(
    moon_exe,
    ["version", "--all"],
    extra_env=env_with_bin,
  ) catch {
    _ => return NeedsInstall
  }
  UpToDate({ lines: parse_non_empty_lines(out), })
}

///|
async fn run_up_to_date_check(
  tty : @tty.Tty,
  plan : InstallPlan,
  home : String?,
  palette : Palette,
) -> UpToDateStatus {
  if plan.force || plan.dry_run {
    return NeedsInstall
  }
  tty.hide_cursor()
  defer @async.protect_from_cancel(() => tty.show_cursor())
  tty.with_progress(Indeterminate, () => {
    tty.execute([
      BeginSynchronizedUpdate,
      Print("  "),
      SetForeground(palette.muted),
      Print(
        "Checking \{tildify(plan.moon_home, home)} against \{plan.version}...",
      ),
      ResetStyle,
      EraseLineRight,
      EndSynchronizedUpdate,
    ])
    let status = check_up_to_date(plan)
    if status is NeedsInstall {
      tty.execute([CursorHorizontalAbsolute(1), EraseLineRight])
    }
    status
  })
}

///|
async fn main {
  let raw_args = @env.args()
  let cli_args : ArrayView[String] = if raw_args.length() > 1 {
    raw_args[1:]
  } else {
    []
  }
  let config = parse_cli(cli_args) catch {
    err => {
      println("\{err}")
      @env.exit(2)
    }
  }
  let home = @env.get_env_var("HOME")
  let tty = @tty.Tty::open()
  defer tty.close()
  let target = if config.dry_run {
    detect_host_target(config.dev_target) catch {
      _ =>
        if config.dev_target {
          "darwin-aarch64-dev"
        } else {
          "darwin-aarch64"
        }
    }
  } else {
    detect_host_target(config.dev_target) catch {
      err => {
        let fallback = palette_for_background(None)
        let cmds : Array[@tty.Command] = [
          Print("\r\n  "),
          SetBold,
          SetForeground(fallback.error),
          Print("✗ \{format_error(err)}"),
          ResetStyle,
          Print("\r\n  See "),
        ]
        push_link(cmds, DownloadUrl, "MoonBit Downloads ↗", fallback.link)
        cmds.push(Print(" for supported platforms.\r\n\r\n"))
        tty.execute(cmds)
        @env.exit(1)
      }
    }
  }
  let moon_home = resolve_moon_home(config, home) catch {
    err => {
      let fallback = palette_for_background(None)
      tty.execute([
        Print("\r\n  "),
        SetForeground(fallback.error),
        Print("✗ \{format_error(err)}"),
        ResetStyle,
        Print("\r\n"),
      ])
      @env.exit(1)
    }
  }
  let pinned = detect_pinned_version()
  let channels = default_channels(pinned, config.version_override)
  tty.with_raw_mode(() => {
    let palette = detect_palette(tty)
    tty.execute(build_header_commands(config.dry_run, palette))
    let chosen = match select_channel(tty, channels, palette) {
      Chosen(channel) => channel
      Quit => {
        tty.execute([
          Print("\r\n  "),
          SetForeground(palette.muted),
          Print("Installation cancelled."),
          ResetStyle,
          Print("\r\n"),
        ])
        return
      }
    }
    tty.execute([Print("\r\n")])
    let plan = build_install_plan(
      chosen,
      target,
      moon_home,
      config.force,
      config.dry_run,
    )
    match run_up_to_date_check(tty, plan, home, palette) {
      UpToDate(versions) => {
        tty.execute(build_up_to_date_commands(plan, versions, palette))
        return
      }
      NeedsInstall => ()
    }
    while true {
      match run_install_session(tty, plan, home, palette) {
        Completed(versions) => {
          let path_export = shell_path_export(plan.moon_home, home)
          tty.execute(build_completion_commands(versions, path_export, palette))
          break
        }
        Failed(percent~) => {
          if wait_after_error(tty, percent, palette) {
            tty.execute([Print("\r\n")])
            continue
          }
          break
        }
        Cancelled => {
          tty.execute([
            Print("\r\n  "),
            SetForeground(palette.warning),
            Print(
              "✗ Installation cancelled; progress cleared and temp files cleaned.",
            ),
            ResetStyle,
            Print("\r\n"),
          ])
          break
        }
      }
    }
  })
}
