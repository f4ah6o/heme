///|
/// Pure MoonBit runtime shims for Blood `std.bytes` and `std.text`.
pub suberror Malformed {
  Malformed(at~ : UInt64)
}

///|
pub(all) suberror NotFound {
  NotFound
}

///|
pub fn not_found_err() -> NotFound {
  NotFound
}

///|
pub(all) struct BytesBuf {
  buf : Array[Byte]
}

///|
pub fn BytesBuf::new() -> BytesBuf {
  { buf: [] }
}

///|
pub fn[T : BloodNum] BytesBuf::with_capacity(n : T) -> BytesBuf {
  { buf: Array(capacity=n.blood_to_i32()) }
}

///|
pub fn BytesBuf::view_of(self : BytesBuf) -> Array[Byte] {
  self.buf
}

///|
pub fn BytesBuf::truncate(self : BytesBuf, n : Int) -> Unit {
  while self.buf.length() > n {
    ignore(self.buf.pop())
  }
}

///|
pub fn BytesBuf::push_byte(self : BytesBuf, b : Byte) -> Unit {
  self.buf.push(b)
}

///|
pub fn BytesBuf::push_bytes(self : BytesBuf, bs : Array[Byte]) -> Unit {
  for b in bs {
    self.buf.push(b)
  }
}

///|
pub fn BytesBuf::push_str(self : BytesBuf, s : String) -> Unit {
  self.push_bytes(bytes_of_str(s))
}

///|
pub fn[T : BloodNum] BytesBuf::push_u16_be(self : BytesBuf, v : T) -> Unit {
  let n = v.blood_to_u32()
  self.buf.push(((n >> 8) & 0xffU).to_byte())
  self.buf.push((n & 0xffU).to_byte())
}

///|
pub fn[T : BloodNum] BytesBuf::push_u32_be(self : BytesBuf, v : T) -> Unit {
  let n = v.blood_to_u32()
  self.buf.push(((n >> 24) & 0xffU).to_byte())
  self.buf.push(((n >> 16) & 0xffU).to_byte())
  self.buf.push(((n >> 8) & 0xffU).to_byte())
  self.buf.push((n & 0xffU).to_byte())
}

///|
pub fn[T : BloodNum] BytesBuf::push_u64_le(self : BytesBuf, v : T) -> Unit {
  let n = v.blood_to_u64()
  for i = 0; i < 8; i = i + 1 {
    self.buf.push(((n >> (i * 8)) & 0xffUL).to_byte())
  }
}

///|
pub fn BytesBuf::as_bytes(self : BytesBuf) -> Array[Byte] {
  self.buf
}

///|
pub fn BytesBuf::length(self : BytesBuf) -> Int {
  self.buf.length()
}

///|
pub fn BytesBuf::to_str(self : BytesBuf) -> String {
  let buf = StringBuilder()
  let n = self.buf.length().to_uint64()
  let mut i = 0UL
  while i < n {
    try {
      let dec = bytes_decode_utf8_at(self.buf, i)
      buf.write_char(Int::unsafe_to_char(dec.c.reinterpret_as_int()))
      i = i + dec.len
    } catch {
      _ => {
        buf.write_char('\u{FFFD}')
        i = i + 1UL
      }
    }
  }
  buf.to_string()
}

///|
pub fn bytes_of_str(s : String) -> Array[Byte] {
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
  out
}

///|
pub fn bytes_to_array(b : Bytes) -> Array[Byte] {
  let out : Array[Byte] = []
  for i = 0; i < b.length(); i = i + 1 {
    out.push(b[i])
  }
  out
}

///|
pub trait ToByteArray {
  to_byte_array(Self) -> Array[Byte]
}

///|
pub impl ToByteArray for Array[Byte] with to_byte_array(self) {
  self
}

///|
pub impl ToByteArray for String with to_byte_array(self) {
  bytes_of_str(self)
}

///|
pub impl ToByteArray for StringView with to_byte_array(self) {
  bytes_of_str(self.to_owned())
}

///|
pub impl ToByteArray for Bytes with to_byte_array(self) {
  bytes_to_array(self)
}

///|
pub impl ToByteArray for BytesBuf with to_byte_array(self) {
  self.buf
}

///|
pub impl ToByteArray for FixedArray[Byte] with to_byte_array(self) {
  let out : Array[Byte] = Array(capacity=self.length())
  for i = 0; i < self.length(); i = i + 1 {
    out.push(self[i])
  }
  out
}

///|
pub trait ByteSink {
  blood_push_bytes(Self, Array[Byte]) -> Unit
}

///|
pub impl ByteSink for Array[Byte] with blood_push_bytes(self, bs) {
  for b in bs {
    self.push(b)
  }
}

///|
pub impl ByteSink for BytesBuf with blood_push_bytes(self, bs) {
  self.push_bytes(bs)
}

///|
pub fn[D : ByteSink, S : ToByteArray] push_bytes(dst : D, src : S) -> Unit {
  dst.blood_push_bytes(src.to_byte_array())
}

///|
pub fn[T : ToByteArray] to_byte_array(x : T) -> Array[Byte] {
  x.to_byte_array()
}

///|
pub trait BloodLen {
  blood_len(Self) -> UInt64
}

///|
pub impl[T] BloodLen for Array[T] with blood_len(self) {
  self.length().to_uint64()
}

///|
pub impl[T] BloodLen for FixedArray[T] with blood_len(self) {
  self.length().to_uint64()
}

///|
pub impl BloodLen for Bytes with blood_len(self) {
  self.length().to_uint64()
}

///|
pub impl BloodLen for BytesBuf with blood_len(self) {
  self.buf.length().to_uint64()
}

///|
pub impl BloodLen for String with blood_len(self) {
  bytes_of_str(self).length().to_uint64()
}

///|
pub impl BloodLen for StringView with blood_len(self) {
  bytes_of_str(self.to_owned()).length().to_uint64()
}

///|
pub impl[K, V] BloodLen for Map[K, V] with blood_len(self) {
  self.length().to_uint64()
}

///|
pub impl[T] BloodLen for Set[T] with blood_len(self) {
  self.length().to_uint64()
}

///|
pub fn[T : BloodLen] len(x : T) -> UInt64 {
  x.blood_len()
}

///|
pub trait Sliceable {
  blood_slice(Self, Int, Int) -> Self
  blood_slice_from(Self, Int) -> Self
}

///|
pub impl[T] Sliceable for Array[T] with blood_slice(self, start, end) {
  let out : Array[T] = []
  let lo = if start < 0 { 0 } else { start }
  let hi = if end > self.length() { self.length() } else { end }
  for i = lo; i < hi; i = i + 1 {
    out.push(self[i])
  }
  out
}

///|
pub impl[T] Sliceable for Array[T] with blood_slice_from(self, start) {
  Sliceable::blood_slice(self, start, self.length())
}

///|
pub impl[T] Sliceable for FixedArray[T] with blood_slice(self, start, end) {
  let lo = if start < 0 {
    0
  } else if start > self.length() {
    self.length()
  } else {
    start
  }
  let hi = if end < lo {
    lo
  } else if end > self.length() {
    self.length()
  } else {
    end
  }
  let n = hi - lo
  if n == 0 {
    return []
  }
  FixedArray::makei(n, fn(i) { self[lo + i] })
}

///|
pub impl[T] Sliceable for FixedArray[T] with blood_slice_from(self, start) {
  Sliceable::blood_slice(self, start, self.length())
}

