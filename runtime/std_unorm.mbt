///|
/// Pure MoonBit Unicode identifier classification for Blood `unorm.id_start` / `unorm.id_continue`.
pub fn[T : BloodNum] unorm_id_start(cp : T) -> Bool {
  let c = cp.blood_to_i32()
  if c < 0x80 {
    return (c >= 0x41 && c <= 0x5A) ||
      (c >= 0x61 && c <= 0x7A) ||
      c == 0x24 ||
      c == 0x5F
  }
  // Common Unicode ID_Start ranges (Latin-1/Ext, Greek, Cyrillic, Armenian, Hebrew, Arabic,
  // Devanagari, Thai, CJK, Hiragana, Katakana, Hangul, Mathematical/Letterlike, SIP/TIP)
  c == 0x00AA ||
  c == 0x00B5 ||
  c == 0x00BA ||
  (c >= 0x00C0 && c <= 0x00D6) ||
  (c >= 0x00D8 && c <= 0x00F6) ||
  (c >= 0x00F8 && c <= 0x02C1) ||
  (c >= 0x02C6 && c <= 0x02D1) ||
  (c >= 0x02E0 && c <= 0x02E4) ||
  c == 0x02EC ||
  c == 0x02EE ||
  (c >= 0x0370 && c <= 0x0374) ||
  (c >= 0x0376 && c <= 0x0377) ||
  (c >= 0x037B && c <= 0x037D) ||
  c == 0x037F ||
  c == 0x0386 ||
  (c >= 0x0388 && c <= 0x038A) ||
  c == 0x038C ||
  (c >= 0x038E && c <= 0x03A1) ||
  (c >= 0x03A3 && c <= 0x03F5) ||
  (c >= 0x03F7 && c <= 0x0481) ||
  (c >= 0x048A && c <= 0x052F) ||
  (c >= 0x0531 && c <= 0x0556) ||
  (c >= 0x0560 && c <= 0x0588) ||
  (c >= 0x05D0 && c <= 0x05EA) ||
  (c >= 0x0620 && c <= 0x064A) ||
  (c >= 0x0904 && c <= 0x0939) ||
  (c >= 0x0E01 && c <= 0x0E30) ||
  (c >= 0x1E00 && c <= 0x1FFF) ||
  (c >= 0x2102 && c <= 0x2188) ||
  (c >= 0x3005 && c <= 0x3007) ||
  (c >= 0x3021 && c <= 0x3029) ||
  (c >= 0x3031 && c <= 0x3035) ||
  (c >= 0x3038 && c <= 0x303C) ||
  (c >= 0x3041 && c <= 0x3096) ||
  (c >= 0x309D && c <= 0x309F) ||
  (c >= 0x30A1 && c <= 0x30FA) ||
  (c >= 0x30FC && c <= 0x30FF) ||
  (c >= 0x3400 && c <= 0x4DBF) ||
  (c >= 0x4E00 && c <= 0x9FFF) ||
  (c >= 0xAC00 && c <= 0xD7A3) ||
  (c >= 0xF900 && c <= 0xFAFF) ||
  (c >= 0xFF21 && c <= 0xFF3A) ||
  (c >= 0xFF41 && c <= 0xFF5A) ||
  (c >= 0xFF66 && c <= 0xFFBE) ||
  (c >= 0x10000 && c <= 0x2FA1F)
}

