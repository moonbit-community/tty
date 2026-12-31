# Architecture

This document records stable design boundaries for `moonbit-community/tty`. It is the
place to preserve decisions that would otherwise be rediscovered in chat.

## Goals

- Provide a low-level, cross-platform terminal foundation for MoonBit programs.
- Expose enough abstraction for Unix file descriptors and Windows console
  handles without forcing callers into a full TUI framework.
- Keep terminal output sequencing, tty state, and input event decoding separated.
- Support small interactive demos that validate behavior on real terminals.

## Non-Goals

- No screen renderer or terminal emulator state in this package.
- No widget, layout, pane, scrollback, or text-field framework.
- No terminfo abstraction until a task plan identifies a concrete need.
- No platform-specific public API unless the common abstraction cannot express
  the behavior safely.

## Package Map

### Root Package

The root `moonbit-community/tty` package owns platform tty handles and stateful terminal
operations:

- `Tty`, a narrow handle opened via `Tty::open()` that owns the controlling
  terminal and coordinates VT output, input decoding, resize notifications, and
  request/response protocols
- terminal window size queries (`Tty::window_size`) and XTWINOPS pixel size
  queries (`Tty::query_window_pixel_size` for `CSI 14 t`,
  `Tty::query_cell_pixel_size` for `CSI 16 t`) through `Tty`
- decoded root terminal events through `Tty`
- coordinated cursor position report queries through `Tty`
- kitty keyboard protocol support queries through `Tty`
- kitty graphics protocol support queries and image transmit, display,
  placement, and delete commands through `Tty` and `Command`
- OSC dynamic color queries through `Tty`
- command helpers for common screen, cursor, color, and style operations
  through `Tty`
- bracketed paste mode helpers through `Tty`
- focus tracking mode helpers through `Tty`
- DEC auto wrap mode helpers through `Tty`
- DEC cursor save/restore commands through `Tty`, without tracking the saved
  state
- DECSCUSR cursor style commands through `Tty` (`set_cursor_style`,
  `with_cursor_style`, and `Command::SetCursorStyle`), without tracking the
  previous cursor style
- absolute cursor placement through `Tty::set_cursor_position` and
  `Command::SetCursorPosition(row~, col~)`, named so it is not confused with
  the `CursorPosition` report value; the fields stay labeled to keep row and
  column apart at call sites
- inert `Command` values for batched output through `Tty::execute`. The
  `#non_exhaustive` attribute requires downstream callers that enumerate
  the current commands to supply a `Command::..` fallback. `Command` and the
  other root value types derive `Eq`, `Debug`, and `Hash` for comparisons,
  snapshots, and use as map or set keys
- system clipboard write (OSC 52) through `Tty`, without reading the clipboard
  back or detecting terminal support
- OSC 8 hyperlinks through `Tty` (`begin_hyperlink`, `end_hyperlink`,
  `write_hyperlink`, `with_hyperlink`, and `Command::BeginHyperlink` /
  `Command::EndHyperlink`), with control-character sanitization and no active
  hyperlink tracking
- OSC 9;4 terminal progress indicator commands through `Tty` (`set_progress`,
  `clear_progress`, `with_progress`, and `Command::SetProgress`), without
  tracking active progress state
- raw mode through `Tty::enter_raw_mode`, `Tty::leave_raw_mode` and
  `Tty::with_raw_mode`

On native targets, `Tty::open()` is backed directly by
`moonbitlang/core/async/tty` with no C stubs in this package; on wasm targets,
the terminal device is owned by a sidecar process (`sidecar/`), driven by
`internal/sidecar`. `Tty` directly stores the target backend (`@core_tty.Tty`
on native, `@sidecar.Sidecar` on wasm) and implements `internal/input.ByteReader`
privately without a wrapper `Terminal` struct.

`Tty` is intentionally opaque and non-generic. It implements
`moonbitlang/core/async/io.BinaryWriter` (with atomic per-call write
serialization) and leaves UTF-8 text adaptation to `@io.Utf8Writer(tty)` or
`Command::Print`. Raw file and stdio I/O belongs to
`moonbitlang/core/async/fs` and `moonbitlang/core/async/stdio`; the root
package does not wrap stream handles or expose `isatty`.