///|
pub impl Sliceable for Bytes with blood_slice(self, start, end) {
  let lo = if start < 0 {
    0
  } else if start > self.length() {
    self.length()
  } else {
    start
  }
  let hi = if end < lo {
    lo
  } else if end > self.length() {
    self.length()
  } else {
    end
  }
  let n = hi - lo
  Bytes::makei(n, fn(i) { self[lo + i] })
}

///|
pub impl Sliceable for Bytes with blood_slice_from(self, start) {
  Sliceable::blood_slice(self, start, self.length())
}

///|
fn utf8_slice_str(s : String, start : Int, end : Int) -> String {
  let bs = bytes_of_str(s)
  let n = bs.length()
  let lo = if start < 0 { 0 } else if start > n { n } else { start }
  let hi = if end < lo { lo } else if end > n { n } else { end }
  let sub : Array[Byte] = Array(capacity=hi - lo)
  for i = lo; i < hi; i = i + 1 {
    sub.push(bs[i])
  }
  let buf : BytesBuf = { buf: sub }
  buf.to_str()
}

///|
pub impl Sliceable for String with blood_slice(self, start, end) {
  utf8_slice_str(self, start, end)
}

///|
pub impl Sliceable for String with blood_slice_from(self, start) {
  utf8_slice_str(self, start, bytes_of_str(self).length())
}

///|
pub impl Sliceable for StringView with blood_slice(self, start, end) {
  let out = utf8_slice_str(self.to_owned(), start, end)
  out.clamped_view(start=0, end=out.length())
}

///|
pub impl Sliceable for StringView with blood_slice_from(self, start) {
  let s = self.to_owned()
  let out = utf8_slice_str(s, start, bytes_of_str(s).length())
  out.clamped_view(start=0, end=out.length())
}

///|
pub fn[T : Sliceable] slice(x : T, start : Int, end : Int) -> T {
  x.blood_slice(start, end)
}

///|
pub fn[T : Sliceable] slice_from(x : T, start : Int) -> T {
  x.blood_slice_from(start)
}

///|
pub fn str_chars(s : String) -> Array[UInt] {
  let out : Array[UInt] = []
  for ch in s {
    out.push(ch.to_int().reinterpret_as_uint())
  }
  out
}

///|
pub fn[B : ToByteArray] bytes_rfind_byte_u64(
  buf : B,
  target : Byte,
) -> UInt64? {
  let bs = buf.to_byte_array()
  let mut i = bs.length() - 1
  while i >= 0 {
    if bs[i] == target {
      return Some(i.to_uint64())
    }
    i = i - 1
  }
  None
}

///|
pub trait ByteMutBuf {
  blood_set_byte(Self, Int, Byte) -> Unit
}

///|
pub impl ByteMutBuf for Array[Byte] with blood_set_byte(self, idx, b) {
  self[idx] = b
}

///|
pub impl ByteMutBuf for FixedArray[Byte] with blood_set_byte(self, idx, b) {
  self[idx] = b
}

///|
pub impl ByteMutBuf for MutArrayView[Byte] with blood_set_byte(self, idx, b) {
  self[idx] = b
}

///|
pub fn[B : ByteMutBuf, T : BloodNum, C : BloodNum] bytes_encode_utf8_at(
  buf : B,
  offset : T,
  cp_val : C,
) -> UInt64 {
  let off = offset.blood_to_i32()
  let cp = cp_val.blood_to_i32()
  if cp <= 0x7f {
    buf.blood_set_byte(off, cp.to_byte())
    1UL
  } else if cp <= 0x7ff {
    buf.blood_set_byte(off, (0xc0 | (cp >> 6)).to_byte())
    buf.blood_set_byte(off + 1, (0x80 | (cp & 0x3f)).to_byte())
    2UL
  } else if cp <= 0xffff {
    buf.blood_set_byte(off, (0xe0 | (cp >> 12)).to_byte())
    buf.blood_set_byte(off + 1, (0x80 | ((cp >> 6) & 0x3f)).to_byte())
    buf.blood_set_byte(off + 2, (0x80 | (cp & 0x3f)).to_byte())
    3UL
  } else {
    buf.blood_set_byte(off, (0xf0 | (cp >> 18)).to_byte())
    buf.blood_set_byte(off + 1, (0x80 | ((cp >> 12) & 0x3f)).to_byte())
    buf.blood_set_byte(off + 2, (0x80 | ((cp >> 6) & 0x3f)).to_byte())
    buf.blood_set_byte(off + 3, (0x80 | (cp & 0x3f)).to_byte())
    4UL
  }
}

///|
pub fn[B : ToByteArray] enc_hex_str(b : B) -> String {
  let hex = "0123456789abcdef"
  let bs = b.to_byte_array()
  let sb = StringBuilder()
  for byte in bs {
    let v = byte.to_int()
    sb.write_char(Int::unsafe_to_char(hex.code_unit_at((v >> 4) & 0xf).to_int()))
    sb.write_char(Int::unsafe_to_char(hex.code_unit_at(v & 0xf).to_int()))
  }
  sb.to_string()
}

///|
#derive(Eq)
pub(all) enum Base64Mode {
  Standard
  Url
  StandardNoPad
  UrlNoPad
}

///|
pub fn str_byte(s : String, i : Int) -> Byte {
  bytes_of_str(s)[i]
}

///|
pub trait BloodStr {
  blood_to_string(Self) -> String
}

///|
pub impl BloodStr for String with blood_to_string(self) {
  self
}

///|
pub impl BloodStr for StringView with blood_to_string(self) {
  self.to_owned()
}

///|
pub fn[S : BloodStr, T : BloodNum] str_is_char_boundary(s : S, idx : T) -> Bool {
  let bs = bytes_of_str(s.blood_to_string())
  let i = idx.blood_to_i32()
  if i == 0 || i == bs.length() {
    true
  } else if i < 0 || i > bs.length() {
    false
  } else {
    (bs[i].to_int() & 0xc0) != 0x80
  }
}

///|
pub fn[S : BloodStr, T : BloodNum] str_floor_char_boundary(
  s : S,
  idx : T,
) -> UInt64 {
  let bs = bytes_of_str(s.blood_to_string())
  let mut i = idx.blood_to_i32()
  if i >= bs.length() {
    return bs.length().to_uint64()
  }
  if i <= 0 {
    return 0UL
  }
  while i > 0 && (bs[i].to_int() & 0xc0) == 0x80 {
    i = i - 1
  }
  i.to_uint64()
}

///|
pub fn[K : Hash + Eq, V] map_shift_remove(m : Map[K, V], k : K) -> V? {
  let v = m.get(k)
  m.remove(k)
  v
}

///|
pub fn[K : Hash + Eq, V : BloodClone] map_get_cloned(
  m : Map[K, V],
  k : K,
) -> V? {
  match m.get(k) {
    Some(v) => Some(v.blood_clone())
    None => None
  }
}

///|
pub fn[K : Hash + Eq, V] map_push_entry(
  m : Map[K, Array[V]],
  k : K,
  v : V,
) -> Unit {
  match m.get(k) {
    Some(arr) => arr.push(v)
    None => m.set(k, [v])
  }
}

///|
fn utf8_decode_cps(bs : Array[Byte]) -> Array[(Int, Int)] {
  let out : Array[(Int, Int)] = []
  let n = bs.length().to_uint64()
  let mut i = 0UL
  while i < n {
    let start = i.to_int()
    try {
      let dec = bytes_decode_utf8_at(bs, i)
      out.push((start, dec.c.reinterpret_as_int()))
      i = i + dec.len
    } catch {
      _ => {
        out.push((start, 0xfffd))
        i = i + 1UL
      }
    }
  }
  out
}

