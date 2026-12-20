///|
test "kitty graphics query sequences" {
  @debug.assert_eq(
    @vt.query_kitty_graphics_support, b"\x1b_Gi=2147483647,s=1,v=1,a=q,t=d,f=24;AAAA\x1b\\",
  )
  @debug.assert_eq(
    @vt.query_kitty_graphics_support_with_da, b"\x1b_Gi=2147483647,s=1,v=1,a=q,t=d,f=24;AAAA\x1b\\\x1b[c",
  )
}

///|
test "kitty graphics transmit supports png rgb rgba and zlib compression" {
  @debug.assert_eq(
    @vt.transmit_kitty_image(
      Direct(b"a"),
      format=Png,
      options=TransmitOptions(image_id=7U),
    ),
    b"\x1b_Ga=t,f=100,t=d,q=2,i=7;YQ==\x1b\\",
  )
  @debug.assert_eq(
    @vt.transmit_kitty_image(
      Direct(b"\x01\x02\x03"),
      format=Rgb(width=1, height=1),
      options=TransmitOptions(
        image_number=9U,
        compressed=true,
        quiet=ErrorsOnly,
      ),
    ),
    b"\x1b_Ga=t,f=24,s=1,v=1,t=d,o=z,q=1,I=9;AQID\x1b\\",
  )
  @debug.assert_eq(
    @vt.transmit_kitty_image(
      Direct(b"\x01\x02\x03\x04"),
      format=Rgba(width=1, height=1),
      options=TransmitOptions(quiet=Verbose),
    ),
    b"\x1b_Ga=t,f=32,s=1,v=1,t=d;AQIDBA==\x1b\\",
  )
}

///|
test "kitty graphics direct transfer chunks at 3072 raw bytes with quiet repeated" {
  let payload = Bytes::make(3073, b'A')
  let encoded = @vt.transmit_kitty_image(
    Direct(payload),
    format=Png,
    options=TransmitOptions(image_id=42U, quiet=Silent),
  )
  let text = @utf8.decode(encoded)
  let prefix = "\u{1B}_Ga=t,f=100,t=d,q=2,m=1,i=42;"
  let separator = "\u{1B}\\\u{1B}_Gq=2,m=0;QQ==\u{1B}\\"
  assert_true(text.has_prefix(prefix))
  assert_true(text.has_suffix(separator))
  // First chunk raw 3072 bytes encodes to 4096 base64 characters.
  assert_eq(text.length(), prefix.length() + 4096 + separator.length())
}

///|
test "kitty graphics direct transfer verbose continuation chunks omit q" {
  let payload = Bytes::make(6145, b'A')
  let encoded = @vt.transmit_kitty_image(
    Direct(payload),
    format=Png,
    options=TransmitOptions(quiet=Verbose),
  )
  let text = @utf8.decode(encoded)
  assert_true(text.has_prefix("\u{1B}_Ga=t,f=100,t=d,m=1;"))
  assert_true(text.contains("\u{1B}\\\u{1B}_Gm=1;"))
  assert_true(text.has_suffix("\u{1B}\\\u{1B}_Gm=0;QQ==\u{1B}\\"))
}

///|
test "kitty graphics file and temp file transfers encode path offset and size" {
  @debug.assert_eq(
    @vt.transmit_kitty_image(
      @kitty_graphics.ImageSource::file("/tmp/a.png", offset=16L, size=256L),
      format=Png,
      options=TransmitOptions(image_id=3U),
    ),
    b"\x1b_Ga=t,f=100,t=f,q=2,i=3,S=256,O=16;L3RtcC9hLnBuZw==\x1b\\",
  )
  @debug.assert_eq(
    @vt.display_kitty_image(
      @kitty_graphics.ImageSource::temp_file("/tmp/tty-graphics-protocol.png"),
      format=Png,
      options=TransmitOptions(),
      placement=Placement(columns=10, rows=5, move_cursor=false),
    ),
    b"\x1b_Ga=T,f=100,t=t,q=2,c=10,r=5,C=1;L3RtcC90dHktZ3JhcGhpY3MtcHJvdG9jb2wucG5n\x1b\\",
  )
}