### Internal VT Helpers

`moonbit-community/tty/internal/vt` is a pure byte-sequence implementation package used
by the root `Tty` command methods. It is not downstream API.

It should:

- construct cursor movement sequences
- construct DEC cursor save/restore and DECSCUSR cursor style sequences
- construct the OSC 52 clipboard write sequence, including its base64 payload
- construct OSC 8 hyperlink sequences with control-character sanitization
- construct OSC 9;4 progress indicator sequences with percentage clamping
- construct erase sequences
- construct screen mode sequences such as alternate-screen enter/leave
- construct bracketed paste enable/disable sequences
- construct focus tracking enable/disable sequences
- construct DEC auto wrap enable/disable sequences
- construct scrolling-margin and reverse-index sequences
- construct low-level SGR sequences and fixed SGR attribute bytes
- construct foreground and background SGR sequences from semantic
  `@color.Color` values for root `Tty` methods
- construct Kitty Graphics Protocol APC sequences (`a=q`, `a=t`, `a=T`, `a=p`,
  `a=d`) from `@graphics` values for root `Tty` methods
- document the standard or terminal family each sequence comes from

It should not:

- be imported by examples or downstream callers
- write to or own an output stream
- depend on `@io.BinaryWriter`
- remember cursor position
- model a screen buffer
- decode or compress image files

Root `Tty` methods are the public output-command surface. Small CSI and SGR byte
builders stay inside `internal/vt` as implementation helpers.

### `color`

`moonbit-community/tty/color` is a semantic color value package.

It should:

- define color values for terminal foreground/background commands
- represent ANSI basic/bright colors, indexed 256 colors, truecolor RGB, and
  16-bit RGB values returned by terminal color queries
- stay independent from output streams, environment variables, terminfo, and
  platform FFI

It should not:

- construct SGR byte sequences
- expose foreground/background/reset command functions
- detect terminal color capability
- decide whether colors should be enabled
- mutate terminal palettes or query terminal color state

Color values are inert data: they derive `Eq`, `Debug`, and `Hash`, and they
hold no terminal state.

Root `Tty` methods delegate color-to-SGR byte encoding to `internal/vt` when
writing to a terminal.

OSC dynamic color queries for the terminal default foreground, default
background, and text cursor color belong on root `Tty` because they write a
terminal request and consume an input-stream response. The returned color is
terminal state, represented as `@color.Rgb16`; `color` still does not own the
query operation.

Root callers that want decoded terminal events should use `Tty::read_event` so
terminal request/response side channels, resize notifications, and normal input
decoding share one coordinated handle. The byte-stream decoder is internal so
terminal response events can stay out of the downstream public event API.

Color capability detection belongs in a future higher-level package or plan
because it combines tty state, environment policy, and terminal conventions.

### `kitty/graphics`

`moonbit-community/tty/kitty/graphics` contains pure inert value types for the
Kitty Graphics Protocol: `ImageFormat` (`Png`, `Rgb`, `Rgba`), `FileSource`,
`ImageSource` (`Direct`, `File`, `TempFile`), `QuietMode`, `TransmitOptions`,
`Placement`, and `DeleteTarget`.

It should:

- define protocol value types with `#derive(Eq, Debug, Hash)` and no mutable
  public fields
- stay independent from `Tty`, output streams, async I/O, and image codecs

It should not:

- construct APC byte sequences (that belongs in `internal/vt`)
- decode image formats, resize pixels, or read files from disk
- own image ID allocation or placement state

Root `Tty` methods and `Command` variants take these values and delegate APC
byte construction to `internal/vt`.

### `input`

`moonbit-community/tty/input` contains public user input event values.

Current shape:

- `InputEvent` contains key events, complete valid UTF-8 bracketed paste
  payloads, SGR mouse events, focus events, and unknown byte sequences.
  It is `#non_exhaustive` because the decoder may recognize more kinds of
  input. Callers that enumerate the current cases must include an
  `InputEvent::..` fallback. A caller interested only in keys can match
  `Key(key)` and use `_` for the rest. The root `Event` remains exhaustive
  over `Input` and `Resize`.