///|
fn is_grapheme_extend(cp : Int) -> Bool {
  (cp >= 0x0300 && cp <= 0x036f) ||
  (cp >= 0x1ab0 && cp <= 0x1aff) ||
  (cp >= 0x1dc0 && cp <= 0x1dff) ||
  (cp >= 0x20d0 && cp <= 0x20ff) ||
  (cp >= 0xfe00 && cp <= 0xfe0f) ||
  (cp >= 0xfe20 && cp <= 0xfe2f) ||
  (cp >= 0x1f3fb && cp <= 0x1f3ff) ||
  (cp >= 0xe0100 && cp <= 0xe01ef) ||
  cp == 0x200c ||
  cp == 0x200d
}

///|
fn is_seg_ws(cp : Int) -> Bool {
  cp == 0x20 ||
  cp == 0x09 ||
  cp == 0x0a ||
  cp == 0x0d ||
  cp == 0x0c ||
  cp == 0x0b ||
  cp == 0x00a0 ||
  (cp >= 0x2000 && cp <= 0x200a) ||
  cp == 0x202f ||
  cp == 0x3000
}

///|
fn is_sentence_term(cp : Int) -> Bool {
  cp == 0x2e ||
  cp == 0x21 ||
  cp == 0x3f ||
  cp == 0x3002 ||
  cp == 0xff01 ||
  cp == 0xff1f
}

///|
fn is_sentence_close(cp : Int) -> Bool {
  cp == 0x22 ||
  cp == 0x27 ||
  cp == 0x29 ||
  cp == 0x5d ||
  cp == 0x7d ||
  cp == 0x2019 ||
  cp == 0x201d ||
  cp == 0x00bb
}

///|
pub fn[S : BloodStr] fonts_intl_word_breaks(s : S) -> Array[UInt64] {
  let bs = bytes_of_str(s.blood_to_string())
  let n = bs.length()
  if n == 0 {
    return [0UL]
  }
  let cps = utf8_decode_cps(bs)
  let m = cps.length()
  let out : Array[UInt64] = [0UL]
  let mut i = 0
  while i < m {
    let cp = cps[i].1
    if unorm_is_letter_or_number(cp) {
      i = i + 1
      while i < m {
        let c = cps[i].1
        if unorm_is_letter_or_number(c) || is_grapheme_extend(c) {
          i = i + 1
        } else if (c == 0x27 || c == 0x2019) &&
          i + 1 < m &&
          unorm_is_letter_or_number(cps[i + 1].1) {
          i = i + 1
        } else {
          break
        }
      }
    } else if is_seg_ws(cp) {
      i = i + 1
      while i < m && is_seg_ws(cps[i].1) {
        i = i + 1
      }
    } else {
      i = i + 1
      while i < m && is_grapheme_extend(cps[i].1) {
        i = i + 1
      }
    }
    if i < m {
      out.push(cps[i].0.to_uint64())
    }
  }
  out.push(n.to_uint64())
  out
}

///|
pub fn[S : BloodStr] fonts_sentence_breaks(s : S) -> Array[UInt64] {
  let bs = bytes_of_str(s.blood_to_string())
  let n = bs.length()
  if n == 0 {
    return [0UL]
  }
  let cps = utf8_decode_cps(bs)
  let m = cps.length()
  let out : Array[UInt64] = [0UL]
  let mut i = 0
  while i < m {
    if is_sentence_term(cps[i].1) {
      i = i + 1
      while i < m && (is_sentence_term(cps[i].1) || is_sentence_close(cps[i].1)) {
        i = i + 1
      }
      while i < m && is_seg_ws(cps[i].1) {
        i = i + 1
      }
      if i < m {
        out.push(cps[i].0.to_uint64())
      }
    } else {
      i = i + 1
    }
  }
  out.push(n.to_uint64())
  out
}

///|
pub fn[S : BloodStr] fonts_grapheme_breaks(s : S) -> Array[UInt64] {
  let bs = bytes_of_str(s.blood_to_string())
  let n = bs.length()
  if n == 0 {
    return [0UL]
  }
  let cps = utf8_decode_cps(bs)
  let m = cps.length()
  let out : Array[UInt64] = [0UL]
  let mut ri_odd = false
  for i = 0; i < m; i = i + 1 {
    let cp = cps[i].1
    let is_ri = cp >= 0x1f1e6 && cp <= 0x1f1ff
    if i > 0 {
      let prev = cps[i - 1].1
      let join = (prev == 0x0d && cp == 0x0a) ||
        prev == 0x200d ||
        is_grapheme_extend(cp) ||
        (is_ri && ri_odd)
      if !join {
        out.push(cps[i].0.to_uint64())
      }
    }
    if is_ri {
      ri_odd = !ri_odd
    } else {
      ri_odd = false
    }
  }
  out.push(n.to_uint64())
  out
}

///|
fn bytes_find_sub(hay : Array[Byte], needle : Array[Byte], from : Int) -> Int? {
  let hlen = hay.length()
  let nlen = needle.length()
  if from < 0 || from > hlen {
    return None
  }
  if nlen == 0 {
    return Some(from)
  }
  if nlen > hlen - from {
    return None
  }
  let limit = hlen - nlen
  for i = from; i <= limit; i = i + 1 {
    let mut ok = true
    for j = 0; j < nlen; j = j + 1 {
      if hay[i + j] != needle[j] {
        ok = false
        break
      }
    }
    if ok {
      return Some(i)
    }
  }
  None
}

///|
fn bytes_rfind_sub(hay : Array[Byte], needle : Array[Byte]) -> Int? {
  let hlen = hay.length()
  let nlen = needle.length()
  if nlen == 0 {
    return Some(hlen)
  }
  if nlen > hlen {
    return None
  }
  let mut i = hlen - nlen
  while i >= 0 {
    let mut ok = true
    for j = 0; j < nlen; j = j + 1 {
      if hay[i + j] != needle[j] {
        ok = false
        break
      }
    }
    if ok {
      return Some(i)
    }
    i = i - 1
  }
  None
}

///|
pub fn[S : BloodStr, P : BloodStr] str_rfind(s : S, pat : P) -> UInt64? {
  match
    bytes_rfind_sub(
      bytes_of_str(s.blood_to_string()),
      bytes_of_str(pat.blood_to_string()),
    ) {
    Some(i) => Some(i.to_uint64())
    None => None
  }
}

///|
pub fn[S : BloodStr] str_find(s : S, pat : String) -> UInt64? {
  match
    bytes_find_sub(bytes_of_str(s.blood_to_string()), bytes_of_str(pat), 0) {
    Some(i) => Some(i.to_uint64())
    None => None
  }
}

///|
pub fn[S : BloodStr, T : BloodNum] str_find_from(
  s : S,
  pat : String,
  from : T,
) -> UInt64? {
  match
    bytes_find_sub(
      bytes_of_str(s.blood_to_string()),
      bytes_of_str(pat),
      from.blood_to_i32(),
    ) {
    Some(i) => Some(i.to_uint64())
    None => None
  }
}

///|
pub fn[S : BloodStr] str_split(s : S, sep : String) -> Array[String] {
  let out : Array[String] = []
  for part in s.blood_to_string().split(sep) {
    out.push(part.to_owned())
  }
  out
}

///|
pub fn[S : BloodStr] str_trim(s : S) -> String {
  s.blood_to_string().trim().to_owned()
}

