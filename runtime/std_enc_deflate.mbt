///|
/// Pure MoonBit Base64 encoder/decoder and RFC 1951 raw DEFLATE decompressor
/// for Blood `std.enc.base64_*` and `std.compress.deflate.inflate_raw`.

///|
fn b64_alphabet(mode : Base64Mode) -> String {
  match mode {
    Standard | StandardNoPad =>
      "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    Url | UrlNoPad =>
      "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
  }
}

///|
fn b64_has_pad(mode : Base64Mode) -> Bool {
  match mode {
    Standard | Url => true
    StandardNoPad | UrlNoPad => false
  }
}

///|
pub fn[B : ToByteArray] enc_base64_str(b : B, mode : Base64Mode) -> String {
  let bs = b.to_byte_array()
  let n = bs.length()
  let alpha = b64_alphabet(mode)
  let pad = b64_has_pad(mode)
  let sb = StringBuilder()
  let mut i = 0
  while i + 3 <= n {
    let v = (bs[i].to_int() << 16) |
      (bs[i + 1].to_int() << 8) |
      bs[i + 2].to_int()
    sb.write_char(Int::unsafe_to_char(alpha.code_unit_at((v >> 18) & 63).to_int()))
    sb.write_char(Int::unsafe_to_char(alpha.code_unit_at((v >> 12) & 63).to_int()))
    sb.write_char(Int::unsafe_to_char(alpha.code_unit_at((v >> 6) & 63).to_int()))
    sb.write_char(Int::unsafe_to_char(alpha.code_unit_at(v & 63).to_int()))
    i = i + 3
  }
  let rem = n - i
  if rem == 1 {
    let v = bs[i].to_int() << 16
    sb.write_char(Int::unsafe_to_char(alpha.code_unit_at((v >> 18) & 63).to_int()))
    sb.write_char(Int::unsafe_to_char(alpha.code_unit_at((v >> 12) & 63).to_int()))
    if pad {
      sb.write_string("==")
    }
  } else if rem == 2 {
    let v = (bs[i].to_int() << 16) | (bs[i + 1].to_int() << 8)
    sb.write_char(Int::unsafe_to_char(alpha.code_unit_at((v >> 18) & 63).to_int()))
    sb.write_char(Int::unsafe_to_char(alpha.code_unit_at((v >> 12) & 63).to_int()))
    sb.write_char(Int::unsafe_to_char(alpha.code_unit_at((v >> 6) & 63).to_int()))
    if pad {
      sb.write_char('=')
    }
  }
  sb.to_string()
}

///|
fn b64_val(c : Int, is_url : Bool) -> Int {
  if c >= 0x41 && c <= 0x5a {
    c - 0x41
  } else if c >= 0x61 && c <= 0x7a {
    c - 0x61 + 26
  } else if c >= 0x30 && c <= 0x39 {
    c - 0x30 + 52
  } else if !is_url && c == 0x2b {
    62
  } else if !is_url && c == 0x2f {
    63
  } else if is_url && c == 0x2d {
    62
  } else if is_url && c == 0x5f {
    63
  } else {
    -1
  }
}

///|
pub fn[B : ToByteArray] enc_base64_decode_vec(
  b : B,
  mode : Base64Mode,
) -> Array[Byte] raise Malformed {
  let bs = b.to_byte_array()
  let is_url = match mode {
    Url | UrlNoPad => true
    Standard | StandardNoPad => false
  }
  let clean : Array[Int] = []
  let mut pad_count = 0
  for i = 0; i < bs.length(); i = i + 1 {
    let c = bs[i].to_int()
    if c == 0x20 || c == 0x09 || c == 0x0a || c == 0x0d || c == 0x0c {
      continue
    }
    if c == 0x3d {
      pad_count = pad_count + 1
      if pad_count > 2 {
        raise Malformed(at=i.to_uint64())
      }
      continue
    }
    if pad_count > 0 {
      raise Malformed(at=i.to_uint64())
    }
    let v = b64_val(c, is_url)
    if v < 0 {
      raise Malformed(at=i.to_uint64())
    }
    clean.push(v)
  }
  let m = clean.length()
  if m % 4 == 1 {
    raise Malformed(at=bs.length().to_uint64())
  }
  let out : Array[Byte] = Array(capacity=(m * 3) / 4)
  let mut i = 0
  while i + 4 <= m {
    let v = (clean[i] << 18) |
      (clean[i + 1] << 12) |
      (clean[i + 2] << 6) |
      clean[i + 3]
    out.push(((v >> 16) & 0xff).to_byte())
    out.push(((v >> 8) & 0xff).to_byte())
    out.push((v & 0xff).to_byte())
    i = i + 4
  }
  let rem = m - i
  if rem == 2 {
    let v = (clean[i] << 18) | (clean[i + 1] << 12)
    out.push(((v >> 16) & 0xff).to_byte())
  } else if rem == 3 {
    let v = (clean[i] << 18) | (clean[i + 1] << 12) | (clean[i + 2] << 6)
    out.push(((v >> 16) & 0xff).to_byte())
    out.push(((v >> 8) & 0xff).to_byte())
  }
  out
}

