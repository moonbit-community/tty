# moonbit-community/tty

Low-level terminal primitives for MoonBit.

`moonbit-community/tty` provides a small foundation for programs that need to talk to a
real terminal: controlling terminal open, raw mode, terminal size queries, output
commands, color values, and host input decoding. It is intentionally below a
full TUI framework. It does not own a screen model, layout engine, widget tree,
pane system, or scrollback buffer.

## Status

This module is early. Public APIs are still being shaped around small terminal
programs and the examples in this repository.

On native targets `Tty::open()` uses `moonbitlang/core/async/tty` directly to
talk to the controlling terminal, with no C stubs in this module. On wasm
targets (run with `moonrun`), `Tty::open()` holds the terminal through a
sidecar process: a small C program that owns the terminal and relays input,
resize events and output over pipes (`sidecar/README.md`). The sidecar
executable is embedded in the package per OS and architecture and written to a
temporary directory when needed; the `TTY_SIDECAR` environment variable
overrides it with an executable of your own. `Tty::open()` is the sole
constructor for `Tty`, and raw mode operations and `close` are `async`.

## Packages

### `moonbit-community/tty`

The root package owns coordinated controlling-terminal handles and stateful
terminal operations.

Use `Tty::open()` when an operation needs a real terminal handle:

- controlling terminal: `Tty::open()`
- raw mode: `Tty::enter_raw_mode` and `Tty::leave_raw_mode` (idempotent);
  `Tty::with_raw_mode` scopes the pair
- terminal size: `Tty::window_size` (rows/columns),
  `Tty::query_window_pixel_size` (`CSI 14 t`), and
  `Tty::query_cell_pixel_size` (`CSI 16 t`)
- cursor position report: `Tty::query_cursor_position`
- kitty keyboard protocol support query: `Tty::query_kitty_keyboard_support`
- kitty graphics protocol support query and image commands:
  `Tty::query_kitty_graphics_support`, `Tty::transmit_kitty_image`,
  `Tty::display_kitty_image`, `Tty::place_kitty_image`, and
  `Tty::delete_kitty_images`
- dynamic color queries: `Tty::query_default_foreground_color`,
  `Tty::query_default_background_color`, and `Tty::query_cursor_color`
- terminal events: `Tty::read_event`
- output commands: cursor movement/visibility/style (DECSCUSR), cursor
  save/restore, line/display/scrollback erase, scroll margins, reverse index,
  alternate screen, synchronized updates, bracketed paste mode, SGR mouse
  tracking, focus tracking, DEC auto wrap mode, kitty keyboard enhancement
  flags, foreground/background colors, text attributes, style reset,
  hyperlinks (OSC 8), progress indicators (OSC 9;4), and system clipboard
  write (OSC 52)

Raw file and stdio byte I/O should use `moonbitlang/core/async/fs` and
`moonbitlang/core/async/stdio` directly. The root package does not wrap them as
`stdin`, `stdout`, or `stderr`.

VT/ANSI byte construction is an internal implementation detail. Downstream callers
should use root `Tty` output command methods instead of importing byte-sequence
helpers directly.

### `moonbit-community/tty/input`

User input event values.

The package contains key, paste, mouse, focus, modifier, and unknown-input values
reported through root `Tty::read_event`. Terminal response traffic such as
cursor position reports and kitty keyboard detection replies is consumed by root
query methods and is not part of the public input event model. Root callers
that are working with a terminal should use `Tty::read_event` so input, resize
notifications, and terminal request/response traffic share the same coordinated
terminal handle.

When bracketed paste mode is enabled, complete valid UTF-8 paste payloads are
reported as one paste input event. When SGR mouse tracking is enabled, 1006
mouse reports are decoded as cell-coordinate mouse input events. When focus
tracking is enabled, focus in and focus out reports are decoded as input events.

### `moonbit-community/tty/color`

Semantic terminal color values.

The package represents default, ANSI basic/bright, indexed 256-color, RGB
truecolor values, and 16-bit RGB values returned by terminal color queries.
Root `Tty` methods turn `Color` values into SGR output.
Terminal dynamic color queries live on root `Tty` because they coordinate output
requests with input-stream responses.

### `moonbit-community/tty/kitty/graphics`

Inert value types for the Kitty Graphics Protocol.