///|
pub fn[S : BloodStr] str_trim_start(s : S) -> String {
  s.blood_to_string().trim_start().to_owned()
}

///|
pub fn[S : BloodStr] str_trim_end(s : S) -> String {
  s.blood_to_string().trim_end().to_owned()
}

///|
pub fn[S : BloodStr] str_strip_prefix(s : S, pat : String) -> String? {
  match s.blood_to_string().strip_prefix(pat) {
    Some(v) => Some(v.to_owned())
    None => None
  }
}

///|
pub fn[S : BloodStr] str_strip_suffix(s : S, pat : String) -> String? {
  match s.blood_to_string().strip_suffix(pat) {
    Some(v) => Some(v.to_owned())
    None => None
  }
}

///|
pub trait BloodSaturatingSub {
  blood_saturating_sub(Self, Self) -> Self
}

///|
pub impl BloodSaturatingSub for UInt64 with blood_saturating_sub(self, other) {
  if self > other {
    self - other
  } else {
    0UL
  }
}

///|
pub impl BloodSaturatingSub for UInt with blood_saturating_sub(self, other) {
  if self > other {
    self - other
  } else {
    0U
  }
}

///|
pub impl BloodSaturatingSub for Int with blood_saturating_sub(self, other) {
  if self > other {
    self - other
  } else {
    0
  }
}

///|
pub fn[T : BloodSaturatingSub] saturating_sub(a : T, b : T) -> T {
  a.blood_saturating_sub(b)
}

///|
pub trait BloodSaturatingAdd {
  blood_saturating_add(Self, Self) -> Self
}

///|
pub impl BloodSaturatingAdd for UInt64 with blood_saturating_add(self, other) {
  let max = 0xffff_ffff_ffff_ffffUL
  if other > max - self {
    max
  } else {
    self + other
  }
}

///|
pub impl BloodSaturatingAdd for UInt with blood_saturating_add(self, other) {
  let max = 0xffff_ffffU
  if other > max - self {
    max
  } else {
    self + other
  }
}

///|
pub impl BloodSaturatingAdd for Int with blood_saturating_add(self, other) {
  let s = self.to_int64() + other.to_int64()
  if s > 2147483647L {
    2147483647
  } else if s < -2147483648L {
    -2147483648
  } else {
    s.to_int()
  }
}

///|
pub fn[T : BloodSaturatingAdd] saturating_add(a : T, b : T) -> T {
  a.blood_saturating_add(b)
}

///|
pub fn[T, I : BloodNum] array_swap_remove(arr : Array[T], idx : I) -> T {
  let i = idx.blood_to_i32()
  let last = arr.length() - 1
  let removed = arr[i]
  if i != last {
    arr[i] = arr[last]
  }
  ignore(arr.pop())
  removed
}

///|
pub fn str_lines(s : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  let chars = s.to_array()
  let n = chars.length()
  let mut i = 0
  while i < n {
    if chars[i] == '\n' {
      out.push(buf.to_string())
      buf.reset()
      i = i + 1
    } else if chars[i] == '\r' {
      out.push(buf.to_string())
      buf.reset()
      if i + 1 < n && chars[i + 1] == '\n' {
        i = i + 2
      } else {
        i = i + 1
      }
    } else {
      buf.write_char(chars[i])
      i = i + 1
    }
  }
  let tail = buf.to_string()
  if tail.length() > 0 || out.length() == 0 {
    out.push(tail)
  }
  out
}

///|
pub fn[B : ByteSink, C : BloodNum] bytes_push_scalar(dst : B, cp_val : C) -> Unit {
  let cp = cp_val.blood_to_i32()
  let bs : Array[Byte] = []
  if cp <= 0x7f {
    bs.push(cp.to_byte())
  } else if cp <= 0x7ff {
    bs.push((0xc0 | (cp >> 6)).to_byte())
    bs.push((0x80 | (cp & 0x3f)).to_byte())
  } else if cp <= 0xffff {
    bs.push((0xe0 | (cp >> 12)).to_byte())
    bs.push((0x80 | ((cp >> 6) & 0x3f)).to_byte())
    bs.push((0x80 | (cp & 0x3f)).to_byte())
  } else {
    bs.push((0xf0 | (cp >> 18)).to_byte())
    bs.push((0x80 | ((cp >> 12) & 0x3f)).to_byte())
    bs.push((0x80 | ((cp >> 6) & 0x3f)).to_byte())
    bs.push((0x80 | (cp & 0x3f)).to_byte())
  }
  dst.blood_push_bytes(bs)
}

///|
pub trait BloodClone {
  blood_clone(Self) -> Self
}

///|
pub impl BloodClone for String with blood_clone(self) {
  self
}

///|
pub impl BloodClone for StringView with blood_clone(self) {
  self
}

///|
pub impl BloodClone for BigInt with blood_clone(self) {
  self
}

///|
pub impl BloodClone for BytesBuf with blood_clone(self) {
  { buf: self.buf.copy() }
}

///|
pub impl[T] BloodClone for Array[T] with blood_clone(self) {
  self.copy()
}

///|
pub impl[T] BloodClone for FixedArray[T] with blood_clone(self) {
  self.copy()
}

///|
pub impl[K, V] BloodClone for Map[K, V] with blood_clone(self) {
  self.copy()
}

///|
pub impl[T] BloodClone for Set[T] with blood_clone(self) {
  self.copy()
}

///|
pub impl[T] BloodClone for T? with blood_clone(self) {
  self
}

///|
pub impl[A, B] BloodClone for (A, B) with blood_clone(self) {
  self
}

///|
pub impl[A, B, C] BloodClone for (A, B, C) with blood_clone(self) {
  self
}

///|
pub fn[T] array_drain_with(arr : Array[T], f : (T) -> Unit) -> Unit {
  let items = arr.copy()
  arr.clear()
  for x in items {
    f(x)
  }
}

///|
pub fn[T : BloodClone] blood_clone(x : T) -> T {
  x.blood_clone()
}

///|
pub fn[T : ToByteArray] text_from_utf8_lossy(b : T) -> String {
  let bs = b.to_byte_array()
  let buf : BytesBuf = { buf: bs }
  buf.to_str()
}

///|
pub fn[T : ToByteArray] text_from_utf8_slice(
  b : T,
) -> String raise Malformed {
  let bs = b.to_byte_array()
  let n = bs.length().to_uint64()
  let mut i = 0UL
  while i < n {
    i = i + bytes_utf8_step(bs, i)
  }
  let buf : BytesBuf = { buf: bs }
  buf.to_str()
}

///|
pub fn text_decimal_len(n : UInt64) -> UInt64 {
  if n < 10UL {
    1UL
  } else if n < 100UL {
    2UL
  } else if n < 1000UL {
    3UL
  } else if n < 10000UL {
    4UL
  } else {
    let mut x = n
    let mut d = 0UL
    while x > 0UL {
      x = x / 10UL
      d = d + 1UL
    }
    d
  }
}

///|
pub fn bytes_eq(a : Array[Byte], b : Bytes) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i = 0; i < a.length(); i = i + 1 {
    if a[i] != b[i] {
      return false
    }
  }
  true
}

///|
pub(all) struct Utf8Decoded {
  c : UInt
  len : UInt64
}