- `KeyEvent` contains a logical key code, key modifiers, event kind, event
  state, optional decoded text, and optional kitty alternate-key metadata.
- `KeyModifiers` and `KeyEventState` are readable structs: their fields are
  readable and pattern-matchable, while construction stays behind the
  labelled `KeyModifiers(...)` / `KeyEventState(...)` constructors and the
  per-flag accessors stay. `KeyModifiers` also exposes an `is_empty` check.
- Every public input value type derives `Eq`, `Debug`, and `Hash`, so callers
  can key maps and sets on decoded input: `InputEvent`, `KeyEvent`,
  `KeyEventKind`, `KeyCode`, `KeyEventState`, `KeyModifiers`, `MediaKeyCode`,
  `ModifierKeyCode`, `MouseEvent`, `MouseEventKind`, `MouseButton`, and
  `MouseScroll`. The `color` values and the root value types follow the same
  rule; only `Tty` itself is a handle rather than a value.
- Unsupported or intentionally unmodeled user input sequences should become
  `Unknown` input events rather than hard errors.

### Internal Input Decoder

`moonbit-community/tty/internal/input` decodes host input bytes into terminal
stream events for the root package.

Current shape:

- `EventReader` holds the byte-decoding window and reads bytes on demand from
  any `ByteReader` passed to `EventReader::read_event`.
- `EventReader::read_event` owns the ESC timeout boundary and returns internal
  terminal stream events (`Event?`), returning `None` at clean EOF and flushing
  incomplete mid-sequence prefixes (including unclosed bracketed pastes) as
  their fallback event before returning `None` on the next read.
- Internal stream `Event` contains public user input events and terminal
  responses such as cursor-position reports, kitty keyboard enhancement flags,
  primary device attributes replies, OSC dynamic color replies, Kitty graphics
  APC replies, and XTWINOPS window/cell pixel size replies (`CSI 4 ; h ; w t`
  and `CSI 6 ; h ; w t`).
- Terminal response events are consumed by root request/response methods and do
  not surface from root `Tty::read_event`.
- `moonbit-community/tty/internal/input/csi` owns low-level CSI parameter
  parsing. It does not know about terminal stream events or public input
  semantics.
- `moonbit-community/tty/internal/input/kitty` owns kitty keyboard protocol
  key-report parsing, and `moonbit-community/tty/internal/input/win32` owns
  win32-input-mode key-report parsing. The main internal input decoder owns
  CSI framing, dispatch, and fallback to `Unknown`.

The decoder should stay focused on terminal input events. Higher-level line
editing, Unicode grapheme management, completion queues, history, and prompt
redraw belong in a caller or a future higher-level package.

`KeyEvent::text` is decoded terminal text, not a promise about grapheme
clusters, display columns, or cursor movement. Callers that edit visible text
must segment and measure that text at their own layer.

Bracketed paste decoding treats payload bytes as text until the closing
`CSI 201 ~` marker without applying `esc_timeout_ms` or a size cap, matching
crossterm and ultraviolet. Payloads that are invalid UTF-8 (or unclosed at EOF)
are reported as `Unknown` rather than partial paste text; cancellation or resize
interruptions preserve buffered bytes via `EventReader` rollback so the next
read resumes the paste.

SGR mouse decoding supports xterm 1006 reports (`CSI < cb ; col ; row M/m`)
with 1-based cell coordinates. SGR pixel coordinates, X10, UTF-8 mouse, and
urxvt mouse encodings are intentionally unmodeled and should remain `Unknown`
until a plan introduces them.

Focus tracking decodes xterm focus reports (`CSI I` and `CSI O`) as user input
events. Focus tracking is enabled with private mode 1004; unsupported terminals
can ignore the mode switch, so the package does not add a focus support query.

### `examples`

`examples/*` packages are manual validation tools in a separate workspace
module:

- `examples/raw` validates raw mode behavior on a real tty
- `examples/cursor` validates VT cursor/screen sequences visually
- `examples/input` validates input decoding by printing decoded terminal events
- `examples/pager` validates primary-screen paging with a fixed status row and
  scrolling margins
