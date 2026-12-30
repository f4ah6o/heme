///|
/// Pure MoonBit runtime shims for Blood `std.utf16`.
pub fn utf16_is_high_surrogate(u : UInt16) -> Bool {
  let v = u.to_int()
  v >= 0xd800 && v <= 0xdbff
}

///|
pub fn utf16_is_low_surrogate(u : UInt16) -> Bool {
  let v = u.to_int()
  v >= 0xdc00 && v <= 0xdfff
}

///|
pub fn utf16_surrogate_scalar(hi : UInt16, lo : UInt16) -> Int {
  0x10000 + (((hi.to_int() - 0xd800) << 10) | (lo.to_int() - 0xdc00))
}

///|
pub fn utf16_to_wtf8(units : Array[UInt16]) -> Array[Byte] {
  let out : Array[Byte] = []
  let n = units.length()
  let mut i = 0
  while i < n {
    let u = units[i]
    let v = u.to_int()
    if v < 0x80 {
      out.push(v.to_byte())
      i = i + 1
    } else if v < 0x800 {
      out.push((0xc0 | (v >> 6)).to_byte())
      out.push((0x80 | (v & 0x3f)).to_byte())
      i = i + 1
    } else if utf16_is_high_surrogate(u) &&
      i + 1 < n &&
      utf16_is_low_surrogate(units[i + 1]) {
      let cp = utf16_surrogate_scalar(u, units[i + 1])
      out.push((0xf0 | (cp >> 18)).to_byte())
      out.push((0x80 | ((cp >> 12) & 0x3f)).to_byte())
      out.push((0x80 | ((cp >> 6) & 0x3f)).to_byte())
      out.push((0x80 | (cp & 0x3f)).to_byte())
      i = i + 2
    } else {
      out.push((0xe0 | (v >> 12)).to_byte())
      out.push((0x80 | ((v >> 6) & 0x3f)).to_byte())
      out.push((0x80 | (v & 0x3f)).to_byte())
      i = i + 1
    }
  }
  out
}

///|
pub fn[T : ToByteArray] utf16_utf8_to_utf16(input : T) -> Array[UInt16] {
  let bs = input.to_byte_array()
  let out : Array[UInt16] = []
  let n = bs.length().to_uint64()
  let mut i = 0UL
  while i < n {
    let cp = try {
      let dec = bytes_decode_utf8_at(bs, i)
      i = i + dec.len
      dec.c.reinterpret_as_int()
    } catch {
      _ => {
        i = i + 1UL
        0xfffd
      }
    }
    if cp <= 0xffff {
      out.push(cp.to_uint16())
    } else {
      let u = cp - 0x10000
      out.push((0xd800 + (u >> 10)).to_uint16())
      out.push((0xdc00 + (u & 0x3ff)).to_uint16())
    }
  }
  out
}

///|
pub fn[T : ToByteArray] utf16_utf8_to_utf16_into(
  input : T,
  out : Array[UInt16],
) -> Unit {
  for u in utf16_utf8_to_utf16(input) {
    out.push(u)
  }
}