///|
pub fn bytes_utf8_step(b : Array[Byte], i : UInt64) -> UInt64 raise Malformed {
  let idx = i.to_int()
  let n = b.length()
  if idx < 0 || idx >= n {
    raise Malformed(at=i)
  }
  let b0 = b[idx].to_int()
  if b0 < 0x80 {
    return 1UL
  }
  if b0 >= 0xc2 && b0 <= 0xdf {
    if idx + 1 >= n {
      raise Malformed(at=n.to_uint64())
    }
    let b1 = b[idx + 1].to_int()
    if (b1 & 0xc0) != 0x80 {
      raise Malformed(at=(idx + 1).to_uint64())
    }
    return 2UL
  }
  if b0 >= 0xe0 && b0 <= 0xef {
    if idx + 1 >= n {
      raise Malformed(at=n.to_uint64())
    }
    let b1 = b[idx + 1].to_int()
    if (b1 & 0xc0) != 0x80 ||
      (b0 == 0xe0 && b1 < 0xa0) ||
      (b0 == 0xed && b1 >= 0xa0) {
      raise Malformed(at=(idx + 1).to_uint64())
    }
    if idx + 2 >= n {
      raise Malformed(at=n.to_uint64())
    }
    let b2 = b[idx + 2].to_int()
    if (b2 & 0xc0) != 0x80 {
      raise Malformed(at=(idx + 2).to_uint64())
    }
    return 3UL
  }
  if b0 >= 0xf0 && b0 <= 0xf4 {
    if idx + 1 >= n {
      raise Malformed(at=n.to_uint64())
    }
    let b1 = b[idx + 1].to_int()
    if (b1 & 0xc0) != 0x80 ||
      (b0 == 0xf0 && b1 < 0x90) ||
      (b0 == 0xf4 && b1 >= 0x90) {
      raise Malformed(at=(idx + 1).to_uint64())
    }
    if idx + 2 >= n {
      raise Malformed(at=n.to_uint64())
    }
    let b2 = b[idx + 2].to_int()
    if (b2 & 0xc0) != 0x80 {
      raise Malformed(at=(idx + 2).to_uint64())
    }
    if idx + 3 >= n {
      raise Malformed(at=n.to_uint64())
    }
    let b3 = b[idx + 3].to_int()
    if (b3 & 0xc0) != 0x80 {
      raise Malformed(at=(idx + 3).to_uint64())
    }
    return 4UL
  }
  raise Malformed(at=i)
}

///|
pub fn bytes_decode_utf8_at(
  b : Array[Byte],
  i : UInt64,
) -> Utf8Decoded raise Malformed {
  let step = bytes_utf8_step(b, i)
  let idx = i.to_int()
  let b0 = b[idx].to_int()
  let cp = if step == 1UL {
    b0
  } else if step == 2UL {
    ((b0 & 0x1f) << 6) | (b[idx + 1].to_int() & 0x3f)
  } else if step == 3UL {
    ((b0 & 0x0f) << 12) |
    ((b[idx + 1].to_int() & 0x3f) << 6) |
    (b[idx + 2].to_int() & 0x3f)
  } else {
    ((b0 & 0x07) << 18) |
    ((b[idx + 1].to_int() & 0x3f) << 12) |
    ((b[idx + 2].to_int() & 0x3f) << 6) |
    (b[idx + 3].to_int() & 0x3f)
  }
  { c: cp.reinterpret_as_uint(), len: step }
}

///|
pub fn[B : ToByteArray, T : BloodNum] bytes_load_u16_le(
  buf : B,
  offset : T,
) -> UInt16 {
  let bs = buf.to_byte_array()
  let off = offset.blood_to_i32()
  let b0 = bs[off].to_int()
  let b1 = bs[off + 1].to_int()
  (b0 | (b1 << 8)).to_uint16()
}

///|
pub fn[B : ToByteArray, T : BloodNum] bytes_load_u32_le(
  buf : B,
  offset : T,
) -> UInt {
  let bs = buf.to_byte_array()
  let off = offset.blood_to_i32()
  let b0 = bs[off].to_uint()
  let b1 = bs[off + 1].to_uint()
  let b2 = bs[off + 2].to_uint()
  let b3 = bs[off + 3].to_uint()
  b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
}

///|
pub fn[B : ToByteArray, T : BloodNum] bytes_load_u64_le(
  buf : B,
  offset : T,
) -> UInt64 {
  let bs = buf.to_byte_array()
  let off = offset.blood_to_i32()
  let n = bs.length()
  let mut acc = 0UL
  for i = 0; i < 8; i = i + 1 {
    if off + i >= 0 && off + i < n {
      acc = acc | (bs[off + i].to_uint64() << (i * 8))
    }
  }
  acc
}

///|
pub fn bytes_store_u32_le(buf : Array[Byte], offset : Int, val : UInt) -> Unit {
  buf[offset] = (val & 0xffU).to_byte()
  buf[offset + 1] = ((val >> 8) & 0xffU).to_byte()
  buf[offset + 2] = ((val >> 16) & 0xffU).to_byte()
  buf[offset + 3] = ((val >> 24) & 0xffU).to_byte()
}

///|
pub fn bytes_find_byte(buf : Array[Byte], target : Byte) -> Int? {
  for i = 0; i < buf.length(); i = i + 1 {
    if buf[i] == target {
      return Some(i)
    }
  }
  None
}

///|
pub fn bytes_rfind_byte(buf : Array[Byte], target : Byte) -> Int? {
  let mut i = buf.length() - 1
  while i >= 0 {
    if buf[i] == target {
      return Some(i)
    }
    i = i - 1
  }
  None
}

///|
pub fn bytes_starts_with(buf : Array[Byte], prefix : Array[Byte]) -> Bool {
  if prefix.length() > buf.length() {
    return false
  }
  for i = 0; i < prefix.length(); i = i + 1 {
    if buf[i] != prefix[i] {
      return false
    }
  }
  true
}

///|
pub fn[A : ToByteArray, B : ToByteArray] bytes_starts_with_any(
  buf : A,
  prefix : B,
) -> Bool {
  bytes_starts_with(buf.to_byte_array(), prefix.to_byte_array())
}

///|
pub fn[T : BloodNum] text_repeat_num(s : String, count : T) -> String {
  text_repeat(s, count.blood_to_i32())
}

///|
pub fn[T : BloodNum] text_decode_char(s : String, i : T) -> Utf8Decoded {
  let bs = bytes_of_str(s)
  try {
    bytes_decode_utf8_at(bs, i.blood_to_u64())
  } catch {
    _ => { c: 0xFFFDU, len: 1UL }
  }
}

///|
let perf_clock_ns : Ref[UInt64] = Ref(1_000_000_000UL)

///|
let perf_clock_provider : Ref[(() -> UInt64)?] = Ref(None)

///|
pub fn perf_set_clock(provider : (() -> UInt64)?) -> Unit {
  perf_clock_provider.val = provider
}

///|
pub fn perf_get_clock() -> (() -> UInt64)? {
  perf_clock_provider.val
}

///|
pub fn perf_now_ns() -> UInt64 {
  match perf_clock_provider.val {
    Some(clock) => clock()
    None => {
      perf_clock_ns.val = perf_clock_ns.val + 100_000UL
      perf_clock_ns.val
    }
  }
}

///|
pub fn perf_rss_bytes() -> UInt64 {
  67_108_864UL
}

///|
pub fn perf_heap_bytes() -> UInt64 {
  67_108_864UL
}

///|
pub fn slice_sort_u64(arr : Array[UInt64]) -> Unit {
  arr.sort()
}