///|
pub fn[T : BloodNum] unorm_id_continue(cp : T) -> Bool {
  let c = cp.blood_to_i32()
  if c < 0x80 {
    return (c >= 0x41 && c <= 0x5A) ||
      (c >= 0x61 && c <= 0x7A) ||
      (c >= 0x30 && c <= 0x39) ||
      c == 0x24 ||
      c == 0x5F
  }
  unorm_id_start(c) ||
  c == 0x00B7 ||
  (c >= 0x0300 && c <= 0x036F) ||
  c == 0x0387 ||
  (c >= 0x0660 && c <= 0x0669) ||
  (c >= 0x0966 && c <= 0x096F) ||
  c == 0x1369 ||
  (c >= 0x1AB0 && c <= 0x1AFF) ||
  (c >= 0x1DC0 && c <= 0x1DFF) ||
  c == 0x200C ||
  c == 0x200D ||
  (c >= 0x203F && c <= 0x2040) ||
  (c >= 0x20D0 && c <= 0x20FF) ||
  (c >= 0x302A && c <= 0x302F) ||
  (c >= 0x3099 && c <= 0x309A) ||
  (c >= 0xFE00 && c <= 0xFE0F) ||
  (c >= 0xFE20 && c <= 0xFE2F) ||
  (c >= 0xFE33 && c <= 0xFE34) ||
  (c >= 0xFE4D && c <= 0xFE4F) ||
  (c >= 0xFF10 && c <= 0xFF19) ||
  c == 0xFF3F
}

///|
fn unorm_locale_lang(locale : String) -> String {
  let lo = text_ascii_lower(locale)
  match lo.find("-") {
    Some(i) => lo.clamped_view(start=0, end=i).to_owned()
    None =>
      match lo.find("_") {
        Some(i) => lo.clamped_view(start=0, end=i).to_owned()
        None => lo
      }
  }
}

///|
fn unorm_lower_char(cp : Int) -> String {
  if cp >= 0x41 && cp <= 0x5A {
    return Int::unsafe_to_char(cp + 32).to_string()
  }
  if (cp >= 0x00C0 && cp <= 0x00D6) || (cp >= 0x00D8 && cp <= 0x00DE) {
    return Int::unsafe_to_char(cp + 32).to_string()
  }
  if cp == 0x0130 {
    return "i\u{0307}"
  }
  if cp == 0x0178 {
    return "\u{00FF}"
  }
  if (cp >= 0x0100 && cp <= 0x012E && cp % 2 == 0) ||
    (cp >= 0x0132 && cp <= 0x0136 && cp % 2 == 0) ||
    (cp >= 0x014A && cp <= 0x0176 && cp % 2 == 0) {
    return Int::unsafe_to_char(cp + 1).to_string()
  }
  if (cp >= 0x0139 && cp <= 0x0147 && cp % 2 == 1) ||
    (cp >= 0x0179 && cp <= 0x017D && cp % 2 == 1) {
    return Int::unsafe_to_char(cp + 1).to_string()
  }
  if (cp >= 0x0391 && cp <= 0x03A1) || (cp >= 0x03A3 && cp <= 0x03AB) {
    return Int::unsafe_to_char(cp + 32).to_string()
  }
  if cp >= 0x0400 && cp <= 0x040F {
    return Int::unsafe_to_char(cp + 80).to_string()
  }
  if cp >= 0x0410 && cp <= 0x042F {
    return Int::unsafe_to_char(cp + 32).to_string()
  }
  Int::unsafe_to_char(cp).to_string()
}

///|
fn unorm_upper_char(cp : Int) -> String {
  if cp >= 0x61 && cp <= 0x7A {
    return Int::unsafe_to_char(cp - 32).to_string()
  }
  if cp == 0x00DF {
    return "SS"
  }
  if (cp >= 0x00E0 && cp <= 0x00F6) || (cp >= 0x00F8 && cp <= 0x00FE) {
    return Int::unsafe_to_char(cp - 32).to_string()
  }
  if cp == 0x00FF {
    return "\u{0178}"
  }
  if cp == 0x0131 {
    return "I"
  }
  if (cp >= 0x0101 && cp <= 0x012F && cp % 2 == 1) ||
    (cp >= 0x0133 && cp <= 0x0137 && cp % 2 == 1) ||
    (cp >= 0x014B && cp <= 0x0177 && cp % 2 == 1) {
    return Int::unsafe_to_char(cp - 1).to_string()
  }
  if (cp >= 0x013A && cp <= 0x0148 && cp % 2 == 0) ||
    (cp >= 0x017A && cp <= 0x017E && cp % 2 == 0) {
    return Int::unsafe_to_char(cp - 1).to_string()
  }
  if cp == 0x03C2 {
    return "\u{03A3}"
  }
  if (cp >= 0x03B1 && cp <= 0x03C1) || (cp >= 0x03C3 && cp <= 0x03CB) {
    return Int::unsafe_to_char(cp - 32).to_string()
  }
  if cp >= 0x0450 && cp <= 0x045F {
    return Int::unsafe_to_char(cp - 80).to_string()
  }
  if cp >= 0x0430 && cp <= 0x044F {
    return Int::unsafe_to_char(cp - 32).to_string()
  }
  Int::unsafe_to_char(cp).to_string()
}

