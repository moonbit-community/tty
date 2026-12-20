# Kitty Graphics Core Support

## Goal

Add first-class, low-level Kitty Graphics Protocol core support to
`moonbit-community/tty`:

- A pure value subpackage `moonbit-community/tty/kitty/graphics` describing
  formats, sources (direct bytes, local file, temporary file), transmit
  options, placements, quiet modes, and delete targets.
- Pure VT byte encoders in `internal/vt` for Kitty Graphics APC sequences
  (`a=q`, `a=t`, `a=T`, `a=p`, `a=d`) with standard base64 chunking.
- Internal APC response decoding in `internal/input` so Kitty Graphics replies
  stay internal to request/response queries and never surface from
  `Tty::read_event`.
- Coordinated root `Tty` methods and `Command` variants for support querying,
  transmitting, displaying, placing, and deleting Kitty images.

## Status

Done.

## Context and decisions

- Replaces the superseded prototype PR #36 (closed), redesigned cleanly on top
  of `moonbitlang/core/async`, `EventReader::read_event -> Event?`,
  `#non_exhaustive` `Command`, and MoonBit v1.0 conventions.
- Public value types live in `moonbit-community/tty/kitty/graphics` (default
  alias `@graphics`) rather than `tty/kitty` to avoid ambiguity with the Kitty
  keyboard protocol (`internal/input/kitty`, `KeyboardEnhancementFlags`).
- `FileSource.path` stays `String` so every public value type derives
  `Eq`, `Debug`, and `Hash` cleanly without manual `Hash` shims.
- Image IDs, image numbers, and placement IDs use `UInt32` to cover the full
  Kitty protocol unsigned 32-bit ID space (`1..=4294967295`) without signed
  overflow.
- Fire-and-forget write operations default to `QuietMode::Silent` (`q=2`) so
  terminals do not flood stdin with unread `OK`/error APC replies; callers can
  opt into `ErrorsOnly` (`q=1`) or `Verbose` (`q=0`).
- `Placement.move_cursor` defaults to `true` (`C=0`, matching the Kitty
  protocol default); callers drawing in TUI layouts can pass
  `move_cursor=false` (`C=1`).
- `compressed=true` emits `o=z` and treats the provided payload as already
  zlib-compressed so `Direct`, `File`, and `TempFile` share uniform semantics
  without hidden CPU compression inside `Command::write_to`.
- `Tty::query_kitty_graphics_support` writes `a=q` + Primary DA (`CSI c`) in
  one serialized write and drains the fallback Primary DA reply even after
  receiving `OK`, preventing stale DA replies from poisoning subsequent
  queries such as `query_kitty_keyboard_support`.
- Pixel size queries (`CSI 14t` / `CSI 16t`), Sixel support, Unicode
  placeholders (`U=1`), and native animations (`a=f`/`a=a`/`a=c`) are out of
  scope for this task and left to separate follow-up plans.

## References or standards

- Kitty Graphics Protocol specification:
  <https://sw.kovidgoyal.net/kitty/graphics-protocol/>