///|
priv struct BitReader {
  data : Array[Byte]
  mut pos : Int
  mut buf : UInt
  mut cnt : Int
}

///|
fn BitReader::read_bits(self : BitReader, n : Int) -> Int raise Malformed {
  while self.cnt < n {
    if self.pos >= self.data.length() {
      raise Malformed(at=self.pos.to_uint64())
    }
    let b = self.data[self.pos].to_uint()
    self.pos = self.pos + 1
    self.buf = self.buf | (b << self.cnt)
    self.cnt = self.cnt + 8
  }
  let mask = (1U << n) - 1U
  let val = (self.buf & mask).reinterpret_as_int()
  self.buf = self.buf >> n
  self.cnt = self.cnt - n
  val
}

///|
fn BitReader::align_byte(self : BitReader) -> Unit {
  self.buf = 0U
  self.cnt = 0
}

///|
fn BitReader::read_byte(self : BitReader) -> Int raise Malformed {
  if self.pos >= self.data.length() {
    raise Malformed(at=self.pos.to_uint64())
  }
  let b = self.data[self.pos].to_int()
  self.pos = self.pos + 1
  b
}

///|
priv struct HuffTable {
  counts : Array[Int]
  symbols : Array[Int]
}

///|
fn build_huff(lens : Array[Int]) -> HuffTable raise Malformed {
  let counts = Array::make(16, 0)
  let mut total = 0
  for i = 0; i < lens.length(); i = i + 1 {
    let l = lens[i]
    if l < 0 || l > 15 {
      raise Malformed(at=0UL)
    }
    if l > 0 {
      counts[l] = counts[l] + 1
      total = total + 1
    }
  }
  let offs = Array::make(16, 0)
  for b = 1; b < 15; b = b + 1 {
    offs[b + 1] = offs[b] + counts[b]
  }
  let symbols = Array::make(total, 0)
  for sym = 0; sym < lens.length(); sym = sym + 1 {
    let l = lens[sym]
    if l > 0 {
      symbols[offs[l]] = sym
      offs[l] = offs[l] + 1
    }
  }
  { counts, symbols }
}

///|
fn decode_huff(br : BitReader, tbl : HuffTable) -> Int raise Malformed {
  let mut code = 0
  let mut first = 0
  let mut index = 0
  for len = 1; len <= 15; len = len + 1 {
    code = code | br.read_bits(1)
    let count = tbl.counts[len]
    if code - count < first {
      return tbl.symbols[index + (code - first)]
    }
    index = index + count
    first = (first + count) << 1
    code = code << 1
  }
  raise Malformed(at=br.pos.to_uint64())
}

///|
fn fixed_lit_table() -> HuffTable raise Malformed {
  let lens = Array::make(288, 0)
  for i = 0; i <= 143; i = i + 1 {
    lens[i] = 8
  }
  for i = 144; i <= 255; i = i + 1 {
    lens[i] = 9
  }
  for i = 256; i <= 279; i = i + 1 {
    lens[i] = 7
  }
  for i = 280; i <= 287; i = i + 1 {
    lens[i] = 8
  }
  build_huff(lens)
}

///|
fn fixed_dist_table() -> HuffTable raise Malformed {
  let lens = Array::make(32, 5)
  build_huff(lens)
}

///|
fn inflate_huff_block(
  br : BitReader,
  lit_tbl : HuffTable,
  dist_tbl : HuffTable,
  out : Array[Byte],
  max_out : Int,
) -> Unit raise Malformed {
  let len_base : Array[Int] = [
    3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59,
    67, 83, 99, 115, 131, 163, 195, 227, 258,
  ]
  let len_extra : Array[Int] = [
    0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5,
    5, 5, 5, 0,
  ]
  let dist_base : Array[Int] = [
    1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513,
    769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
  ]
  let dist_extra : Array[Int] = [
    0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10,
    11, 11, 12, 12, 13, 13,
  ]
  while true {
    let sym = decode_huff(br, lit_tbl)
    if sym < 256 {
      if max_out > 0 && out.length() >= max_out {
        raise Malformed(at=br.pos.to_uint64())
      }
      out.push(sym.to_byte())
    } else if sym == 256 {
      break
    } else {
      let li = sym - 257
      if li < 0 || li >= 29 {
        raise Malformed(at=br.pos.to_uint64())
      }
      let extra_l = len_extra[li]
      let length = len_base[li] +
        (if extra_l > 0 { br.read_bits(extra_l) } else { 0 })
      let dsym = decode_huff(br, dist_tbl)
      if dsym < 0 || dsym >= 30 {
        raise Malformed(at=br.pos.to_uint64())
      }
      let extra_d = dist_extra[dsym]
      let dist = dist_base[dsym] +
        (if extra_d > 0 { br.read_bits(extra_d) } else { 0 })
      if dist <= 0 || dist > out.length() {
        raise Malformed(at=br.pos.to_uint64())
      }
      if max_out > 0 && out.length() + length > max_out {
        raise Malformed(at=br.pos.to_uint64())
      }
      for _k = 0; _k < length; _k = _k + 1 {
        let b = out[out.length() - dist]
        out.push(b)
      }
    }
  }
}

