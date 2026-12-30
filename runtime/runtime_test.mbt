///|
test "runtime std.num and f64 shims" {
  assert_eq(@runtime.num_min(3, 7), 3)
  assert_eq(@runtime.num_max(3, 7), 7)
  assert_eq(@runtime.num_clamp(15, 0, 10), 10)
  assert_eq(@runtime.num_parse_i64("-42"), Some(-42L))
  assert_eq(@runtime.num_parse_u64("123456"), Some(123456UL))
  assert_eq(@runtime.num_parse_u32("99"), Some(99U))
  assert_eq(@runtime.f64_from_bits(0x3ff0_0000_0000_0000UL), 1.0)
  assert_eq(@runtime.f64_to_bits(1.0), 0x3ff0_0000_0000_0000UL)
  assert_eq(@runtime.num_parse_f64_bytes("1e300"), 1.0e300)
  assert_eq(@runtime.num_parse_f64_bytes("1e-300"), 1.0e-300)
  assert_eq(@runtime.num_parse_f64_bytes(".5"), 0.5)
  assert_eq(@runtime.num_parse_f64_bytes("5."), 5.0)
  assert_eq(@runtime.num_parse_f64_bytes("+1.5"), 1.5)
  assert_eq(@runtime.f64_to_bits(@runtime.num_parse_f64_bytes("-0")), 0x8000_0000_0000_0000UL)
  assert_eq(@runtime.num_parse_f64_bytes("1e400"), @runtime.f64_infinity)
  assert_eq(@runtime.num_parse_f64_bytes("1e-400"), 0.0)
}

///|
test "runtime std.bytes and std.text shims" {
  let bs = @runtime.bytes_of_str("AB")
  assert_eq(bs.length(), 2)
  assert_eq(@runtime.bytes_load_u16_le(bs, 0), 0x4241U.to_uint16())
  let buf : Array[Byte] = [b'\x00', b'\x00', b'\x00', b'\x00']
  @runtime.bytes_store_u32_le(buf, 0, 0x1234_5678U)
  assert_eq(@runtime.bytes_load_u32_le(buf, 0), 0x1234_5678U)
  assert_eq(@runtime.bytes_find_byte(buf, b'\x56'), Some(1))
  assert_eq(@runtime.bytes_rfind_byte(buf, b'\x12'), Some(3))
  assert_eq(@runtime.text_repeat("ab", 3), "ababab")
  assert_eq(@runtime.text_join(["a", "b", "c"], ","), "a,b,c")
  assert_eq(@runtime.text_ascii_lower("HelloJS!"), "hellojs!")
  assert_true(@runtime.str_lt("hc-h24", "kn"))
  assert_true(@runtime.blood_cmp("hc-h24", "kn") == @runtime.Ordering::Less)
  let ks = ["kn", "hc-h24", "ca-gregory"]
  @runtime.array_sort(ks)
  assert_eq(ks, ["ca-gregory", "hc-h24", "kn"])
  assert_true(!@runtime.unorm_is_letter_or_number(0x24))
  assert_true(!@runtime.unorm_is_letter_or_number(0x5F))
  assert_true(@runtime.unorm_is_letter_or_number(0x41))
  assert_true(@runtime.unorm_is_letter_or_number(0x30))
  let u1 = @runtime.url_resolve("https://example.org/b.js", "./a.js")
  assert_eq(u1.text, "https://example.org/a.js")
  assert_eq(u1.scheme, "https")
  assert_eq(u1.host, "example.org")
  assert_eq(u1.path, "/a.js")
  let u2 = @runtime.url_resolve("https://example.org/dir/sub/a.js", "../b.js?x=1#h")
  assert_eq(u2.text, "https://example.org/dir/b.js?x=1#h")
  assert_eq(
    @runtime.enc_hex_str(@runtime.crypto_sha256("abc")),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  )
  assert_eq(@runtime.html_encoding_name("latin1"), Some("windows-1252"))
  assert_eq(@runtime.html_encoding_name("utf-16le"), Some("utf-16le"))
  assert_eq(@runtime.html_encoding_name("unknown-enc"), None)
  assert_eq(@runtime.html_decode([b'\x80'], "windows-1252"), "€")
}

///|
test "runtime std.mem, std.slice, and std.time shims" {
  let a : Ref[Int] = { val: 1 }
  let b : Ref[Int] = { val: 2 }
  @runtime.mem_swap(a, b)
  assert_eq(a.val, 2)
  assert_eq(b.val, 1)
  assert_eq(@runtime.mem_replace(a, 9), 2)
  assert_eq(a.val, 9)
  assert_true(@runtime.slice_cmp([1, 2], [1, 3]) == @runtime.Ordering::Less)
  assert_true(@runtime.time_is_leap(2024L))
  assert_true(!@runtime.time_is_leap(2025L))
  assert_eq(@runtime.time_days_in_month(2024L, 2), 29)
  let epoch = @runtime.time_days_from_civil(1970L, 1, 1)
  assert_eq(epoch, 0L)
  assert_eq(@runtime.time_civil_from_days(epoch), (1970L, 1, 1))
  let d = @runtime.time_days_from_civil(2026L, 12, 29)
  assert_eq(d, @runtime.time_days_from_civil(2026L, 12, 29))
  assert_eq(@runtime.time_civil_from_days(d), (2026L, 12, 29))
}

