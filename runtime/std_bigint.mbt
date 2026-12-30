///|
/// Pure MoonBit runtime shims for Blood `std.bigint.BigInt`.
pub suberror DivByZero {
  DivByZero
}

///|
pub fn bigint_zero() -> BigInt {
  BigInt::from_int(0)
}

///|
pub fn bigint_one() -> BigInt {
  BigInt::from_int(1)
}

///|
pub fn bigint_from_u64(x : UInt64) -> BigInt {
  BigInt::from_uint64(x)
}

///|
pub fn bigint_from_i64(x : Int64) -> BigInt {
  BigInt::from_int64(x)
}

///|
pub fn bigint_is_neg(x : BigInt) -> Bool {
  x < BigInt::from_int(0)
}

///|
pub fn bigint_is_zero(x : BigInt) -> Bool {
  x == BigInt::from_int(0)
}

///|
pub fn bigint_abs(x : BigInt) -> BigInt {
  if x < BigInt::from_int(0) {
    -x
  } else {
    x
  }
}

///|
pub fn bigint_bit_len(x : BigInt) -> UInt64 {
  let a = bigint_abs(x)
  let zero = BigInt::from_int(0)
  if a == zero {
    return 0UL
  }
  let one = BigInt::from_int(1)
  let mut hi = 1
  while (one << hi) <= a {
    hi = hi * 2
  }
  let mut lo = hi / 2
  while lo + 1 < hi {
    let mid = lo + (hi - lo) / 2
    if (one << mid) <= a {
      lo = mid
    } else {
      hi = mid
    }
  }
  (lo + 1).to_uint64()
}

///|
pub fn bigint_to_u64_wrapping(x : BigInt) -> UInt64 {
  let mod64 = BigInt::from_int(1) << 64
  let mut m = x % mod64
  if m < BigInt::from_int(0) {
    m = m + mod64
  }
  let mask16 = BigInt::from_int(0xffff)
  let p0 = (m & mask16).to_int().to_uint64()
  let p1 = ((m >> 16) & mask16).to_int().to_uint64()
  let p2 = ((m >> 32) & mask16).to_int().to_uint64()
  let p3 = ((m >> 48) & mask16).to_int().to_uint64()
  p0 | (p1 << 16) | (p2 << 32) | (p3 << 48)
}

///|
pub fn bigint_to_i64_wrapping(x : BigInt) -> Int64 {
  bigint_to_u64_wrapping(x).reinterpret_as_int64()
}

///|
pub fn bigint_div(a : BigInt, b : BigInt) -> BigInt raise DivByZero {
  if b == BigInt::from_int(0) {
    raise DivByZero
  }
  a / b
}

///|
pub fn bigint_rem(a : BigInt, b : BigInt) -> BigInt raise DivByZero {
  if b == BigInt::from_int(0) {
    raise DivByZero
  }
  a % b
}

///|
pub fn[T : BloodNum] bigint_pow(a : BigInt, e : T) -> BigInt {
  let mut exp = e.blood_to_u64()
  let mut base = a
  let mut res = BigInt::from_int(1)
  while exp > 0UL {
    if (exp & 1UL) == 1UL {
      res = res * base
    }
    exp = exp >> 1
    if exp > 0UL {
      base = base * base
    }
  }
  res
}

///|
pub fn bigint_bit_and(a : BigInt, b : BigInt) -> BigInt {
  a & b
}

///|
pub fn bigint_bit_or(a : BigInt, b : BigInt) -> BigInt {
  a | b
}

///|
pub fn bigint_bit_xor(a : BigInt, b : BigInt) -> BigInt {
  a ^ b
}

///|
pub fn bigint_bit_not(a : BigInt) -> BigInt {
  -(a + BigInt::from_int(1))
}

///|
pub fn bigint_cmp(a : BigInt, b : BigInt) -> Ordering {
  let c = a.compare(b)
  if c < 0 {
    Ordering::Less
  } else if c > 0 {
    Ordering::Greater
  } else {
    Ordering::Equal
  }
}

