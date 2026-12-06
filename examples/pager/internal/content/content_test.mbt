///|
test "Content::push_back adds a new offset to the back of Content" {
  let content = @content.Content(offset=42L, window=3)
  assert_eq(content.get_row(0), None)
  assert_eq(content.get_window(), @content.Span(start=42L, end=42L))

  content.push_back(43L)
  assert_eq(content.start(), 42L)
  assert_eq(content.end(), 43L)
  assert_eq(content.get_row(0), Some(@content.Span(start=42L, end=43L)))
  assert_eq(content.get_row(1), None)
  assert_eq(content.get_window(), @content.Span(start=42L, end=43L))

  content.push_back(44L)
  assert_eq(content.end(), 44L)
  assert_eq(content.get_row(1), Some(@content.Span(start=43L, end=44L)))

  content.push_back(45L)
  content.push_back(46L)
  assert_eq(content.get_window(), @content.Span(start=42L, end=45L))
  assert_eq(content.after_window(), 1)
}

///|
test "Content::push_front adds a new offset to the front of Content" {
  let content = @content.Content(offset=42L, window=3)
  assert_eq(content.get_row(0), None)
  assert_eq(content.get_window(), @content.Span(start=42L, end=42L))

  content.push_front(41L)
  assert_eq(content.start(), 41L)
  assert_eq(content.end(), 42L)
  assert_eq(content.get_row(0), None)
  assert_eq(content.before_window(), 1)

  content.move_window(-1)
  assert_eq(content.get_row(0), Some(@content.Span(start=41L, end=42L)))

  content.push_back(43L)
  assert_eq(content.end(), 43L)
  assert_eq(content.get_row(1), Some(@content.Span(start=42L, end=43L)))

  content.push_front(40L)
  content.push_back(44L)
  assert_eq(content.get_window(), @content.Span(start=41L, end=44L))
}

///|
test "Content::shrink_front and Content::shrink_back can shrink lines outside window" {
  let content = @content.Content(offset=42L, window=3)
  content.push_front(41L)
  content.push_front(40L)
  content.push_front(39L)
  content.push_front(38L)
  content.push_back(43L)
  content.push_back(44L)
  content.push_back(45L)
  content.push_back(46L)
  content.push_back(47L)
  assert_eq(content.start(), 38L)
  assert_eq(content.end(), 47L)
  assert_eq(content.before_window(), 4)
  assert_eq(content.after_window(), 2)
  assert_eq(content.get_window(), @content.Span(start=42L, end=45L))

  content.shrink_front(1)
  assert_eq(content.start(), 41L)

  content.shrink_back(1)
  assert_eq(content.end(), 46L)
}

///|
test "Content::reset keeps only offset" {
  let content = @content.Content(offset=42L, window=3)
  content.push_back(43L)
  content.push_back(44L)
  assert_eq(content.get_window(), @content.Span(start=42L, end=44L))

  content.reset(67L)
  assert_eq(content.get_window(), @content.Span(start=67L, end=67L))
}
