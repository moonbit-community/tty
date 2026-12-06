///|
/// ANSI basic and bright colors.
#derive(Eq, Debug, Hash)
pub(all) enum BasicColor {
  Black
  Red
  Green
  Yellow
  Blue
  Magenta
  Cyan
  White
  BrightBlack
  BrightRed
  BrightGreen
  BrightYellow
  BrightBlue
  BrightMagenta
  BrightCyan
  BrightWhite
}

///|
/// 16-bit RGB color value.
///
/// Components are expected to be in the range `0..65535`.
#derive(Eq, Debug, Hash)
pub(all) struct Rgb16 {
  red : Int32
  green : Int32
  blue : Int32
}

///|
/// Terminal color value for foreground and background style sequences.
#derive(Eq, Debug, Hash)
pub(all) enum Color {
  Default
  Basic(BasicColor)
  Indexed(Int32)
  Rgb(Int32, Int32, Int32)
}
