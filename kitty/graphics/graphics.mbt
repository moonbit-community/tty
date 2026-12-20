///|
/// Pixel or encoded image format for the Kitty Graphics Protocol (`f=`).
///
/// Raw pixel formats (`Rgb` and `Rgba`) carry the source image dimensions in
/// pixels (`s=` and `v=`). PNG images (`f=100`) embed their own dimensions.
#derive(Eq, Debug, Hash)
pub(all) enum ImageFormat {
  Png
  Rgb(width~ : Int32, height~ : Int32)
  Rgba(width~ : Int32, height~ : Int32)
}

///|
/// Local file descriptor for Kitty Graphics file (`t=f`) and temporary-file
/// (`t=t`) transfers.
///
/// `offset` maps to `O=` (bytes to skip from the start of the file) and `size`
/// maps to `S=` (maximum bytes to read; when `None`, the terminal reads to the
/// end of the file).
#derive(Eq, Debug, Hash)
pub struct FileSource {
  path : String
  offset : Int64?
  size : Int64?
}

///|
/// Construct a `FileSource` with optional byte `offset` and `size`.
pub fn FileSource::FileSource(
  path : String,
  offset? : Int64,
  size? : Int64,
) -> FileSource {
  { path, offset, size, }
}

///|
/// Transmission medium and payload source for Kitty Graphics (`t=`).
///
/// - `Direct` (`t=d`): inline image bytes transferred in base64 chunks.
/// - `File` (`t=f`): path to a local file read by the terminal without deleting
///   it.
/// - `TempFile` (`t=t`): path to a temporary file (must be a regular file in a
///   temporary directory whose path contains `tty-graphics-protocol`) that the
///   terminal deletes after reading.
#derive(Eq, Debug, Hash)
pub(all) enum ImageSource {
  Direct(BytesView)
  File(FileSource)
  TempFile(FileSource)
}

///|
/// Construct a local file `ImageSource` (`t=f`).
pub fn ImageSource::file(
  path : String,
  offset? : Int64,
  size? : Int64,
) -> ImageSource {
  File(FileSource(path, offset?, size?))
}

///|
/// Construct a temporary file `ImageSource` (`t=t`).
pub fn ImageSource::temp_file(
  path : String,
  offset? : Int64,
  size? : Int64,
) -> ImageSource {
  TempFile(FileSource(path, offset?, size?))
}

///|
/// Terminal response suppression level (`q=`).
///
/// - `Verbose` (`q=0`): terminal replies with both `OK` and errors.
/// - `ErrorsOnly` (`q=1`): terminal suppresses `OK` and reports errors only.
/// - `Silent` (`q=2`): terminal suppresses all responses.
#derive(Eq, Debug, Hash)
pub(all) enum QuietMode {
  Verbose
  ErrorsOnly
  Silent
}

///|
/// Transmission metadata for Kitty Graphics `transmit` (`a=t`) and `display`
/// (`a=T`) commands.
///
/// - `image_id` (`i=`): explicit unsigned 32-bit image identifier.
/// - `image_number` (`I=`): caller-chosen image number; the terminal assigns a
///   unique `image_id`.
/// - `compressed` (`o=z`): when `true`, marks the payload as zlib-compressed.
/// - `quiet` (`q=`): response suppression level; defaults to `Silent` (`q=2`).
#derive(Eq, Debug, Hash)
pub struct TransmitOptions {
  image_id : UInt32?
  image_number : UInt32?
  compressed : Bool
  quiet : QuietMode
}

///|
/// Construct `TransmitOptions` with sensible fire-and-forget defaults.
pub fn TransmitOptions::TransmitOptions(
  image_id? : UInt32,
  image_number? : UInt32,
  compressed~ : Bool = false,
  quiet~ : QuietMode = Silent,
) -> TransmitOptions {
  { image_id, image_number, compressed, quiet, }
}

///|
/// Visual placement geometry and cursor/layering options for Kitty Graphics
/// `display` (`a=T`) and `place` (`a=p`) commands.
///
/// - `placement_id` (`p=`): explicit placement identifier for reusing/deleting
///   an individual instance of an image.
/// - `columns` (`c=`) and `rows` (`r=`): target placement size in terminal
///   cells.
/// - `source_x` (`x=`), `source_y` (`y=`), `source_width` (`w=`), and
///   `source_height` (`h=`): source image crop rectangle in pixels.
/// - `cell_x_offset` (`X=`) and `cell_y_offset` (`Y=`): sub-cell pixel offset
///   within the starting cell.
/// - `z_index` (`z=`): stacking order relative to text (negative values draw
///   behind text).
/// - `move_cursor` (`C=`): when `true` (`C=0`, protocol default), advances the
///   cursor past the image; when `false` (`C=1`), leaves the cursor in place.
#derive(Eq, Debug, Hash)
pub struct Placement {
  placement_id : UInt32?
  columns : Int32?
  rows : Int32?
  source_x : Int32?
  source_y : Int32?
  source_width : Int32?
  source_height : Int32?
  cell_x_offset : Int32?
  cell_y_offset : Int32?
  z_index : Int32?
  move_cursor : Bool
}

///|
/// Construct a `Placement` with Kitty Graphics protocol defaults.
pub fn Placement::Placement(
  placement_id? : UInt32,
  columns? : Int32,
  rows? : Int32,
  source_x? : Int32,
  source_y? : Int32,
  source_width? : Int32,
  source_height? : Int32,
  cell_x_offset? : Int32,
  cell_y_offset? : Int32,
  z_index? : Int32,
  move_cursor~ : Bool = true,
) -> Placement {
  {
    placement_id,
    columns,
    rows,
    source_x,
    source_y,
    source_width,
    source_height,
    cell_x_offset,
    cell_y_offset,
    z_index,
    move_cursor,
  }
}

///|
/// Selection filter for Kitty Graphics delete commands (`a=d`).
///
/// Combine with `free_data=false` to delete placements while keeping cached
/// image data (lowercase `d=` selector), or `free_data=true` to also free
/// unreferenced image data (uppercase `d=` selector).
#derive(Eq, Debug, Hash)
pub(all) enum DeleteTarget {
  /// Delete all visible placements on screen (`d=a` / `d=A`).
  All
  /// Delete by image ID (`d=i` / `d=I`), optionally narrowed to one placement
  /// (`p=`).
  Image(id~ : UInt32, placement_id~ : UInt32?)
  /// Delete by image number (`d=n` / `d=N`), optionally narrowed to one
  /// placement (`p=`).
  ImageNumber(number~ : UInt32, placement_id~ : UInt32?)
  /// Delete placements intersecting the current cursor cell (`d=c` / `d=C`).
  AtCursor
  /// Delete placements intersecting the 1-based `(col, row)` cell
  /// (`d=p` / `d=P`, `x=col,y=row`).
  AtCell(col~ : Int32, row~ : Int32)
  /// Delete placements intersecting the 1-based `(col, row)` cell at a
  /// specific `z_index` (`d=q` / `d=Q`, `x=col,y=row,z=z_index`).
  AtCellZ(col~ : Int32, row~ : Int32, z_index~ : Int32)
  /// Delete placements intersecting the 1-based column (`d=x` / `d=X`).
  Column(Int32)
  /// Delete placements intersecting the 1-based row (`d=y` / `d=Y`).
  Row(Int32)
  /// Delete placements with the given `z_index` (`d=z` / `d=Z`).
  ZIndex(Int32)
  /// Delete images with IDs in the inclusive range `start..=end`
  /// (`d=r` / `d=R`, `x=start,y=end`).
  IdRange(start~ : UInt32, end~ : UInt32)
}