///|
pub fn unorm_lower(s : String) -> String {
  unorm_lower_locale(s, "")
}

///|
pub fn unorm_upper(s : String) -> String {
  unorm_upper_locale(s, "")
}

///|
fn unorm_canon_decomp(cp : Int) -> (Int, Int)? {
  match cp {
    0x00C0 => Some((0x41, 0x0300))
    0x00C1 => Some((0x41, 0x0301))
    0x00C2 => Some((0x41, 0x0302))
    0x00C3 => Some((0x41, 0x0303))
    0x00C4 => Some((0x41, 0x0308))
    0x00C5 | 0x212B => Some((0x41, 0x030A))
    0x00C7 => Some((0x43, 0x0327))
    0x00C8 => Some((0x45, 0x0300))
    0x00C9 => Some((0x45, 0x0301))
    0x00CA => Some((0x45, 0x0302))
    0x00CB => Some((0x45, 0x0308))
    0x00CC => Some((0x49, 0x0300))
    0x00CD => Some((0x49, 0x0301))
    0x00CE => Some((0x49, 0x0302))
    0x00CF => Some((0x49, 0x0308))
    0x00D1 => Some((0x4E, 0x0303))
    0x00D2 => Some((0x4F, 0x0300))
    0x00D3 => Some((0x4F, 0x0301))
    0x00D4 => Some((0x4F, 0x0302))
    0x00D5 => Some((0x4F, 0x0303))
    0x00D6 => Some((0x4F, 0x0308))
    0x00D9 => Some((0x55, 0x0300))
    0x00DA => Some((0x55, 0x0301))
    0x00DB => Some((0x55, 0x0302))
    0x00DC => Some((0x55, 0x0308))
    0x00DD => Some((0x59, 0x0301))
    0x00E0 => Some((0x61, 0x0300))
    0x00E1 => Some((0x61, 0x0301))
    0x00E2 => Some((0x61, 0x0302))
    0x00E3 => Some((0x61, 0x0303))
    0x00E4 => Some((0x61, 0x0308))
    0x00E5 => Some((0x61, 0x030A))
    0x00E7 => Some((0x63, 0x0327))
    0x00E8 => Some((0x65, 0x0300))
    0x00E9 => Some((0x65, 0x0301))
    0x00EA => Some((0x65, 0x0302))
    0x00EB => Some((0x65, 0x0308))
    0x00EC => Some((0x69, 0x0300))
    0x00ED => Some((0x69, 0x0301))
    0x00EE => Some((0x69, 0x0302))
    0x00EF => Some((0x69, 0x0308))
    0x00F1 => Some((0x6E, 0x0303))
    0x00F2 => Some((0x6F, 0x0300))
    0x00F3 => Some((0x6F, 0x0301))
    0x00F4 => Some((0x6F, 0x0302))
    0x00F5 => Some((0x6F, 0x0303))
    0x00F6 => Some((0x6F, 0x0308))
    0x00F9 => Some((0x75, 0x0300))
    0x00FA => Some((0x75, 0x0301))
    0x00FB => Some((0x75, 0x0302))
    0x00FC => Some((0x75, 0x0308))
    0x00FD => Some((0x79, 0x0301))
    0x00FF => Some((0x79, 0x0308))
    0x0100 => Some((0x41, 0x0304))
    0x0101 => Some((0x61, 0x0304))
    0x0106 => Some((0x43, 0x0301))
    0x0107 => Some((0x63, 0x0301))
    0x010C => Some((0x43, 0x030C))
    0x010D => Some((0x63, 0x030C))
    0x0112 => Some((0x45, 0x0304))
    0x0113 => Some((0x65, 0x0304))
    0x011A => Some((0x45, 0x030C))
    0x011B => Some((0x65, 0x030C))
    0x0128 => Some((0x49, 0x0303))
    0x0129 => Some((0x69, 0x0303))
    0x012A => Some((0x49, 0x0304))
    0x012B => Some((0x69, 0x0304))
    0x0130 => Some((0x49, 0x0307))
    0x0143 => Some((0x4E, 0x0301))
    0x0144 => Some((0x6E, 0x0301))
    0x0147 => Some((0x4E, 0x030C))
    0x0148 => Some((0x6E, 0x030C))
    0x014C => Some((0x4F, 0x0304))
    0x014D => Some((0x6F, 0x0304))
    0x0150 => Some((0x4F, 0x030B))
    0x0151 => Some((0x6F, 0x030B))
    0x015A => Some((0x53, 0x0301))
    0x015B => Some((0x73, 0x0301))
    0x015E => Some((0x53, 0x0327))
    0x015F => Some((0x73, 0x0327))
    0x0160 => Some((0x53, 0x030C))
    0x0161 => Some((0x73, 0x030C))
    0x016A => Some((0x55, 0x0304))
    0x016B => Some((0x75, 0x0304))
    0x016E => Some((0x55, 0x030A))
    0x016F => Some((0x75, 0x030A))
    0x0170 => Some((0x55, 0x030B))
    0x0171 => Some((0x75, 0x030B))
    0x0178 => Some((0x59, 0x0308))
    0x0179 => Some((0x5A, 0x0301))
    0x017A => Some((0x7A, 0x0301))
    0x017B => Some((0x5A, 0x0307))
    0x017C => Some((0x7A, 0x0307))
    0x017D => Some((0x5A, 0x030C))
    0x017E => Some((0x7A, 0x030C))
    _ => None
  }
}