- ECMA-48 APC framing (`ESC _ ... ESC \`)
- DEC Primary Device Attributes (`CSI c` / `CSI ? ... c`)

## Target files

- `docs/plans/2026-12-20-kitty-graphics.md`
- `kitty/graphics/moon.pkg`
- `kitty/graphics/graphics.mbt`
- `kitty/graphics/graphics_test.mbt`
- `kitty/graphics/pkg.generated.mbti`
- `internal/vt/moon.pkg`
- `internal/vt/kitty_graphics.mbt`
- `internal/vt/kitty_graphics_test.mbt`
- `internal/vt/pkg.generated.mbti`
- `internal/input/event.mbt`
- `internal/input/decoder.mbt`
- `internal/input/decoder_test.mbt`
- `internal/input/pkg.generated.mbti`
- `moon.pkg`
- `kitty_graphics.mbt`
- `command.mbt`
- `tty.mbt`
- `tty_test.mbt`
- `pkg.generated.mbti`
- `tests/query/main.mbt`
- `tests/pty_test.mbt`
- `docs/architecture.md`
- `README.md`

## Public API changes

### New package `moonbit-community/tty/kitty/graphics`

- `#derive(Eq, Debug, Hash) pub(all) enum ImageFormat`: `Png`,
  `Rgb(width~ : Int32, height~ : Int32)`,
  `Rgba(width~ : Int32, height~ : Int32)`
- `#derive(Eq, Debug, Hash) pub struct FileSource`: `path : String`,
  `offset : Int64?`, `size : Int64?`, constructor `FileSource::FileSource`
- `#derive(Eq, Debug, Hash) pub(all) enum ImageSource`: `Direct(BytesView)`,
  `File(FileSource)`, `TempFile(FileSource)`, convenience constructors
  `ImageSource::file`, `ImageSource::temp_file`
- `#derive(Eq, Debug, Hash) pub(all) enum QuietMode`: `Verbose`, `ErrorsOnly`,
  `Silent`
- `#derive(Eq, Debug, Hash) pub struct TransmitOptions`: `image_id : UInt32?`,
  `image_number : UInt32?`, `compressed : Bool`, `quiet : QuietMode`,
  constructor `TransmitOptions::TransmitOptions`
- `#derive(Eq, Debug, Hash) pub struct Placement`: `placement_id : UInt32?`,
  `columns : Int32?`, `rows : Int32?`, `source_x : Int32?`, `source_y : Int32?`,
  `source_width : Int32?`, `source_height : Int32?`, `cell_x_offset : Int32?`,
  `cell_y_offset : Int32?`, `z_index : Int32?`, `move_cursor : Bool`,
  constructor `Placement::Placement`
- `#derive(Eq, Debug, Hash) pub(all) enum DeleteTarget`:
  `All`, `Image(id~ : UInt32, placement_id~ : UInt32?)`,
  `ImageNumber(number~ : UInt32, placement_id~ : UInt32?)`, `AtCursor`,
  `AtCell(col~ : Int32, row~ : Int32)`,
  `AtCellZ(col~ : Int32, row~ : Int32, z_index~ : Int32)`, `Column(Int32)`,
  `Row(Int32)`, `ZIndex(Int32)`, `IdRange(start~ : UInt32, end~ : UInt32)`
  (kept exhaustive like `color.Color`, `ImageFormat`, `ImageSource`, and
  `QuietMode` so `internal/vt` has compile-time exhaustiveness checking).

### Root package `moonbit-community/tty` (non-breaking additions)

- `Command` variants (`Command` is `#non_exhaustive`):
  - `TransmitKittyImage(@graphics.ImageSource, format~ : @graphics.ImageFormat, options~ : @graphics.TransmitOptions)`
  - `DisplayKittyImage(@graphics.ImageSource, format~ : @graphics.ImageFormat, options~ : @graphics.TransmitOptions, placement~ : @graphics.Placement)`
  - `PlaceKittyImage(image_id~ : UInt32?, image_number~ : UInt32?, placement~ : @graphics.Placement, quiet~ : @graphics.QuietMode)`
  - `DeleteKittyImages(@graphics.DeleteTarget, free_data~ : Bool, quiet~ : @graphics.QuietMode)`
- `Tty` methods:
  - `Tty::query_kitty_graphics_support(Self, timeout_ms? : Int32) -> Bool`
  - `Tty::transmit_kitty_image(Self, @graphics.ImageSource, format~ : @graphics.ImageFormat, image_id? : UInt32, image_number? : UInt32, compressed? : Bool, quiet? : @graphics.QuietMode) -> Unit`
  - `Tty::display_kitty_image(Self, @graphics.ImageSource, format~ : @graphics.ImageFormat, image_id? : UInt32, image_number? : UInt32, compressed? : Bool, placement? : @graphics.Placement, quiet? : @graphics.QuietMode) -> Unit`
  - `Tty::place_kitty_image(Self, image_id? : UInt32, image_number? : UInt32, placement? : @graphics.Placement, quiet? : @graphics.QuietMode) -> Unit`
  - `Tty::delete_kitty_images(Self, @graphics.DeleteTarget, free_data? : Bool, quiet? : @graphics.QuietMode) -> Unit`

## Invariants

- Direct transfers split raw bytes into at most 3072-byte chunks (4096 base64
  bytes per chunk) using standard padded base64 encoding.
- Multi-chunk transfers repeat `q=` on continuation chunks when `quiet != Verbose`
  and terminate with `m=0`.
- `KittyGraphicsResponse` stays internal to `internal/input` and is never
  surfaced from `Tty::read_event`.
- `EventReader` APC fallback bytes are copied with `copy_to_bytes()` rather
  than `to_owned()` so returned `Unknown` payloads never alias the mutable
  reader buffer.
- `Tty::query_kitty_graphics_support` drains the fallback Primary DA reply
  after `OK` and preserves all interleaved user `Input` events in
  `pending_input`.
- Non-positive numeric parameters where Kitty requires positive values
  (`id`/`number`/`placement_id`/`width`/`height`/`columns`/`rows`/etc.) are
  omitted rather than emitting malformed control fields.

## Acceptance criteria

- All `kitty/graphics` value types derive `Eq`, `Debug`, and `Hash` with tests.
- All Kitty Graphics VT encoders (`a=q`, `a=t`, `a=T`, `a=p`, `a=d`) have
  unit tests covering formats, sources, chunking, compression, placement fields,
  delete targets (both preserve-data and free-data), and quiet modes.
- `internal/input` APC decoder tests cover normal responses, empty control
  blocks, `UInt32` max & overflow, invalid APC framing, timeout to `Alt+_`, and
  EOF mid-APC.
- PTY integration tests (`tests/pty_test.mbt`) verify
  `Tty::query_kitty_graphics_support` (including `OK` + DA draining followed
  immediately by another query, DA-only unsupported fallback, `EINVAL` reply,
  and interleaved input preservation) and black-box `Tty` Kitty Graphics write
  methods + `Tty::execute` (including multi-chunk >3072B direct transfers) on
  both native and wasm targets without coupling root tests to private
  `encode_commands`.
- All CI checks pass cleanly with `--deny-warn` on both native and wasm.

## Validation commands

- `moon fmt --check`
- `moon check --deny-warn`
- `moon check --target wasm --deny-warn`
- `moon test --deny-warn`
- `moon test --target wasm --deny-warn`
- `moon info`
- `git diff --check`

## Public API audit

- Added public value package `moonbit-community/tty/kitty/graphics`
  (`kitty/graphics/pkg.generated.mbti`): `ImageFormat`, `FileSource`,
  `ImageSource`, `QuietMode`, `TransmitOptions`, `Placement`, `DeleteTarget`.
  Every type derives `Eq`, `Hash`, and `@debug.Debug` with no public mutable
  fields and no dependency on `Tty` or I/O.
- Added non-breaking root `moonbit-community/tty` surface
  (`pkg.generated.mbti`):
  - `Tty::query_kitty_graphics_support`, `Tty::transmit_kitty_image`,
    `Tty::display_kitty_image`, `Tty::place_kitty_image`,
    `Tty::delete_kitty_images`.
  - `Command::TransmitKittyImage`, `Command::DisplayKittyImage`,
    `Command::PlaceKittyImage`, `Command::DeleteKittyImages` (`Command` is
    `#non_exhaustive`).
- External consumer story: callers import `moonbit-community/tty` and
  `moonbit-community/tty/kitty/graphics` to probe Kitty Graphics support,
  upload/reuse/display PNG/RGB/RGBA images via direct bytes or local/temp
  files, batch image commands atomically with `Tty::execute`, and clean up
  placements or cached image memory.
- Breaking change: no. `input/pkg.generated.mbti` and `color/pkg.generated.mbti`
  are unchanged.
- Internal leakage check: `KittyGraphicsResponse` stays private to
  `internal/input`; APC byte builders stay in `internal/vt`; no parser state,
  buffer, or backend handle was exposed.
- Generated `.mbti` files were regenerated with `moon info` and reviewed line
  by line.

## Result notes

- Implemented `moonbit-community/tty/kitty/graphics`, `internal/vt` Kitty
  Graphics APC encoders (including 3072-byte raw / 4096-byte base64 chunking
  with standard padding and repeated `q=` on continuation chunks),
  `internal/input` APC response decoding with `UInt32` overflow checking and
  `copy_to_bytes()` buffer isolation, and root `Tty`/`Command` APIs.
- Fixed the Primary DA stream pollution issue from superseded PR #36:
  `Tty::query_kitty_graphics_support` sends `a=q` + `CSI c` in one write and
  drains the trailing Primary DA reply after `OK` while preserving interleaved
  input events.
- Validation results:
  - `moon fmt --check`: passed
  - `moon check --deny-warn`: passed
  - `moon check --target wasm --deny-warn`: passed
  - `moon -C tests/query check --deny-warn` & `--target wasm --deny-warn`: passed
  - `moon test --deny-warn`: 256 passed, 0 failed (1 unsupported bench test)
  - `moon test --target wasm --deny-warn`: 251 passed, 0 failed
  - `moon test tests --deny-warn`: 6 passed, 0 failed (covers native + wasm
    sidecar PTY query round-trips and black-box multi-chunk Kitty write +
    `Tty::execute` byte verification)
  - `moon info`: up to date
  - `git diff --check`: clean

## Open questions

None.
