///|
test "target_from_uname maps supported unix platforms" {
  debug_inspect(
    target_from_uname("Darwin arm64\n"),
    content="Some(\"darwin-aarch64\")",
  )
  debug_inspect(
    target_from_uname("Linux x86_64"),
    content="Some(\"linux-x86_64\")",
  )
  debug_inspect(
    target_from_uname("Linux aarch64", dev_target=true),
    content="Some(\"linux-aarch64-dev\")",
  )
  debug_inspect(target_from_uname("Darwin x86_64"), content="None")
}

///|
test "encode_version_for_url escapes plus sign" {
  inspect(
    encode_version_for_url("1.0.0-rc1+3c0520448"),
    content="1.0.0-rc1%2B3c0520448",
  )
  inspect(encode_version_for_url("latest"), content="latest")
}

///|
test "build_install_plan constructs official archive URLs" {
  let channel : ChannelOption = {
    name: "pinned",
    version: "1.0.0-rc1+3c0520448",
    description: "Pinned",
    is_nightly: false,
    editable: true,
  }
  let plan = build_install_plan(
    channel, "darwin-aarch64", "/tmp/moon", false, false,
  )
  inspect(
    plan.toolchain_url,
    content="https://cli.moonbitlang.com/binaries/1.0.0-rc1%2B3c0520448/moonbit-darwin-aarch64.tar.gz",
  )
  inspect(
    plan.sha256_url,
    content="https://cli.moonbitlang.com/binaries/1.0.0-rc1%2B3c0520448/moonbit-darwin-aarch64.tar.gz.sha256",
  )
  inspect(
    plan.bin_sha256_url,
    content="https://cli.moonbitlang.com/binaries/1.0.0-rc1%2B3c0520448/moonbit-darwin-aarch64.sha256",
  )
  inspect(
    plan.core_url,
    content="https://cli.moonbitlang.com/cores/core-1.0.0-rc1%2B3c0520448.tar.gz",
  )
}

///|
test "interpolate_percent and format helpers" {
  inspect(interpolate_percent(0, 55, 50L, Some(100L)), content="27")
  inspect(interpolate_percent(65, 82, 100L, Some(100L)), content="82")
  inspect(interpolate_percent(0, 55, 50L, None), content="0")
  inspect(format_bytes(512L), content="512 B")
  inspect(format_bytes(2048L), content="2.0 KB")
  inspect(format_bytes(93_714_025L), content="89.3 MB")
  inspect(format_duration_ms(1750L), content="1.7s")
  inspect(
    tildify("/Users/alice/.moon", Some("/Users/alice")),
    content="~/.moon",
  )
  inspect(file_uri("/tmp/moon"), content="file:///tmp/moon")
}

///|
test "progress_state_for reflects indeterminate normal and error states" {
  let channel : ChannelOption = {
    name: "latest",
    version: "latest",
    description: "Stable",
    is_nightly: false,
    editable: false,
  }
  let plan = build_install_plan(
    channel, "darwin-aarch64", "/tmp/moon", false, true,
  )
  let ui = new_ui_state(plan, 80)
  debug_inspect(progress_state_for(ui), content="Indeterminate")
  ui.indeterminate = false
  ui.overall_percent = 42
  debug_inspect(progress_state_for(ui), content="Normal(42)")
  ui.failed_message = Some("network reset")
  debug_inspect(progress_state_for(ui), content="Error(42)")
}

///|
test "install frame emits OSC 9;4 progress and OSC 8 hyperlinks" {
  let channel : ChannelOption = {
    name: "latest",
    version: "latest",
    description: "Stable",
    is_nightly: false,
    editable: false,
  }
  let plan = build_install_plan(
    channel, "darwin-aarch64", "/tmp/moon", false, true,
  )
  let ui = new_ui_state(plan, 80)
  ui.indeterminate = false
  ui.overall_percent = 33
  let (cmds, lines) = build_install_frame_commands(
    ui,
    Some("/Users/alice"),
    palette_for_background(None),
  )
  inspect(lines > 0, content="true")
  let has_progress = cmds.iter().any(cmd => cmd == SetProgress(Normal(33)))
  let has_toolchain_link = cmds
    .iter()
    .any(cmd => cmd == BeginHyperlink(plan.toolchain_url, id=None))
  let has_location_link = cmds
    .iter()
    .any(cmd => cmd == BeginHyperlink("file:///tmp/moon", id=None))
  inspect(has_progress, content="true")
  inspect(has_toolchain_link, content="true")
  inspect(has_location_link, content="true")
}

///|
test "completion summary emits version lines and shell export" {
  let versions : VerifiedVersions = {
    lines: [
      "moon 0.1.20261207 (454d7df 2026-12-07) /tmp/moon/bin/moon", "moonc v1.0.0-rc2+ca74ebe6d (2026-12-04) /tmp/moon/bin/moonc",
      "moonrun 0.1.20261207 (454d7df 2026-12-07) /tmp/moon/bin/moonrun",
    ],
  }
  let cmds = build_completion_commands(
    versions,
    "export PATH=\"/tmp/moon/bin:$PATH\"",
    palette_for_background(None),
  )
  let has_version_line = cmds
    .iter()
    .any(cmd => {
      cmd ==
      Print(
        "    moonc v1.0.0-rc2+ca74ebe6d (2026-12-04) /tmp/moon/bin/moonc\r\n",
      )
    })
  let has_export = cmds
    .iter()
    .any(cmd => cmd == Print("      export PATH=\"/tmp/moon/bin:$PATH\"\r\n"))
  inspect(has_version_line, content="true")
  inspect(has_export, content="true")
}