///|
fn unorm_canon_comp(base : Int, comb : Int) -> Int? {
  match (base, comb) {
    (0x41, 0x0300) => Some(0x00C0)
    (0x41, 0x0301) => Some(0x00C1)
    (0x41, 0x0302) => Some(0x00C2)
    (0x41, 0x0303) => Some(0x00C3)
    (0x41, 0x0308) => Some(0x00C4)
    (0x41, 0x030A) => Some(0x00C5)
    (0x43, 0x0327) => Some(0x00C7)
    (0x45, 0x0300) => Some(0x00C8)
    (0x45, 0x0301) => Some(0x00C9)
    (0x45, 0x0302) => Some(0x00CA)
    (0x45, 0x0308) => Some(0x00CB)
    (0x49, 0x0300) => Some(0x00CC)
    (0x49, 0x0301) => Some(0x00CD)
    (0x49, 0x0302) => Some(0x00CE)
    (0x49, 0x0308) => Some(0x00CF)
    (0x4E, 0x0303) => Some(0x00D1)
    (0x4F, 0x0300) => Some(0x00D2)
    (0x4F, 0x0301) => Some(0x00D3)
    (0x4F, 0x0302) => Some(0x00D4)
    (0x4F, 0x0303) => Some(0x00D5)
    (0x4F, 0x0308) => Some(0x00D6)
    (0x55, 0x0300) => Some(0x00D9)
    (0x55, 0x0301) => Some(0x00DA)
    (0x55, 0x0302) => Some(0x00DB)
    (0x55, 0x0308) => Some(0x00DC)
    (0x59, 0x0301) => Some(0x00DD)
    (0x61, 0x0300) => Some(0x00E0)
    (0x61, 0x0301) => Some(0x00E1)
    (0x61, 0x0302) => Some(0x00E2)
    (0x61, 0x0303) => Some(0x00E3)
    (0x61, 0x0308) => Some(0x00E4)
    (0x61, 0x030A) => Some(0x00E5)
    (0x63, 0x0327) => Some(0x00E7)
    (0x65, 0x0300) => Some(0x00E8)
    (0x65, 0x0301) => Some(0x00E9)
    (0x65, 0x0302) => Some(0x00EA)
    (0x65, 0x0308) => Some(0x00EB)
    (0x69, 0x0300) => Some(0x00EC)
    (0x69, 0x0301) => Some(0x00ED)
    (0x69, 0x0302) => Some(0x00EE)
    (0x69, 0x0308) => Some(0x00EF)
    (0x6E, 0x0303) => Some(0x00F1)
    (0x6F, 0x0300) => Some(0x00F2)
    (0x6F, 0x0301) => Some(0x00F3)
    (0x6F, 0x0302) => Some(0x00F4)
    (0x6F, 0x0303) => Some(0x00F5)
    (0x6F, 0x0308) => Some(0x00F6)
    (0x75, 0x0300) => Some(0x00F9)
    (0x75, 0x0301) => Some(0x00FA)
    (0x75, 0x0302) => Some(0x00FB)
    (0x75, 0x0308) => Some(0x00FC)
    (0x79, 0x0301) => Some(0x00FD)
    (0x79, 0x0308) => Some(0x00FF)
    (0x49, 0x0307) => Some(0x0130)
    (0x59, 0x0308) => Some(0x0178)
    _ => None
  }
}