///|
pub fn[T, A : BloodNum, B : BloodNum, C : BloodNum] buf_copy_within(
  arr : Array[T],
  dst : A,
  src : B,
  count : C,
) -> Unit {
  let d = dst.blood_to_i32()
  let s = src.blood_to_i32()
  let n = count.blood_to_i32()
  if n <= 0 || d == s {
    return
  }
  let tmp : Array[T] = Array(capacity=n)
  for i = 0; i < n; i = i + 1 {
    tmp.push(arr[s + i])
  }
  for i = 0; i < n; i = i + 1 {
    let idx = d + i
    if idx < arr.length() {
      arr[idx] = tmp[i]
    } else {
      while arr.length() < idx {
        arr.push(tmp[i])
      }
      arr.push(tmp[i])
    }
  }
}

///|
pub fn[T, A : BloodNum, B : BloodNum, C : BloodNum] buf_copy_from_slice(
  dst : Array[T],
  dst_off : A,
  src : Array[T],
  src_off : B,
  count : C,
) -> Unit {
  let d = dst_off.blood_to_i32()
  let s = src_off.blood_to_i32()
  let n = count.blood_to_i32()
  for i = 0; i < n; i = i + 1 {
    let idx = d + i
    if idx < dst.length() {
      dst[idx] = src[s + i]
    } else if idx == dst.length() {
      dst.push(src[s + i])
    } else {
      while dst.length() < idx {
        dst.push(src[s + i])
      }
      dst.push(src[s + i])
    }
  }
}