///|
fn utf8_step_err_at(bs : Array[Byte], i : UInt64) -> UInt64? {
  try {
    ignore(@runtime.bytes_utf8_step(bs, i))
    None
  } catch {
    @runtime.Malformed(at~) => Some(at)
  }
}

///|
test "bytes_utf8_step distinguishes truncated prefixes from malformed bytes" {
  // 2-byte sequence splits & invalid continuation
  assert_eq(utf8_step_err_at([b'\xc2'], 0UL), Some(1UL))
  assert_eq(utf8_step_err_at([b'\xc2', b'\x41'], 0UL), Some(1UL))
  assert_eq(utf8_step_err_at([b'\xc2', b'\xa9'], 0UL), None)
  // 3-byte sequence (including UTF-8 BOM) splits, overlong/surrogate, bad cont
  assert_eq(utf8_step_err_at([b'\xef'], 0UL), Some(1UL))
  assert_eq(utf8_step_err_at([b'\xef', b'\xbb'], 0UL), Some(2UL))
  assert_eq(utf8_step_err_at([b'\xef', b'\xbb', b'\x41'], 0UL), Some(2UL))
  assert_eq(utf8_step_err_at([b'\xef', b'\xbb', b'\xbf'], 0UL), None)
  assert_eq(utf8_step_err_at([b'\xe0', b'\x80'], 0UL), Some(1UL))
  assert_eq(utf8_step_err_at([b'\xed', b'\xa0'], 0UL), Some(1UL))
  // 4-byte sequence splits, out-of-range/overlong, bad cont
  assert_eq(utf8_step_err_at([b'\xf0'], 0UL), Some(1UL))
  assert_eq(utf8_step_err_at([b'\xf0', b'\x9f'], 0UL), Some(2UL))
  assert_eq(utf8_step_err_at([b'\xf0', b'\x9f', b'\x98'], 0UL), Some(3UL))
  assert_eq(utf8_step_err_at([b'\xf0', b'\x9f', b'\x41'], 0UL), Some(2UL))
  assert_eq(
    utf8_step_err_at([b'\xf0', b'\x9f', b'\x98', b'\x41'], 0UL),
    Some(3UL),
  )
  assert_eq(
    utf8_step_err_at([b'\xf0', b'\x9f', b'\x98', b'\x80'], 0UL),
    None,
  )
  assert_eq(utf8_step_err_at([b'\xf0', b'\x80'], 0UL), Some(1UL))
  assert_eq(utf8_step_err_at([b'\xf4', b'\x90'], 0UL), Some(1UL))
  // Invalid lead byte does not wait for more bytes
  assert_eq(utf8_step_err_at([b'\x80'], 0UL), Some(0UL))
  assert_eq(utf8_step_err_at([b'\xc0', b'\x80'], 0UL), Some(0UL))
}

///|
fn from_utf8_err_at(bs : Array[Byte]) -> UInt64? {
  try {
    ignore(@runtime.text_from_utf8_slice(bs))
    None
  } catch {
    @runtime.Malformed(at~) => Some(at)
  }
}

///|
test "text_from_utf8_slice validates strict UTF-8 and preserves lossy recovery" {
  assert_eq(@runtime.text_from_utf8_slice([b'a', b'b', b'c']), "abc")
  assert_eq(
    @runtime.text_from_utf8_slice([b'\xe2', b'\x82', b'\xac']),
    "€",
  )
  // Invalid byte 0xff
  assert_eq(from_utf8_err_at([b'a', b'\xff', b'b']), Some(1UL))
  // Overlong encodings
  assert_eq(from_utf8_err_at([b'\xc0', b'\x80']), Some(0UL))
  assert_eq(from_utf8_err_at([b'\xe0', b'\x80', b'\x80']), Some(1UL))
  // UTF-16 surrogate U+D800
  assert_eq(from_utf8_err_at([b'\xed', b'\xa0', b'\x80']), Some(1UL))
  // Truncated multi-byte sequences
  assert_eq(from_utf8_err_at([b'\xe2', b'\x82']), Some(2UL))
  assert_eq(from_utf8_err_at([b'\xf0', b'\x9f', b'\x98']), Some(3UL))
  // Lossy decoding still succeeds without raising and emits U+FFFD
  assert_eq(@runtime.text_from_utf8_lossy([b'a', b'\xff', b'b']), "a\u{FFFD}b")
  assert_eq(@runtime.text_from_utf8_lossy([b'\xc0', b'\x80']), "\u{FFFD}\u{FFFD}")
  assert_eq(@runtime.text_from_utf8_lossy([b'\xed', b'\xa0', b'\x80']), "\u{FFFD}\u{FFFD}\u{FFFD}")
  assert_eq(@runtime.text_from_utf8_lossy([b'\xe2', b'\x82']), "\u{FFFD}\u{FFFD}")
}