The package models image formats (`Png`, `Rgb`, `Rgba`), payload sources
(`Direct`, `File`, `TempFile`), quiet modes, transmission metadata, placement
geometry, and delete targets. Root `Tty` methods and `Command` variants encode
these values into Kitty Graphics APC sequences through `internal/vt`.

## Usage

Add the module and import the packages you need in `moon.pkg`:

```moonbit
import {
  "moonbitlang/core/async/io",
  "moonbit-community/tty",
  "moonbit-community/tty/color" @tty/color,
  "moonbit-community/tty/input" @tty/input,
}
```

Write terminal commands and bytes through a `Tty` (`Tty` implements
`@io.BinaryWriter`, so wrap it in `@io.Utf8Writer(tty)` for UTF-8 text):

```moonbit
async fn main {
  let tty = @tty.Tty::open()
  defer tty.close()
  let out = @io.Utf8Writer(tty)
  tty.hide_cursor()
  tty.set_cursor_position(1, 1)
  tty.set_bold()
  tty.set_foreground(Basic(Green))
  out.write("hello from tty\r\n")
  tty.reset_style()
  tty.show_cursor()
}
```

Run a scoped raw-mode input loop:

```moonbit
async fn main {
  let tty = @tty.Tty::open()
  defer tty.close()
  tty.with_raw_mode(() => {
    tty.write(b"press q to quit\r\n")
    while tty.read_event() is Some(event) {
      match event {
        Input(Key({ code: Char('q'), .. })) => break
        Input(_) => ()
        Resize(_) => ()
      }
    }
  })
}
```

## Examples

Examples live in a separate workspace member under `examples/`.

All examples support `--target native` (the default) and `--target wasm`.
Native programs use `moonbitlang/core/async/tty` directly. Wasm programs run
locally through `moonrun` and use the sidecar executable embedded for the
running OS/architecture. Set `TTY_SIDECAR` to an absolute path to override it
with a locally built executable (see `sidecar/README.md`).

```sh
moon run examples/raw
moon run examples/input
moon run examples/color
moon run examples/cursor
moon run examples/kitty_graphics
moon run examples/pager -- README.md
moon run examples/agent
moon run examples/installer -- --moon-home /tmp/moonbit-demo
```

To exercise the wasm backend, for example:

```sh
moon run examples/raw --target wasm
moon run examples/input --target wasm
moon run examples/pager --target wasm -- README.md
```

The examples are manual validation tools, not framework APIs:

- `examples/raw` checks raw mode behavior.
- `examples/input` prints decoded key, paste, mouse, focus, and resize events
  as they arrive.
- `examples/color` prints a color specimen.
- `examples/cursor` draws with cursor movement and erase sequences.
- `examples/kitty_graphics` validates Kitty Graphics Protocol support detection,
  zlib-compressed RGBA and RGB sprite uploads, cropped placements, `z_index`
  layering, placement deletion/restoration, and optional local PNG display
  (`-- /path/to/image.png`).
- `examples/pager` demonstrates primary-screen paging with a fixed status row.
- `examples/agent` demonstrates a Codex-like primary-screen transcript, input
  composer, delayed queued input, and shell command execution.
- `examples/installer` demonstrates a MoonBit toolchain installer frontend with
  streaming downloads, OSC 11 light/dark theme detection, OSC 9;4 terminal
  progress reporting, OSC 8 hyperlinks, DECSCUSR cursor style, and bracketed
  paste.

## Design Boundaries

- `tty` owns terminal handles, platform state, raw mode, terminal size, cursor
  position queries, dynamic color queries, and command-style terminal
  operations.
- internal VT helpers only build byte sequences for root `Tty` methods.
- `input` contains user input event values.
- internal input decoding turns host input bytes into root terminal events and
  private terminal response events.
- `color` only represents semantic color values.
- `kitty/graphics` only represents Kitty Graphics Protocol value types.
- Higher-level editing, layout, widgets, screen rendering, and terminal-emulator
  state belong outside this module unless the project plan changes.

See `docs/architecture.md` and `docs/plan.md` for the current design notes and
execution board.

## Development

Common validation commands:

```sh
moon fmt
moon test .
moon test
moon check
moon info
```

Review `pkg.generated.mbti` after `moon info`; it is the public API surface.