- `examples/color` validates SGR color output visually
- `examples/kitty_graphics` validates Kitty Graphics Protocol support queries,
  zlib-compressed RGBA and RGB sprite uploads, cropped placements, `z_index`
  layering, placement deletion/restoration, and optional local PNG display
- `examples/agent` validates primary-screen transcript output with a trailing input
  region that starts at the current cursor location, probes cursor position when
  available, and uses scrolling margins to keep finalized transcript insertion
  above the composer
- `examples/installer` validates inline primary-screen progress rendering,
  OSC 11 theme detection, OSC 9;4 terminal progress states, OSC 8 hyperlinks,
  DECSCUSR cursor style, and bracketed paste in a real MoonBit toolchain
  installer flow

These commands can carry small UI experiments, but public API decisions should
be recorded in `docs/architecture.md` or an active task plan before being moved
into library packages.

`examples/input` is an event logger. It should print decoded terminal events as
they arrive rather than growing into a line editor.

### Published package

The mooncakes.io package carries the module sources, the generated interfaces
and `README.md` only. The root `.moonignore` excludes `docs/`, `examples/`,
`tests/`, `sidecar/`, `scripts/`, `AGENTS.md`, `moon.work`,
`.moonbit-version`, and `.zig-version`, because none of them is needed by a
consumer: `sidecar/sidecar.c` is a build input of this repository, not a native
stub, and the executables a wasm build needs are already embedded in
`internal/sidecar/sidecars.generated.mbt`. `moon.mod`
`exclude` / `include` are not usable for this - current toolchains refuse to
load a manifest that carries them - and `.moonignore` replaces the root
`.gitignore` for packaging, so its patterns have to repeat anything that still
must stay out and are anchored (`/sidecar/`, not `sidecar/`). The filter and
the measurements behind it are recorded in
`docs/plans/2026-12-02-published-package-contents.md`; keep the root
`moon.pkg` import list and that file in step, since a new package directory is
published by default.

## Cross-Platform Model

Unix platforms generally use file descriptors and termios state. Windows may
need separate console handles and API calls for operations that are VT sequences
on Unix-like terminals.

The public API should describe terminal capabilities in terms of coordinated
terminal handles, state, and events. The implementation can choose fd-based or
handle-based storage per target.

On native targets, `Tty::open()` uses `moonbitlang/core/async/tty` directly
(opening `/dev/tty` or the controlling tty device on Unix and `CONIN$`/`CONOUT$`
on Windows, sharing the same runtime event loop and `SIGWINCH` handling as
`moonbitlang/core/async`). On wasm targets, the terminal is owned by a sidecar
process driven over its stdio pipes with a small frame protocol
(`sidecar/README.md`, `internal/sidecar`). The sidecar executable is embedded
in the package per OS and architecture, or named by `TTY_SIDECAR`; this is what
makes wasm possible without `moonrun` host imports, and native builds do not
import or embed `internal/sidecar`.
On wasm, the Unix sidecar forwards VT bytes and the Windows sidecar forwards
raw console `INPUT_RECORD`s that `internal/sidecar` encodes into VT bytes; on
native, `moonbitlang/core/async/tty` delivers VT bytes on every platform, so
the root sees one VT byte stream everywhere. `Tty::open()` is the sole
constructor for `Tty`, so every `Tty` handle owns a controlling terminal with
full raw mode, size, and resize capabilities. The wasm sidecar decision is
recorded in `docs/plans/2026-10-22-wasm-sidecar-backend.md`, the native
`moonbitlang/core/async/tty` switch is recorded in
`docs/plans/2026-11-27-native-core-tty-backend.md`, and the removal of stream
handles, `isatty`, and the `Terminal` wrapper is recorded in
`docs/plans/2026-11-30-narrow-tty-no-native-stub.md`.

Window size is exposed through `Tty` because callers usually need the visible
screen buffer size while coordinating terminal input and output. On native it
queries `moonbitlang/core/async/tty`; on wasm it returns the size last reported
by the sidecar, at start and on every resize. Resize notification arrives out
of band from input (`SIGWINCH` on Unix, window size console records on Windows)
and is surfaced as root `Tty::read_event` resize events. Resize events are not
ordered against decoded input, on either platform.