///|
test "stage4c PR A runtime UTF-16, scalar, SIMD, and BigInt validation" {
  // utf16_utf8_to_utf16 validates UTF-8 and replaces invalid bytes with U+FFFD
  assert_eq(
    @runtime.utf16_utf8_to_utf16([b'\xf0', b'\x9f', b'\x98', b'\x80']),
    [(0xd83dU).to_uint16(), (0xde00U).to_uint16()],
  )
  assert_eq(
    @runtime.utf16_utf8_to_utf16([b'a', b'\xc0', b'\x80', b'b']),
    [
      (0x61U).to_uint16(),
      (0xfffdU).to_uint16(),
      (0xfffdU).to_uint16(),
      (0x62U).to_uint16(),
    ],
  )
  assert_eq(
    @runtime.utf16_utf8_to_utf16([b'\xed', b'\xa0', b'\x80']),
    [(0xfffdU).to_uint16(), (0xfffdU).to_uint16(), (0xfffdU).to_uint16()],
  )
  // text_from_scalar replaces invalid scalars/surrogates with U+FFFD
  assert_eq(@runtime.text_from_scalar(0x41), "A")
  assert_eq(@runtime.text_from_scalar(0xd800), "\u{FFFD}")
  assert_eq(@runtime.text_from_scalar(-1), "\u{FFFD}")
  assert_eq(@runtime.text_from_scalar(0x110000), "\u{FFFD}")
  // simd_u16x16_load_slice zero-pads past end of slice
  let v = @runtime.simd_u16x16_load_slice([(1U).to_uint16(), (2U).to_uint16()], 0UL)
  assert_eq(v.lanes[0], (1U).to_uint16())
  assert_eq(v.lanes[1], (2U).to_uint16())
  assert_eq(v.lanes[2], (0U).to_uint16())
  assert_eq(v.lanes[15], (0U).to_uint16())
  // bigint_to_str_radix handles valid bases cleanly
  let n = @runtime.bigint_from_u64(255UL)
  assert_eq(@runtime.bigint_to_str_radix(n, 2), "11111111")
  assert_eq(@runtime.bigint_to_str_radix(n, 10), "255")
  assert_eq(@runtime.bigint_to_str_radix(n, 16), "ff")
  assert_eq(@runtime.bigint_to_str_radix(n, 36), "73")
}

///|
test "fs_read_text reads registered virtual files and rejects unknown paths" {
  @runtime.fs_clear_registered()
  @runtime.fs_register_text(
    "pkg/engine/js/runtime.blood",
    "pub linear struct Runtime {}",
  )
  @runtime.fs_register_text("pkg/engine/js/empty.blood", "")
  assert_eq(
    @runtime.fs_read_text("pkg/engine/js/runtime.blood"),
    "pub linear struct Runtime {}",
  )
  assert_eq(
    @runtime.fs_read_text("./pkg/engine/js/runtime.blood"),
    "pub linear struct Runtime {}",
  )
  // Registered empty file succeeds and is distinct from missing path
  assert_eq(@runtime.fs_read_text("pkg/engine/js/empty.blood"), "")
  let missing_err = try {
    ignore(@runtime.fs_read_text("pkg/engine/js/missing.blood"))
    false
  } catch {
    @runtime.NotFound => true
    _ => false
  }
  assert_true(missing_err)
  let empty_path_err = try {
    ignore(@runtime.fs_read_text(""))
    false
  } catch {
    @runtime.Malformed(_) => true
    _ => false
  }
  assert_true(empty_path_err)
  @runtime.fs_clear_registered()
}

///|
test "perf_set_clock injects host clock provider and resets to deterministic counter" {
  let tick : Ref[UInt64] = Ref(5_000_000_000UL)
  @runtime.perf_set_clock(
    Some(fn() {
      tick.val = tick.val + 1_000_000UL
      tick.val
    }),
  )
  assert_eq(@runtime.perf_now_ns(), 5_001_000_000UL)
  assert_eq(@runtime.perf_now_ns(), 5_002_000_000UL)
  @runtime.perf_set_clock(None)
  let a = @runtime.perf_now_ns()
  let b = @runtime.perf_now_ns()
  assert_eq(b - a, 100_000UL)
}
