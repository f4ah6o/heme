///|
/// Pure MoonBit runtime shims for Blood `std.mem`, `std.slice`, and `std.time`.
pub fn[T] mem_swap(a : Ref[T], b : Ref[T]) -> Unit {
  let tmp = a.val
  a.val = b.val
  b.val = tmp
}

///|
pub fn[T] mem_replace(dest : Ref[T], src : T) -> T {
  let old = dest.val
  dest.val = src
  old
}

///|
pub fn[T : BloodCmp] slice_cmp(a : Array[T], b : Array[T]) -> Ordering {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  for i = 0; i < n; i = i + 1 {
    let c = a[i].blood_cmp_int(b[i])
    if c < 0 {
      return Ordering::Less
    } else if c > 0 {
      return Ordering::Greater
    }
  }
  let lc = a.length().compare(b.length())
  if lc < 0 {
    Ordering::Less
  } else if lc > 0 {
    Ordering::Greater
  } else {
    Ordering::Equal
  }
}

///|
pub fn time_is_leap(year : Int64) -> Bool {
  (year % 4L == 0L && year % 100L != 0L) || year % 400L == 0L
}

///|
pub fn time_days_in_month(year : Int64, month : Int) -> Int {
  match month {
    1 | 3 | 5 | 7 | 8 | 10 | 12 => 31
    4 | 6 | 9 | 11 => 30
    2 => if time_is_leap(year) { 29 } else { 28 }
    _ => 0
  }
}

///|
/// Convert proleptic Gregorian civil date (year, 1-based month, 1-based day)
/// to days since 1970-01-01 (Howard Hinnant's algorithm).
pub fn time_days_from_civil(year : Int64, month : Int, day : Int) -> Int64 {
  let y = if month <= 2 { year - 1L } else { year }
  let era = (if y >= 0L { y } else { y - 399L }) / 400L
  let yoe = y - era * 400L
  let m = month.to_int64()
  let d = day.to_int64()
  let doy = (153L * (if m > 2L { m - 3L } else { m + 9L }) + 2L) / 5L + d - 1L
  let doe = yoe * 365L + yoe / 4L - yoe / 100L + doy
  era * 146097L + doe - 719468L
}

///|
/// Convert days since 1970-01-01 to proleptic Gregorian civil date (year, month, day).
pub fn time_civil_from_days(z : Int64) -> (Int64, Int, Int) {
  let z2 = z + 719468L
  let era = (if z2 >= 0L { z2 } else { z2 - 146096L }) / 146097L
  let doe = z2 - era * 146097L
  let yoe = (doe - doe / 1460L + doe / 36524L - doe / 146096L) / 365L
  let y = yoe + era * 400L
  let doy = doe - (365L * yoe + yoe / 4L - yoe / 100L)
  let mp = (5L * doy + 2L) / 153L
  let d = (doy - (153L * mp + 2L) / 5L + 1L).to_int()
  let m = (if mp < 10L { mp + 3L } else { mp - 9L }).to_int()
  let final_y = if m <= 2 { y + 1L } else { y }
  (final_y, m, d)
}

///|
pub(all) struct TimeDate {
  mut year : Int
  mut month : Byte
  mut day : Byte
}

///|
pub fn time_date_days_from_civil(d : TimeDate) -> Int64 {
  time_days_from_civil(d.year.to_int64(), d.month.to_int(), d.day.to_int())
}

///|
pub fn time_date_civil_from_days(z : Int64) -> TimeDate {
  let (y, m, d) = time_civil_from_days(z)
  { year: y.to_int(), month: m.to_byte(), day: d.to_byte() }
}

///|
pub fn[T : BloodNum] time_is_leap_num(year : T) -> Bool {
  time_is_leap(year.blood_to_i64())
}

///|
pub fn[Y : BloodNum, M : BloodNum] time_days_in_month_num(
  year : Y,
  month : M,
) -> Int {
  time_days_in_month(year.blood_to_i64(), month.blood_to_i32())
}

///|
pub fn[T : BloodNum] time_month_short(m : T) -> String {
  match m.blood_to_i32() {
    1 => "Jan"
    2 => "Feb"
    3 => "Mar"
    4 => "Apr"
    5 => "May"
    6 => "Jun"
    7 => "Jul"
    8 => "Aug"
    9 => "Sep"
    10 => "Oct"
    11 => "Nov"
    12 => "Dec"
    _ => ""
  }
}