///|
test "sha256 parsing and formatting" {
  let sample = "2F7C2A55EFC04D699AC09421437615ACED85BDD404561689CB7F465D597CE0B5  moonbit-darwin-aarch64.tar.gz\n"
  debug_inspect(
    parse_sha256_hex(sample),
    content="Some(\"2f7c2a55efc04d699ac09421437615aced85bdd404561689cb7f465d597ce0b5\")",
  )
  inspect(
    short_sha256(
      "2f7c2a55efc04d699ac09421437615aced85bdd404561689cb7f465d597ce0b5",
    ),
    content="2f7c2a55ef…7ce0b5",
  )
  debug_inspect(parse_sha256_hex("not-a-hash"), content="None")
}

///|
test "parse_sha256_manifest extracts binary checksums" {
  let manifest_text =
    #|f1325358915bde18b8c55676abe4824288724d0ef4350e8a6d15444f8c2dc316  ./moon
    #|5339a1248ecb576d038b51cfe2251034be06c7d86a2565d28d36d135015b10ca  ./moonc
    #|47482c263d49248b4feb2310c3db603550603bfe15c952870eb7a1416c39ad76  ./internal/tcc
    #|
  let manifest = parse_sha256_manifest(manifest_text)
  debug_inspect(
    manifest.get("moon"),
    content="Some(\"f1325358915bde18b8c55676abe4824288724d0ef4350e8a6d15444f8c2dc316\")",
  )
  debug_inspect(
    manifest.get("moonc"),
    content="Some(\"5339a1248ecb576d038b51cfe2251034be06c7d86a2565d28d36d135015b10ca\")",
  )
  debug_inspect(
    manifest.get("internal/tcc"),
    content="Some(\"47482c263d49248b4feb2310c3db603550603bfe15c952870eb7a1416c39ad76\")",
  )
}

///|
test "parse_cli parses --force flag" {
  let cfg = parse_cli(["--force", "--moon-home", "/tmp/m"])
  inspect(cfg.force, content="true")
  debug_inspect(cfg.moon_home_override, content="Some(\"/tmp/m\")")
  let short_cfg = parse_cli(["-f"])
  inspect(short_cfg.force, content="true")
  let default_cfg = parse_cli([])
  inspect(default_cfg.force, content="false")
}

///|
test "up-to-date summary prints version lines and force hint" {
  let channel : ChannelOption = {
    name: "latest",
    version: "latest",
    description: "Stable",
    is_nightly: false,
    editable: false,
  }
  let plan = build_install_plan(
    channel, "darwin-aarch64", "/tmp/moon", false, false,
  )
  let cmds = build_up_to_date_commands(
    plan,
    { lines: ["moon 0.1.20261207 /tmp/moon/bin/moon"], },
    palette_for_background(None),
  )
  let has_msg = cmds
    .iter()
    .any(cmd => cmd == Print("✓  MoonBit (latest) is already up to date!"))
  let has_force_hint = cmds
    .iter()
    .any(cmd => {
      cmd == Print("    Use --force (-f) to reinstall anyway.\r\n\r\n")
    })
  inspect(has_msg, content="true")
  inspect(has_force_hint, content="true")
}

///|
test "custom version input sanitization and editing helpers" {
  inspect(
    sanitize_version_input(" 1.0.0-rc1+abc \r\n\t"),
    content="1.0.0-rc1+abc",
  )
  inspect(pop_last_char("1.0"), content="1.")
  inspect(pop_last_char(""), content="")
}

///|
test "selector editing mode shows cursor at version input" {
  let channels = default_channels("1.0.0-rc1+3c0520448", None)
  let frame = build_selector_commands(
    channels,
    2,
    true,
    "1.0.0-rc2+deadbeef",
    None,
    0,
    0,
    palette_for_background(Some({ red: 65535, green: 65535, blue: 65535, })),
  )
  inspect(frame.cursor_row < frame.total_lines, content="true")
  let shows_cursor = frame.commands.iter().any(cmd => cmd == ShowCursor)
  let has_input = frame.commands
    .iter()
    .any(cmd => cmd == Print("1.0.0-rc2+deadbeef"))
  inspect(shows_cursor, content="true")
  inspect(has_input, content="true")
}

///|
test "OSC 11 background luminance picks high-contrast light or dark palette" {
  inspect(
    is_light_background({ red: 65535, green: 65535, blue: 65535, }),
    content="true",
  )
  inspect(
    is_light_background({ red: 4096, green: 4096, blue: 6144, }),
    content="false",
  )
  let light = palette_for_background(
    Some({ red: 65535, green: 65535, blue: 65535, }),
  )
  let dark = palette_for_background(Some({ red: 0, green: 0, blue: 0, }))
  debug_inspect(light.accent, content="Basic(Blue)")
  debug_inspect(dark.accent, content="Basic(BrightCyan)")
}
