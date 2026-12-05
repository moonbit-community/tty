///|
pub struct Line {
  head : Int64
  tail : Int64
  text : String
}

///|
pub fn Line::Line(head~ : Int64, tail~ : Int64, text : String) -> Line {
  { head, tail, text, }
}