///|
pub fn[B : ToByteArray, T : BloodNum] deflate_inflate_raw(
  b : B,
  max_out : T,
) -> Array[Byte] raise Malformed {
  let bs = b.to_byte_array()
  let limit = max_out.blood_to_i32()
  let br : BitReader = { data: bs, pos: 0, buf: 0U, cnt: 0 }
  let out : Array[Byte] = []
  let cl_order : Array[Int] = [
    16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
  ]
  while true {
    let bfinal = br.read_bits(1)
    let btype = br.read_bits(2)
    if btype == 0 {
      br.align_byte()
      let lo = br.read_byte()
      let hi = br.read_byte()
      let nlo = br.read_byte()
      let nhi = br.read_byte()
      let len = lo | (hi << 8)
      let nlen = nlo | (nhi << 8)
      if (len ^ nlen) != 0xffff {
        raise Malformed(at=br.pos.to_uint64())
      }
      if limit > 0 && out.length() + len > limit {
        raise Malformed(at=br.pos.to_uint64())
      }
      for _k = 0; _k < len; _k = _k + 1 {
        out.push(br.read_byte().to_byte())
      }
    } else if btype == 1 {
      let lit_tbl = fixed_lit_table()
      let dist_tbl = fixed_dist_table()
      inflate_huff_block(br, lit_tbl, dist_tbl, out, limit)
    } else if btype == 2 {
      let hlit = br.read_bits(5) + 257
      let hdist = br.read_bits(5) + 1
      let hclen = br.read_bits(4) + 4
      let cl_lens = Array::make(19, 0)
      for i = 0; i < hclen; i = i + 1 {
        cl_lens[cl_order[i]] = br.read_bits(3)
      }
      let cl_tbl = build_huff(cl_lens)
      let total = hlit + hdist
      let all_lens = Array::make(total, 0)
      let mut idx = 0
      while idx < total {
        let sym = decode_huff(br, cl_tbl)
        if sym < 16 {
          all_lens[idx] = sym
          idx = idx + 1
        } else if sym == 16 {
          if idx == 0 {
            raise Malformed(at=br.pos.to_uint64())
          }
          let prev = all_lens[idx - 1]
          let rep = 3 + br.read_bits(2)
          if idx + rep > total {
            raise Malformed(at=br.pos.to_uint64())
          }
          for _k = 0; _k < rep; _k = _k + 1 {
            all_lens[idx] = prev
            idx = idx + 1
          }
        } else if sym == 17 {
          let rep = 3 + br.read_bits(3)
          if idx + rep > total {
            raise Malformed(at=br.pos.to_uint64())
          }
          for _k = 0; _k < rep; _k = _k + 1 {
            all_lens[idx] = 0
            idx = idx + 1
          }
        } else if sym == 18 {
          let rep = 11 + br.read_bits(7)
          if idx + rep > total {
            raise Malformed(at=br.pos.to_uint64())
          }
          for _k = 0; _k < rep; _k = _k + 1 {
            all_lens[idx] = 0
            idx = idx + 1
          }
        } else {
          raise Malformed(at=br.pos.to_uint64())
        }
      }
      let lit_lens : Array[Int] = Array(capacity=hlit)
      for i = 0; i < hlit; i = i + 1 {
        lit_lens.push(all_lens[i])
      }
      let dist_lens : Array[Int] = Array(capacity=hdist)
      for i = 0; i < hdist; i = i + 1 {
        dist_lens.push(all_lens[hlit + i])
      }
      let lit_tbl = build_huff(lit_lens)
      let dist_tbl = build_huff(dist_lens)
      inflate_huff_block(br, lit_tbl, dist_tbl, out, limit)
    } else {
      raise Malformed(at=br.pos.to_uint64())
    }
    if bfinal == 1 {
      break
    }
  }
  out
}