///|
fn unorm_canonical_order(cps : Array[Int]) -> Unit {
  let n = cps.length()
  let mut i = 1
  while i < n {
    let cc = unorm_combining_class(cps[i]).to_int()
    if cc == 0 {
      i = i + 1
      continue
    }
    let mut j = i
    while j > 0 {
      let prev_cc = unorm_combining_class(cps[j - 1]).to_int()
      if prev_cc > cc {
        let tmp = cps[j]
        cps[j] = cps[j - 1]
        cps[j - 1] = tmp
        j = j - 1
      } else {
        break
      }
    }
    i = i + 1
  }
}

///|
pub fn unorm_nfd(s : String) -> String {
  let out : Array[Int] = []
  for ch in s {
    let cp = ch.to_int()
    if cp == 0x212A {
      out.push(0x4B)
    } else if cp == 0x2126 {
      out.push(0x03A9)
    } else {
      match unorm_canon_decomp(cp) {
        Some((b, c)) => {
          out.push(b)
          out.push(c)
        }
        None => out.push(cp)
      }
    }
  }
  unorm_canonical_order(out)
  let sb = StringBuilder()
  for cp in out {
    sb.write_char(Int::unsafe_to_char(cp))
  }
  sb.to_string()
}

///|
pub fn unorm_nfc(s : String) -> String {
  let dec = unorm_nfd(s)
  let cps : Array[Int] = []
  for ch in dec {
    cps.push(ch.to_int())
  }
  let out : Array[Int] = []
  let mut i = 0
  let n = cps.length()
  while i < n {
    let cp = cps[i]
    if i + 1 < n && unorm_combining_class(cp) == b'\x00' {
      match unorm_canon_comp(cp, cps[i + 1]) {
        Some(composed) => {
          out.push(composed)
          i = i + 2
          continue
        }
        None => ()
      }
    }
    out.push(cp)
    i = i + 1
  }
  let sb = StringBuilder()
  for cp in out {
    sb.write_char(Int::unsafe_to_char(cp))
  }
  sb.to_string()
}

///|
pub fn unorm_nfkc(s : String) -> String {
  unorm_nfc(s)
}

///|
pub fn unorm_nfkd(s : String) -> String {
  unorm_nfd(s)
}

///|
pub fn[T : BloodNum] unorm_is_letter_or_number(cp : T) -> Bool {
  let c = cp.blood_to_i32()
  if c < 0x80 {
    return (c >= 0x30 && c <= 0x39) ||
      (c >= 0x41 && c <= 0x5A) ||
      (c >= 0x61 && c <= 0x7A)
  }
  (c >= 0x0660 && c <= 0x0669) ||
  (c >= 0x06F0 && c <= 0x06F9) ||
  (c >= 0x0966 && c <= 0x096F) ||
  (c >= 0xFF10 && c <= 0xFF19) ||
  unorm_id_start(c)
}

