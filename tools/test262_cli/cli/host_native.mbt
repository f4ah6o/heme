///|
/// Isolated native OS host boundary for `heme-test262` CLI.
/// Contains only CLI args, file/stdin I/O, stdout/stderr, exit code, and
/// monotonic clock — zero JavaScript execution logic.

///|
extern "C" fn heme_host_argc() -> Int = "heme_host_argc"

///|
extern "C" fn heme_host_argv(index : Int) -> Bytes = "heme_host_argv"

///|
#borrow(path)
extern "C" fn heme_host_read_file(path : Bytes) -> Bytes = "heme_host_read_file"

///|
extern "C" fn heme_host_read_stdin() -> Bytes = "heme_host_read_stdin"

///|
#borrow(data)
extern "C" fn heme_host_write_stdout(data : Bytes) -> Unit = "heme_host_write_stdout"

///|
#borrow(data)
extern "C" fn heme_host_write_stderr(data : Bytes) -> Unit = "heme_host_write_stderr"

///|
extern "C" fn heme_host_exit(code : Int) -> Unit = "heme_host_exit"

///|
extern "C" fn heme_host_monotonic_ns() -> UInt64 = "heme_host_monotonic_ns"

///|
fn str_to_utf8_bytes(s : String) -> Bytes {
  let out : Array[Byte] = []
  for ch in s {
    let cp = ch.to_int()
    if cp <= 0x7f {
      out.push(cp.to_byte())
    } else if cp <= 0x7ff {
      out.push((0xc0 | (cp >> 6)).to_byte())
      out.push((0x80 | (cp & 0x3f)).to_byte())
    } else if cp <= 0xffff {
      out.push((0xe0 | (cp >> 12)).to_byte())
      out.push((0x80 | ((cp >> 6) & 0x3f)).to_byte())
      out.push((0x80 | (cp & 0x3f)).to_byte())
    } else {
      out.push((0xf0 | (cp >> 18)).to_byte())
      out.push((0x80 | ((cp >> 12) & 0x3f)).to_byte())
      out.push((0x80 | ((cp >> 6) & 0x3f)).to_byte())
      out.push((0x80 | (cp & 0x3f)).to_byte())
    }
  }
  Bytes::from_array(out)
}

///|
fn utf8_bytes_to_str(b : Bytes, offset : Int) -> String {
  let sb = StringBuilder()
  let n = b.length()
  let mut i = offset
  while i < n {
    let b0 = b[i].to_int()
    if b0 < 0x80 {
      sb.write_char(Int::unsafe_to_char(b0))
      i = i + 1
    } else if b0 >= 0xc2 && b0 <= 0xdf && i + 1 < n {
      let b1 = b[i + 1].to_int()
      if (b1 & 0xc0) == 0x80 {
        sb.write_char(Int::unsafe_to_char(((b0 & 0x1f) << 6) | (b1 & 0x3f)))
        i = i + 2
      } else {
        sb.write_char('\u{FFFD}')
        i = i + 1
      }
    } else if b0 >= 0xe0 && b0 <= 0xef && i + 2 < n {
      let b1 = b[i + 1].to_int()
      let b2 = b[i + 2].to_int()
      if (b1 & 0xc0) == 0x80 && (b2 & 0xc0) == 0x80 {
        let cp = ((b0 & 0x0f) << 12) | ((b1 & 0x3f) << 6) | (b2 & 0x3f)
        if cp >= 0x800 && !(cp >= 0xd800 && cp <= 0xdfff) {
          sb.write_char(Int::unsafe_to_char(cp))
          i = i + 3
        } else {
          sb.write_char('\u{FFFD}')
          i = i + 1
        }
      } else {
        sb.write_char('\u{FFFD}')
        i = i + 1
      }
    } else if b0 >= 0xf0 && b0 <= 0xf4 && i + 3 < n {
      let b1 = b[i + 1].to_int()
      let b2 = b[i + 2].to_int()
      let b3 = b[i + 3].to_int()
      if (b1 & 0xc0) == 0x80 && (b2 & 0xc0) == 0x80 && (b3 & 0xc0) == 0x80 {
        let cp = ((b0 & 0x07) << 18) |
          ((b1 & 0x3f) << 12) |
          ((b2 & 0x3f) << 6) |
          (b3 & 0x3f)
        if cp >= 0x10000 && cp <= 0x10ffff {
          sb.write_char(Int::unsafe_to_char(cp))
          i = i + 4
        } else {
          sb.write_char('\u{FFFD}')
          i = i + 1
        }
      } else {
        sb.write_char('\u{FFFD}')
        i = i + 1
      }
    } else {
      sb.write_char('\u{FFFD}')
      i = i + 1
    }
  }
  sb.to_string()
}

///|
fn host_get_args() -> Array[String] {
  let argc = heme_host_argc()
  let out : Array[String] = []
  for i = 0; i < argc; i = i + 1 {
    out.push(utf8_bytes_to_str(heme_host_argv(i), 0))
  }
  out
}

///|
fn host_read_file(path : String) -> Result[String, String] {
  let raw = heme_host_read_file(str_to_utf8_bytes(path))
  if raw.length() == 0 {
    Err("failed to read file")
  } else if raw[0] == b'\x01' {
    Ok(utf8_bytes_to_str(raw, 1))
  } else {
    Err(utf8_bytes_to_str(raw, 1))
  }
}

///|
fn host_read_stdin() -> String {
  utf8_bytes_to_str(heme_host_read_stdin(), 0)
}

///|
fn host_write_stdout_line(s : String) -> Unit {
  heme_host_write_stdout(str_to_utf8_bytes(s + "\n"))
}

///|
fn host_write_stderr_line(s : String) -> Unit {
  heme_host_write_stderr(str_to_utf8_bytes(s + "\n"))
}

///|
fn host_exit(code : Int) -> Unit {
  heme_host_exit(code)
}

///|
fn host_monotonic_ns() -> UInt64 {
  heme_host_monotonic_ns()
}