The Windows sidecar forwards typed `INPUT_RECORD` values instead of a byte
stream. Following charmbracelet/ultraviolet, `internal/sidecar` runs each
record through `internal/win32.RecordEncoder`, which serializes it into the VT
input bytes a terminal would send, and the shared byte decoder reads that one
stream:

- key records without a virtual key code become their UTF-8 text; this covers
  conhost's VT input translation in raw mode, which is assumed to synthesize
  records with `Vk == 0`, as well as IME output
- other key records become win32-input-mode reports
  (`CSI Vk;Sc;Uc;Kd;Cs;Rc _`), which `internal/input/win32` decodes into key
  events
- mouse records become SGR mouse reports
- focus records become focus reports

So Windows console keys, mouse, and focus events keep record order. The
win32-input-mode encoding is produced locally from console records; the package
does not enable private mode 9001 on the terminal.

## Raw Mode

Raw mode is a property of the controlling terminal opened via `Tty::open()`.
`enter_raw_mode` and `leave_raw_mode` are idempotent `async` operations (no
`State` token or local raw flag is tracked, matching
`moonbitlang/core/async/tty`), and `Tty::with_raw_mode` is the scoped form that
restores even under cancellation. Both are `async` because on wasm they are
sidecar commands. On native, `moonbitlang/core/async/tty` restores the saved
terminal state when the event loop exits; on wasm, the sidecar restores the
terminal when the program goes away, however it goes away.

## VT Sequences

VT sequence helpers should prioritize:

- predictable byte output
- low allocation for common short sequences
- clear comments identifying ECMA-48, DEC, xterm, or Microsoft Console VT
  references when relevant

Windows API equivalents can be added later behind output operations only when a
specific operation needs platform dispatch. Pure `vt` helpers remain byte-only.

## Input Decoding

Input decoding has three boundaries:

- byte acquisition from `ByteReader`
- ESC timeout handling
- conversion from recognized byte patterns to `Event`

The timeout boundary belongs close to byte acquisition because a standalone ESC
cannot be distinguished from the start of a longer escape sequence without
waiting. The internal `EventReader` is the current boundary for that behavior
inside the low-level decoder package. Root terminal callers should go through
`Tty::read_event`.

Unsupported complete input sequences should produce `Input(Unknown(Bytes))`.
Incomplete ESC or CSI sequences can become `Input(Unknown(...))` after timeout.
This keeps the public API usable before the decoder knows every terminal
sequence.

Mouse and focus reports are user input events. Root `Tty::read_event` should
surface them through `Input(...)` rather than adding separate root event
variants.

Terminal request/response reports such as Cursor Position Report (`CSI row ;
col R`), kitty keyboard enhancement flags (`CSI ? flags u`), Primary Device
Attributes replies (`CSI ? ... c`), OSC dynamic color replies, Kitty graphics
APC replies (`ESC _G ... ESC \`), and XTWINOPS pixel size replies
(`CSI 4 ; height ; width t`, `CSI 6 ; height ; width t`) are not user input
events. They may appear as low-level stream events, but root `Tty::read_event`
should not surface them as public root events. Root request/response operations
such as `Tty::query_cursor_position`, `Tty::query_kitty_keyboard_support`,
`Tty::query_kitty_graphics_support`, `Tty::query_window_pixel_size`,
`Tty::query_cell_pixel_size`, and OSC dynamic color queries should use the
shared reader, consume the matching response, and preserve interleaved input
events for later `Tty::read_event` calls. `Tty::query_kitty_graphics_support`,
`Tty::query_window_pixel_size`, and `Tty::query_cell_pixel_size` also drain
their fallback Primary DA reply so the trailing reply does not leak into
subsequent queries.

## Public API Rule

Every `.mbti` change is an API decision. Before committing a public API change,
the active plan should state:

- the external consumer story
- whether the change is breaking
- why an internal helper is not enough
- which demos or tests validate the contract