///|
fn url_is_scheme_start(c : Char) -> Bool {
  (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
}

///|
fn url_is_scheme_char(c : Char) -> Bool {
  url_is_scheme_start(c) || (c >= '0' && c <= '9') || c == '+' || c == '-' || c == '.'
}

///|
fn url_scheme_len(s : String) -> Int {
  let chars = s.to_array()
  let n = chars.length()
  if n == 0 || !url_is_scheme_start(chars[0]) {
    return -1
  }
  for i = 1; i < n; i = i + 1 {
    let c = chars[i]
    if c == ':' {
      return i
    }
    if !url_is_scheme_char(c) {
      return -1
    }
  }
  -1
}

///|
fn url_is_special_scheme(scheme : String) -> Bool {
  scheme == "http" ||
  scheme == "https" ||
  scheme == "ws" ||
  scheme == "wss" ||
  scheme == "ftp" ||
  scheme == "file"
}

///|
fn url_split_qf(s : String) -> (String, String, String) {
  let (before_frag, frag) = match str_find(s, "#") {
    Some(hi) => (slice(s, 0, hi.to_int()), slice_from(s, hi.to_int()))
    None => (s, "")
  }
  let (main, query) = match str_find(before_frag, "?") {
    Some(qi) =>
      (slice(before_frag, 0, qi.to_int()), slice_from(before_frag, qi.to_int()))
    None => (before_frag, "")
  }
  (main, query, frag)
}

///|
fn url_remove_dot_segments(path : String) -> String {
  if path.length() == 0 {
    return ""
  }
  let leading_slash = path.has_prefix("/")
  let trailing_slash = path.has_suffix("/") ||
    path.has_suffix("/.") ||
    path.has_suffix("/..") ||
    path == "." ||
    path == ".."
  let parts = str_split(path, "/")
  let segs : Array[String] = []
  let plen = parts.length()
  for i = 0; i < plen; i = i + 1 {
    let seg = parts[i]
    if seg == "" && (i == 0 || i == plen - 1) {
      continue
    }
    if seg == "." {
      continue
    }
    if seg == ".." {
      if segs.length() > 0 {
        ignore(segs.pop())
      }
    } else {
      segs.push(seg)
    }
  }
  let sb = StringBuilder()
  if leading_slash {
    sb.write_char('/')
  }
  for i = 0; i < segs.length(); i = i + 1 {
    if i > 0 {
      sb.write_char('/')
    }
    sb.write_string(segs[i])
  }
  if trailing_slash && (segs.length() > 0 || !leading_slash) {
    sb.write_char('/')
  }
  sb.to_string()
}

///|
fn url_extract_host(authority : String) -> String {
  let hostport = match str_rfind(authority, "@") {
    Some(at) => slice_from(authority, at.to_int() + 1)
    None => authority
  }
  if hostport.has_prefix("[") {
    match str_find(hostport, "]") {
      Some(rb) => text_ascii_lower(slice(hostport, 0, rb.to_int() + 1))
      None => text_ascii_lower(hostport)
    }
  } else {
    match str_find(hostport, ":") {
      Some(ci) => text_ascii_lower(slice(hostport, 0, ci.to_int()))
      None => text_ascii_lower(hostport)
    }
  }
}

///|
pub fn url_resolve(base : String, rel : String) -> ParsedUrl raise Malformed {
  let r = str_trim(rel)
  if r.length() == 0 {
    return url_parse(base)
  }
  if url_scheme_len(r) > 0 {
    return url_parse(r)
  }
  let b = url_parse(base)
  if r.has_prefix("//") {
    return url_parse(b.scheme + ":" + r)
  }
  let prefix = b.scheme + "://"
  let has_authority = b.text.has_prefix(prefix)
  let origin = if has_authority {
    let after = slice_from(b.text, prefix.length())
    let mut end_idx = bytes_of_str(after).length()
    match str_find(after, "/") {
      Some(i) => if i.to_int() < end_idx { end_idx = i.to_int() }
      None => ()
    }
    match str_find(after, "?") {
      Some(i) => if i.to_int() < end_idx { end_idx = i.to_int() }
      None => ()
    }
    match str_find(after, "#") {
      Some(i) => if i.to_int() < end_idx { end_idx = i.to_int() }
      None => ()
    }
    prefix + slice(after, 0, end_idx)
  } else {
    b.scheme + ":"
  }
  if r.has_prefix("#") {
    let base_no_frag = match str_find(b.text, "#") {
      Some(hi) => slice(b.text, 0, hi.to_int())
      None => b.text
    }
    let text = base_no_frag + r
    return { scheme: b.scheme, host: b.host, path: b.path, raw: text, text }
  }
  if r.has_prefix("?") {
    let base_no_frag = match str_find(b.text, "#") {
      Some(hi) => slice(b.text, 0, hi.to_int())
      None => b.text
    }
    let base_no_qf = match str_find(base_no_frag, "?") {
      Some(qi) => slice(base_no_frag, 0, qi.to_int())
      None => base_no_frag
    }
    let text = base_no_qf + r
    return { scheme: b.scheme, host: b.host, path: b.path, raw: text, text }
  }
  let (r_path, r_query, r_frag) = url_split_qf(r)
  let norm_path = if r_path.has_prefix("/") {
    url_remove_dot_segments(r_path)
  } else {
    let base_dir = match str_rfind(b.path, "/") {
      Some(idx) => slice(b.path, 0, idx.to_int() + 1)
      None => if has_authority { "/" } else { "" }
    }
    url_remove_dot_segments(base_dir + r_path)
  }
  let text = origin + norm_path + r_query + r_frag
  { scheme: b.scheme, host: b.host, path: norm_path, raw: text, text }
}

///|
let vfs_files : Map[String, String] = Map([])

///|
fn fs_normalize_path(path : String) -> String {
  let mut p = path
  while p.has_prefix("./") {
    p = slice_from(p, 2)
  }
  p
}

///|
pub fn fs_register_text(path : String, content : String) -> Unit {
  vfs_files[fs_normalize_path(path)] = content
}

///|
pub fn fs_clear_registered() -> Unit {
  vfs_files.clear()
}

///|
pub fn fs_read_text(path : String) -> String raise {
  if path.length() == 0 {
    raise Malformed(at=0UL)
  }
  match vfs_files.get(fs_normalize_path(path)) {
    Some(content) => content
    None => raise NotFound
  }
}

///|
pub fn[B : ToByteArray, T : BloodNum] bytes_find_byte_range(
  buf : B,
  start : T,
  end_idx : T,
  target : Byte,
) -> UInt64 {
  let bs = buf.to_byte_array()
  let s = start.blood_to_i32()
  let end = end_idx.blood_to_i32()
  let hi = if end > bs.length() { bs.length() } else { end }
  let lo = if s < 0 { 0 } else { s }
  for i = lo; i < hi; i = i + 1 {
    if bs[i] == target {
      return i.to_uint64()
    }
  }
  end_idx.blood_to_u64()
}

///|
pub fn[B : ByteMutBuf, T : BloodNum] bytes_store_u32_le_slice(
  buf : B,
  offset : T,
  val : UInt,
) -> Unit {
  let off = offset.blood_to_i32()
  buf.blood_set_byte(off, (val & 0xffU).to_byte())
  buf.blood_set_byte(off + 1, ((val >> 8) & 0xffU).to_byte())
  buf.blood_set_byte(off + 2, ((val >> 16) & 0xffU).to_byte())
  buf.blood_set_byte(off + 3, ((val >> 24) & 0xffU).to_byte())
}

///|
fn sha256_rotr(x : UInt, n : Int) -> UInt {
  (x >> n) | (x << (32 - n))
}

///|
let sha256_k : FixedArray[UInt] = [
  0x428a2f98U, 0x71374491U, 0xb5c0fbcfU, 0xe9b5dba5U, 0x3956c25bU, 0x59f111f1U,
  0x923f82a4U, 0xab1c5ed5U, 0xd807aa98U, 0x12835b01U, 0x243185beU, 0x550c7dc3U,
  0x72be5d74U, 0x80deb1feU, 0x9bdc06a7U, 0xc19bf174U, 0xe49b69c1U, 0xefbe4786U,
  0x0fc19dc6U, 0x240ca1ccU, 0x2de92c6fU, 0x4a7484aaU, 0x5cb0a9dcU, 0x76f988daU,
  0x983e5152U, 0xa831c66dU, 0xb00327c8U, 0xbf597fc7U, 0xc6e00bf3U, 0xd5a79147U,
  0x06ca6351U, 0x14292967U, 0x27b70a85U, 0x2e1b2138U, 0x4d2c6dfcU, 0x53380d13U,
  0x650a7354U, 0x766a0abbU, 0x81c2c92eU, 0x92722c85U, 0xa2bfe8a1U, 0xa81a664bU,
  0xc24b8b70U, 0xc76c51a3U, 0xd192e819U, 0xd6990624U, 0xf40e3585U, 0x106aa070U,
  0x19a4c116U, 0x1e376c08U, 0x2748774cU, 0x34b0bcb5U, 0x391c0cb3U, 0x4ed8aa4aU,
  0x5b9cca4fU, 0x682e6ff3U, 0x748f82eeU, 0x78a5636fU, 0x84c87814U, 0x8cc70208U,
  0x90befffaU, 0xa4506cebU, 0xbef9a3f7U, 0xc67178f2U,
]

///|
pub fn[B : ToByteArray] crypto_sha256(b : B) -> Array[Byte] {
  let msg = b.to_byte_array().copy()
  let bit_len = msg.length().to_uint64() * 8UL
  msg.push(b'\x80')
  while msg.length() % 64 != 56 {
    msg.push(b'\x00')
  }
  for i = 7; i >= 0; i = i - 1 {
    msg.push(((bit_len >> (i * 8)) & 0xffUL).to_byte())
  }
  let mut h0 = 0x6a09e667U
  let mut h1 = 0xbb67ae85U
  let mut h2 = 0x3c6ef372U
  let mut h3 = 0xa54ff53aU
  let mut h4 = 0x510e527fU
  let mut h5 = 0x9b05688cU
  let mut h6 = 0x1f83d9abU
  let mut h7 = 0x5be0cd19U
  let w : FixedArray[UInt] = FixedArray::make(64, 0U)
  let mut off = 0
  while off < msg.length() {
    for i = 0; i < 16; i = i + 1 {
      let j = off + i * 4
      w[i] = (msg[j].to_uint() << 24) |
        (msg[j + 1].to_uint() << 16) |
        (msg[j + 2].to_uint() << 8) |
        msg[j + 3].to_uint()
    }
    for i = 16; i < 64; i = i + 1 {
      let s0 = sha256_rotr(w[i - 15], 7) ^
        sha256_rotr(w[i - 15], 18) ^
        (w[i - 15] >> 3)
      let s1 = sha256_rotr(w[i - 2], 17) ^
        sha256_rotr(w[i - 2], 19) ^
        (w[i - 2] >> 10)
      w[i] = w[i - 16] + s0 + w[i - 7] + s1
    }
    let mut a = h0
    let mut bb = h1
    let mut c = h2
    let mut d = h3
    let mut e = h4
    let mut f = h5
    let mut g = h6
    let mut h = h7
    for i = 0; i < 64; i = i + 1 {
      let s1 = sha256_rotr(e, 6) ^ sha256_rotr(e, 11) ^ sha256_rotr(e, 25)
      let ch = (e & f) ^ (e.lnot() & g)
      let temp1 = h + s1 + ch + sha256_k[i] + w[i]
      let s0 = sha256_rotr(a, 2) ^ sha256_rotr(a, 13) ^ sha256_rotr(a, 22)
      let maj = (a & bb) ^ (a & c) ^ (bb & c)
      let temp2 = s0 + maj
      h = g
      g = f
      f = e
      e = d + temp1
      d = c
      c = bb
      bb = a
      a = temp1 + temp2
    }
    h0 = h0 + a
    h1 = h1 + bb
    h2 = h2 + c
    h3 = h3 + d
    h4 = h4 + e
    h5 = h5 + f
    h6 = h6 + g
    h7 = h7 + h
    off = off + 64
  }
  let hs = [h0, h1, h2, h3, h4, h5, h6, h7]
  let out : Array[Byte] = Array(capacity=32)
  for hv in hs {
    out.push(((hv >> 24) & 0xffU).to_byte())
    out.push(((hv >> 16) & 0xffU).to_byte())
    out.push(((hv >> 8) & 0xffU).to_byte())
    out.push((hv & 0xffU).to_byte())
  }
  out
}

///|
pub(all) struct ParsedUrl {
  mut scheme : String
  mut host : String
  mut path : String
  mut raw : String
  mut text : String
}

///|
pub fn url_parse(s : String) -> ParsedUrl raise Malformed {
  let trimmed = str_trim(s)
  if trimmed.length() == 0 {
    raise Malformed(at=0UL)
  }
  let colon = url_scheme_len(trimmed)
  if colon < 0 {
    raise Malformed(at=0UL)
  }
  let scheme = text_ascii_lower(slice(trimmed, 0, colon))
  let rest = slice_from(trimmed, colon + 1)
  let (main, query, frag) = url_split_qf(rest)
  if main.has_prefix("//") {
    let after = slice_from(main, 2)
    let (authority, raw_path) = match str_find(after, "/") {
      Some(si) => (slice(after, 0, si.to_int()), slice_from(after, si.to_int()))
      None =>
        (after, if url_is_special_scheme(scheme) { "/" } else { "" })
    }
    let norm_path = if raw_path.length() > 0 {
      url_remove_dot_segments(raw_path)
    } else {
      ""
    }
    let host = url_extract_host(authority)
    let text = scheme + "://" + authority + norm_path + query + frag
    { scheme, host, path: norm_path, raw: text, text }
  } else {
    let norm_path = if main.has_prefix("/") {
      url_remove_dot_segments(main)
    } else {
      main
    }
    let text = scheme + ":" + norm_path + query + frag
    { scheme, host: "", path: norm_path, raw: text, text }
  }
}

///|
pub fn mem_trim_heap() -> Unit {
  ()
}

///|
pub fn text_repeat(s : String, count : Int) -> String {
  let buf = StringBuilder()
  for i = 0; i < count; i = i + 1 {
    buf.write_string(s)
  }
  buf.to_string()
}

///|
pub fn text_join(parts : Array[String], sep : String) -> String {
  let buf = StringBuilder()
  for i = 0; i < parts.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(sep)
    }
    buf.write_string(parts[i])
  }
  buf.to_string()
}