///|
pub fn[T : BloodNum] bigint_parse_radix(
  s : String,
  radix : T,
) -> BigInt raise Malformed {
  let r = radix.blood_to_i32()
  if r < 2 || r > 36 {
    raise Malformed(at=0UL)
  }
  let chars = s.to_array()
  let n = chars.length()
  if n == 0 {
    raise Malformed(at=0UL)
  }
  let mut i = 0
  let mut neg = false
  if chars[0] == '-' {
    neg = true
    i = 1
  } else if chars[0] == '+' {
    i = 1
  }
  if i >= n {
    raise Malformed(at=i.to_uint64())
  }
  let base = BigInt::from_int(r)
  let mut acc = BigInt::from_int(0)
  while i < n {
    let ch = chars[i]
    let d = if ch >= '0' && ch <= '9' {
      ch.to_int() - '0'.to_int()
    } else if ch >= 'a' && ch <= 'z' {
      ch.to_int() - 'a'.to_int() + 10
    } else if ch >= 'A' && ch <= 'Z' {
      ch.to_int() - 'A'.to_int() + 10
    } else {
      raise Malformed(at=i.to_uint64())
    }
    if d >= r {
      raise Malformed(at=i.to_uint64())
    }
    acc = acc * base + BigInt::from_int(d)
    i = i + 1
  }
  if neg {
    -acc
  } else {
    acc
  }
}

///|
pub fn[T : BloodNum] bigint_to_str_radix(x : BigInt, radix : T) -> String {
  let r = radix.blood_to_i32()
  if r < 2 || r > 36 {
    abort("bigint_to_str_radix: radix out of range (2..=36)")
  }
  if r == 10 {
    return x.to_string()
  }
  let zero = BigInt::from_int(0)
  if x == zero {
    return "0"
  }
  let neg = x < zero
  let mut a = if neg { -x } else { x }
  let base = BigInt::from_int(r)
  let digits = "0123456789abcdefghijklmnopqrstuvwxyz".to_array()
  let rev : Array[Char] = []
  while a > zero {
    let rem = (a % base).to_int()
    rev.push(digits[rem])
    a = a / base
  }
  let buf = StringBuilder()
  if neg {
    buf.write_char('-')
  }
  let mut k = rev.length() - 1
  while k >= 0 {
    buf.write_char(rev[k])
    k = k - 1
  }
  buf.to_string()
}

///|
pub fn bigint_to_f64(x : BigInt) -> Double {
  let zero = BigInt::from_int(0)
  if x == zero {
    return 0.0
  }
  let neg = x < zero
  let a = if neg { -x } else { x }
  let bits = bigint_bit_len(a).to_int()
  if bits > 1024 {
    return if neg { f64_neg_infinity } else { f64_infinity }
  }
  let sign_bit : UInt64 = if neg { 0x8000_0000_0000_0000UL } else { 0UL }
  if bits <= 53 {
    let v = bigint_to_u64_wrapping(a).to_double()
    return if neg { -v } else { v }
  }
  let shift = bits - 53
  let mut mant = bigint_to_u64_wrapping(a >> shift)
  let half = BigInt::from_int(1) << (shift - 1)
  let rem_mask = (BigInt::from_int(1) << shift) - BigInt::from_int(1)
  let rem = a & rem_mask
  if rem > half || (rem == half && (mant & 1UL) == 1UL) {
    mant = mant + 1UL
  }
  let mut exp = bits - 1
  if mant >= (1UL << 53) {
    mant = mant >> 1
    exp = exp + 1
  }
  if exp >= 1024 {
    return if neg { f64_neg_infinity } else { f64_infinity }
  }
  let biased = (exp + 1023).to_uint64()
  let frac = mant & 0x000f_ffff_ffff_ffffUL
  (sign_bit | (biased << 52) | frac).reinterpret_as_double()
}

///|
pub impl BloodNum for BigInt with blood_to_u8(self) {
  bigint_to_u64_wrapping(self).to_byte()
}

///|
pub impl BloodNum for BigInt with blood_to_u16(self) {
  bigint_to_u64_wrapping(self).to_int().to_uint16()
}

///|
pub impl BloodNum for BigInt with blood_to_u32(self) {
  bigint_to_u64_wrapping(self).to_uint()
}

///|
pub impl BloodNum for BigInt with blood_to_u64(self) {
  bigint_to_u64_wrapping(self)
}

///|
pub impl BloodNum for BigInt with blood_to_i32(self) {
  bigint_to_u64_wrapping(self).to_int()
}

///|
pub impl BloodNum for BigInt with blood_to_i64(self) {
  bigint_to_u64_wrapping(self).reinterpret_as_int64()
}

///|
pub impl BloodNum for BigInt with blood_to_f32(self) {
  Float::from_double(bigint_to_f64(self))
}

///|
pub impl BloodNum for BigInt with blood_to_f64(self) {
  bigint_to_f64(self)
}