///|
test "kitty graphics display and place encode all placement fields" {
  let placement = @kitty_graphics.Placement(
    placement_id=4U,
    columns=20,
    rows=10,
    source_x=0,
    source_y=8,
    source_width=100,
    source_height=50,
    cell_x_offset=2,
    cell_y_offset=3,
    z_index=-1,
    move_cursor=false,
  )
  @debug.assert_eq(
    @vt.display_kitty_image(
      Direct(b"abc"),
      format=Png,
      options=TransmitOptions(image_id=7U, quiet=ErrorsOnly),
      placement~,
    ),
    b"\x1b_Ga=T,f=100,t=d,q=1,i=7,p=4,c=20,r=10,x=0,y=8,w=100,h=50,X=2,Y=3,z=-1,C=1;YWJj\x1b\\",
  )
  @debug.assert_eq(
    @vt.place_kitty_image(image_id=7U, placement~, quiet=Silent),
    b"\x1b_Ga=p,q=2,i=7,p=4,c=20,r=10,x=0,y=8,w=100,h=50,X=2,Y=3,z=-1,C=1\x1b\\",
  )
  @debug.assert_eq(
    @vt.place_kitty_image(
      image_number=12U,
      placement=Placement(z_index=-2147483648),
      quiet=Verbose,
    ),
    b"\x1b_Ga=p,I=12,z=-2147483648\x1b\\",
  )
}

///|
test "kitty graphics delete encodes all targets and free_data casing" {
  @debug.assert_eq(
    @vt.delete_kitty_images(All, free_data=false, quiet=Silent),
    b"\x1b_Ga=d,d=a,q=2\x1b\\",
  )
  @debug.assert_eq(
    @vt.delete_kitty_images(All, free_data=true, quiet=Verbose),
    b"\x1b_Ga=d,d=A\x1b\\",
  )
  @debug.assert_eq(
    @vt.delete_kitty_images(
      Image(id=10U, placement_id=Some(2U)),
      free_data=false,
      quiet=Silent,
    ),
    b"\x1b_Ga=d,d=i,i=10,p=2,q=2\x1b\\",
  )
  @debug.assert_eq(
    @vt.delete_kitty_images(
      Image(id=4294967295U, placement_id=None),
      free_data=true,
      quiet=ErrorsOnly,
    ),
    b"\x1b_Ga=d,d=I,i=4294967295,q=1\x1b\\",
  )
  @debug.assert_eq(
    @vt.delete_kitty_images(
      ImageNumber(number=5U, placement_id=Some(1U)),
      free_data=true,
      quiet=Silent,
    ),
    b"\x1b_Ga=d,d=N,I=5,p=1,q=2\x1b\\",
  )
  @debug.assert_eq(
    @vt.delete_kitty_images(AtCursor, free_data=false, quiet=Silent),
    b"\x1b_Ga=d,d=c,q=2\x1b\\",
  )
  @debug.assert_eq(
    @vt.delete_kitty_images(AtCursor, free_data=true, quiet=Silent),
    b"\x1b_Ga=d,d=C,q=2\x1b\\",
  )
  @debug.assert_eq(
    @vt.delete_kitty_images(AtCell(col=3, row=4), free_data=true, quiet=Silent),
    b"\x1b_Ga=d,d=P,x=3,y=4,q=2\x1b\\",
  )
  @debug.assert_eq(
    @vt.delete_kitty_images(
      AtCellZ(col=3, row=4, z_index=-2),
      free_data=false,
      quiet=Silent,
    ),
    b"\x1b_Ga=d,d=q,x=3,y=4,z=-2,q=2\x1b\\",
  )
  @debug.assert_eq(
    @vt.delete_kitty_images(Column(5), free_data=true, quiet=Silent),
    b"\x1b_Ga=d,d=X,x=5,q=2\x1b\\",
  )
  @debug.assert_eq(
    @vt.delete_kitty_images(Row(6), free_data=false, quiet=Silent),
    b"\x1b_Ga=d,d=y,y=6,q=2\x1b\\",
  )
  @debug.assert_eq(
    @vt.delete_kitty_images(ZIndex(-1), free_data=true, quiet=Silent),
    b"\x1b_Ga=d,d=Z,z=-1,q=2\x1b\\",
  )
  @debug.assert_eq(
    @vt.delete_kitty_images(
      IdRange(start=10U, end=20U),
      free_data=true,
      quiet=Silent,
    ),
    b"\x1b_Ga=d,d=R,x=10,y=20,q=2\x1b\\",
  )
}

///|
test "kitty graphics omits invalid non-positive optional fields" {
  @debug.assert_eq(
    @vt.display_kitty_image(
      Direct(b""),
      format=Rgb(width=0, height=-1),
      options=TransmitOptions(image_id=0U, image_number=0U),
      placement=Placement(
        placement_id=0U,
        columns=0,
        rows=-2,
        source_x=-1,
        source_y=-1,
        source_width=0,
        source_height=0,
        cell_x_offset=-1,
        cell_y_offset=-1,
      ),
    ),
    b"\x1b_Ga=T,f=24,t=d,q=2;\x1b\\",
  )
}