///|
pub fn text_ascii_lower(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    if ch >= 'A' && ch <= 'Z' {
      buf.write_char(Int::unsafe_to_char(ch.to_int() + 32))
    } else {
      buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
pub fn[T : BloodNum] text_from_scalar(cp : T) -> String {
  let v = cp.blood_to_i32()
  let safe = if v >= 0 && v <= 0x10ffff && !(v >= 0xd800 && v <= 0xdfff) {
    v
  } else {
    0xfffd
  }
  let buf = StringBuilder()
  buf.write_char(Int::unsafe_to_char(safe))
  buf.to_string()
}

///|
pub fn[T : Hash + Eq] set_insert(s : Set[T], x : T) -> Bool {
  if s.contains(x) {
    false
  } else {
    s.insert(x)
    true
  }
}

///|
pub fn[T : ToByteArray] bytes_is_valid_utf8(b : T) -> Bool {
  let bs = b.to_byte_array()
  let n = bs.length().to_uint64()
  let mut i = 0UL
  try {
    while i < n {
      let step = bytes_utf8_step(bs, i)
      i = i + step
    }
    true
  } catch {
    _ => false
  }
}

///|
pub fn[T] array_append_copy(dst : Array[T], src : Array[T]) -> Unit {
  for x in src {
    dst.push(x)
  }
}

///|
pub fn[T] array_append_move(dst : Array[T], src : Array[T]) -> Unit {
  for x in src {
    dst.push(x)
  }
  src.clear()
}

///|
fn utf16_order_key(cu : Int) -> Int {
  if cu >= 0xd800 && cu <= 0xdfff {
    cu + 0x2000
  } else if cu >= 0xe000 {
    cu - 0x0800
  } else {
    cu
  }
}

///|
pub fn str_cmp_lex(a : String, b : String) -> Int {
  let la = a.length()
  let lb = b.length()
  let n = if la < lb { la } else { lb }
  for i = 0; i < n; i = i + 1 {
    let ca = a.code_unit_at(i).to_int()
    let cb = b.code_unit_at(i).to_int()
    if ca != cb {
      return utf16_order_key(ca).compare(utf16_order_key(cb))
    }
  }
  la.compare(lb)
}

///|
pub fn[A : BloodStr, B : BloodStr] str_lt(a : A, b : B) -> Bool {
  str_cmp_lex(a.blood_to_string(), b.blood_to_string()) < 0
}

///|
pub fn[A : BloodStr, B : BloodStr] str_le(a : A, b : B) -> Bool {
  str_cmp_lex(a.blood_to_string(), b.blood_to_string()) <= 0
}

///|
pub fn[A : BloodStr, B : BloodStr] str_gt(a : A, b : B) -> Bool {
  str_cmp_lex(a.blood_to_string(), b.blood_to_string()) > 0
}

///|
pub fn[A : BloodStr, B : BloodStr] str_ge(a : A, b : B) -> Bool {
  str_cmp_lex(a.blood_to_string(), b.blood_to_string()) >= 0
}

///|
pub trait BloodCmp {
  blood_cmp_int(Self, Self) -> Int
}

///|
pub impl BloodCmp for String with blood_cmp_int(self, other) {
  str_cmp_lex(self, other)
}

///|
pub impl BloodCmp for StringView with blood_cmp_int(self, other) {
  str_cmp_lex(self.to_owned(), other.to_owned())
}

///|
pub impl BloodCmp for Int with blood_cmp_int(self, other) {
  self.compare(other)
}

///|
pub impl BloodCmp for Int64 with blood_cmp_int(self, other) {
  self.compare(other)
}

///|
pub impl BloodCmp for UInt with blood_cmp_int(self, other) {
  self.compare(other)
}

///|
pub impl BloodCmp for UInt64 with blood_cmp_int(self, other) {
  self.compare(other)
}

///|
pub impl BloodCmp for UInt16 with blood_cmp_int(self, other) {
  self.compare(other)
}

///|
pub impl BloodCmp for Byte with blood_cmp_int(self, other) {
  self.compare(other)
}

///|
pub impl BloodCmp for Double with blood_cmp_int(self, other) {
  self.compare(other)
}

///|
pub impl BloodCmp for Float with blood_cmp_int(self, other) {
  self.compare(other)
}

///|
pub impl BloodCmp for Bool with blood_cmp_int(self, other) {
  self.compare(other)
}

///|
pub impl BloodCmp for Char with blood_cmp_int(self, other) {
  self.compare(other)
}

///|
pub impl BloodCmp for BigInt with blood_cmp_int(self, other) {
  self.compare(other)
}

///|
pub impl BloodCmp for Array[Byte] with blood_cmp_int(self, other) {
  let n = if self.length() < other.length() {
    self.length()
  } else {
    other.length()
  }
  for i = 0; i < n; i = i + 1 {
    let c = self[i].compare(other[i])
    if c != 0 {
      return c
    }
  }
  self.length().compare(other.length())
}

///|
pub impl BloodCmp for Bytes with blood_cmp_int(self, other) {
  let n = if self.length() < other.length() {
    self.length()
  } else {
    other.length()
  }
  for i = 0; i < n; i = i + 1 {
    let c = self[i].compare(other[i])
    if c != 0 {
      return c
    }
  }
  self.length().compare(other.length())
}

///|
pub impl[A : BloodCmp, B : BloodCmp] BloodCmp for (A, B) with blood_cmp_int(
  self,
  other,
) {
  let c0 = self.0.blood_cmp_int(other.0)
  if c0 != 0 {
    c0
  } else {
    self.1.blood_cmp_int(other.1)
  }
}

///|
pub fn[T : BloodCmp] blood_cmp(a : T, b : T) -> Ordering {
  let c = a.blood_cmp_int(b)
  if c < 0 {
    Ordering::Less
  } else if c > 0 {
    Ordering::Greater
  } else {
    Ordering::Equal
  }
}

///|
pub fn[T : BloodCmp] array_sort(arr : Array[T]) -> Unit {
  arr.sort_by(fn(a, b) { a.blood_cmp_int(b) })
}

///|
pub fn[T] array_sort_by(arr : Array[T], cmp : (T, T) -> Ordering) -> Unit {
  arr.sort_by(fn(a, b) {
    match cmp(a, b) {
      Ordering::Less => -1
      Ordering::Equal => 0
      Ordering::Greater => 1
    }
  })
}

///|
pub fn[T] array_partition_point(arr : Array[T], pred : (T) -> Bool) -> UInt64 {
  let mut lo = 0
  let mut hi = arr.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if pred(arr[mid]) {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo.to_uint64()
}