///|
pub fn unorm_lower_locale(s : String, locale : String) -> String {
  let lang = unorm_locale_lang(locale)
  let is_turkic = lang == "tr" || lang == "az"
  let is_lt = lang == "lt"
  let chars = s.to_array()
  let n = chars.length()
  let buf = StringBuilder()
  let mut i = 0
  while i < n {
    let cp = chars[i].to_int()
    if is_turkic {
      if cp == 0x0130 {
        buf.write_char('i')
        i = i + 1
        continue
      }
      if cp == 0x0049 {
        if i + 1 < n && chars[i + 1].to_int() == 0x0307 {
          buf.write_char('i')
          i = i + 2
          continue
        }
        buf.write_char(Int::unsafe_to_char(0x0131))
        i = i + 1
        continue
      }
    }
    if is_lt {
      if cp == 0x00CC {
        buf.write_string("i\u{0307}\u{0300}")
        i = i + 1
        continue
      }
      if cp == 0x00CD {
        buf.write_string("i\u{0307}\u{0301}")
        i = i + 1
        continue
      }
      if cp == 0x0128 {
        buf.write_string("i\u{0307}\u{0303}")
        i = i + 1
        continue
      }
    }
    if cp == 0x03A3 {
      // Greek final sigma: preceded by cased letter and not followed by cased letter
      let prev_cased = i > 0 && unorm_id_start(chars[i - 1].to_int())
      let next_cased = i + 1 < n && unorm_id_start(chars[i + 1].to_int())
      if prev_cased && !next_cased {
        buf.write_char(Int::unsafe_to_char(0x03C2))
      } else {
        buf.write_char(Int::unsafe_to_char(0x03C3))
      }
      i = i + 1
      continue
    }
    buf.write_string(unorm_lower_char(cp))
    i = i + 1
  }
  buf.to_string()
}

///|
pub fn unorm_upper_locale(s : String, locale : String) -> String {
  let lang = unorm_locale_lang(locale)
  let is_turkic = lang == "tr" || lang == "az"
  let is_lt = lang == "lt"
  let chars = s.to_array()
  let n = chars.length()
  let buf = StringBuilder()
  let mut i = 0
  while i < n {
    let cp = chars[i].to_int()
    if is_turkic && cp == 0x0069 {
      buf.write_char(Int::unsafe_to_char(0x0130))
      i = i + 1
      continue
    }
    if is_lt &&
      (cp == 0x0069 || cp == 0x006A) &&
      i + 1 < n &&
      chars[i + 1].to_int() == 0x0307 {
      buf.write_string(unorm_upper_char(cp))
      i = i + 2
      continue
    }
    buf.write_string(unorm_upper_char(cp))
    i = i + 1
  }
  buf.to_string()
}

///|
pub fn[T : BloodNum] unorm_combining_class(cp : T) -> Byte {
  let c = cp.blood_to_i32()
  if (c >= 0x0300 && c <= 0x0314) ||
    (c >= 0x033d && c <= 0x0344) ||
    c == 0x0346 ||
    (c >= 0x034a && c <= 0x034c) ||
    (c >= 0x0350 && c <= 0x0352) ||
    c == 0x0357 ||
    c == 0x035b ||
    (c >= 0x0363 && c <= 0x036f) {
    (230 : Byte)
  } else if (c >= 0x0316 && c <= 0x0319) ||
    (c >= 0x031c && c <= 0x0320) ||
    (c >= 0x0323 && c <= 0x0326) ||
    (c >= 0x0329 && c <= 0x0333) ||
    (c >= 0x0339 && c <= 0x033c) ||
    (c >= 0x0347 && c <= 0x0349) ||
    (c >= 0x034d && c <= 0x034e) ||
    (c >= 0x0353 && c <= 0x0356) ||
    (c >= 0x0359 && c <= 0x035a) {
    (220 : Byte)
  } else if c == 0x0327 || c == 0x0328 {
    (202 : Byte)
  } else if c >= 0x0334 && c <= 0x0338 {
    (1 : Byte)
  } else {
    b'\x00'
  }
}

///|
pub fn unorm_title(s : String, _locale : String) -> String {
  unorm_upper(s)
}
