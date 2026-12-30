///|
/// Pure MoonBit stub types and shims for Blood `web.*` host interfaces.
pub(all) struct WebCause {
  mut epoch : UInt
  mut action : UInt
  mut response : UInt64
}

///|
pub(all) struct WebSyncHook {
  mut id : Int
}

///|
pub(all) struct WebHandle {
  mut ix : UInt
}

///|
pub(all) struct WebUnwrap {
  mut cls : UInt
  mut ix : UInt
}

///|
pub(all) struct WebBridge[P] {
  mut programs : Array[P]
  mut publishing_heap : UInt
  mut publishing_unit : UInt
}

///|
pub(all) struct WebHtmlApi[P] {
  mut bridge : WebBridge[P]
}

///|
pub(all) struct WebOptions {
  mut scripts : Bool
  mut memory_limit : UInt64
  mut timings : Bool
  mut random_seed : String
}

///|
pub(all) struct WebScriptCache {
  mut enabled : Bool
  mut trees : Array[UInt]
}

///|
pub(all) struct WebView {
  mut debug_evals : Bool
}

///|
pub(all) struct WebTools {
  mut recording_coverage : Bool
  mut coverage_epoch : UInt64
  mut language : String
  mut zone_name : String
}

///|
pub(all) struct WebBindings {
  mut realm : UInt
}

///|
pub impl BloodClone for WebBindings with blood_clone(self) {
  { realm: self.realm }
}

///|
pub(all) struct WebIo {
  mut waker : Int?
  mut seed : Array[Byte]
}

///|
pub impl BloodClone for WebIo with blood_clone(self) {
  { waker: self.waker, seed: self.seed.copy() }
}

///|
pub fn WebIo::now_ms(self : WebIo) -> Double {
  let _ = self
  0.0
}

///|
pub(all) struct WebClock {
  mut total : UInt64
}

///|
pub fn[T : BloodNum] WebClock::add(
  self : WebClock,
  _label : String,
  us : T,
) -> Unit {
  self.total = self.total + us.blood_to_u64()
}

///|
pub(open) trait WebDefault {
  web_default() -> Self
}

///|
pub impl WebDefault for Unit with web_default() {
  ()
}

///|
pub(all) struct WebChanges {
  mut truncated : Bool
}

///|
pub(all) struct WebHost[P, S] {
  mut id : Int
  mut html_api : WebHtmlApi[P]
  mut script_cache : S
  mut o : WebOptions
  mut cause : WebCause
  mut tools : WebTools
  mut observation : UInt
  mut observe : Bool
  mut view : WebView
  mut bindings : WebBindings
  mut slots : Array[UInt]
  mut dom : Array[UInt]
  mut io : WebIo
  mut events : Array[UInt]
  mut clock : WebClock
  mut at : UInt64
  mut changes : WebChanges
}

///|
pub fn[P, S : WebDefault] WebHost::offline() -> WebHost[P, S] {
  {
    id: 0,
    html_api: {
      bridge: { programs: [], publishing_heap: 0U, publishing_unit: 0U },
    },
    script_cache: WebDefault::web_default(),
    o: {
      scripts: false,
      memory_limit: 805_306_368UL,
      timings: false,
      random_seed: "",
    },
    cause: { epoch: 0U, action: 0U, response: 0UL },
    tools: {
      recording_coverage: false,
      coverage_epoch: 0UL,
      language: "",
      zone_name: "",
    },
    observation: 0U,
    observe: false,
    view: { debug_evals: false },
    bindings: { realm: 0U },
    slots: [],
    dom: [],
    io: { waker: None, seed: [] },
    events: [],
    clock: { total: 0UL },
    at: 0UL,
    changes: { truncated: false },
  }
}

///|
pub fn[P, S] WebHost::page_time_ms(self : WebHost[P, S]) -> Double {
  let _ = self
  0.0
}

///|
pub fn[P, S] WebHost::live_cause(
  self : WebHost[P, S],
  cause : WebCause,
) -> WebCause {
  let _ = self
  cause
}

///|
pub fn[P, S] WebHost::close(self : WebHost[P, S]) -> Unit {
  let _ = self
}

///|
pub fn html_encoding_name(label : String) -> String? {
  let s = text_ascii_lower(str_trim(label))
  match s {
    "utf-8"
    | "utf8"
    | "unicode-1-1-utf-8"
    | "unicode11utf8"
    | "unicode20utf8"
    | "x-unicode20utf8" => Some("utf-8")
    "utf-16le"
    | "utf-16"
    | "ucs-2"
    | "unicode"
    | "unicodefeff"
    | "csunicode"
    | "iso-10646-ucs-2" => Some("utf-16le")
    "utf-16be" | "unicodefffe" => Some("utf-16be")
    "windows-1252"
    | "latin1"
    | "iso-8859-1"
    | "iso8859-1"
    | "iso88591"
    | "iso_8859-1"
    | "iso_8859-1:1987"
    | "l1"
    | "cp1252"
    | "cp819"
    | "ibm819"
    | "ascii"
    | "us-ascii"
    | "ansi_x3.4-1968"
    | "x-cp1252" => Some("windows-1252")
    "iso-8859-2" | "latin2" | "l2" => Some("iso-8859-2")
    "windows-1250" | "cp1250" | "x-cp1250" => Some("windows-1250")
    "windows-1251" | "cp1251" | "x-cp1251" => Some("windows-1251")
    "shift_jis"
    | "shift-jis"
    | "sjis"
    | "ms_kanji"
    | "csshiftjis"
    | "ms932"
    | "x-sjis" => Some("shift_jis")
    "euc-jp" | "x-euc-jp" => Some("euc-jp")
    "euc-kr" | "ks_c_5601-1987" | "korean" => Some("euc-kr")
    "gbk" | "gb2312" | "gb_2312" | "chinese" | "x-gbk" => Some("gbk")
    "gb18030" => Some("gb18030")
    "big5" | "big5-hkscs" | "cn-big5" => Some("big5")
    "koi8-r" | "koi8" => Some("koi8-r")
    "macintosh" | "mac" | "x-mac-roman" => Some("macintosh")
    _ => None
  }
}

///|
let w1252_80_9f : FixedArray[Int] = [
  0x20AC, 0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6,
  0x2030, 0x0160, 0x2039, 0x0152, 0x008D, 0x017D, 0x008F, 0x0090, 0x2018,
  0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161,
  0x203A, 0x0153, 0x009D, 0x017E, 0x0178,
]

///|
pub fn[B : ToByteArray] html_decode(bytes : B, label : String) -> String {
  let bs = bytes.to_byte_array()
  let n = bs.length()
  let enc = match html_encoding_name(label) {
    Some(e) => e
    None => text_ascii_lower(str_trim(label))
  }
  if enc == "windows-1252" {
    let sb = StringBuilder()
    for i = 0; i < n; i = i + 1 {
      let b = bs[i].to_int()
      let cp = if b >= 0x80 && b <= 0x9F { w1252_80_9f[b - 0x80] } else { b }
      sb.write_char(Int::unsafe_to_char(cp))
    }
    return sb.to_string()
  }
  if enc == "utf-16le" || enc == "utf-16be" {
    let be = enc == "utf-16be"
    let sb = StringBuilder()
    let mut i = 0
    while i + 1 < n {
      let u = if be {
        (bs[i].to_int() << 8) | bs[i + 1].to_int()
      } else {
        bs[i].to_int() | (bs[i + 1].to_int() << 8)
      }
      i = i + 2
      if u >= 0xD800 && u <= 0xDBFF {
        if i + 1 < n {
          let lo = if be {
            (bs[i].to_int() << 8) | bs[i + 1].to_int()
          } else {
            bs[i].to_int() | (bs[i + 1].to_int() << 8)
          }
          if lo >= 0xDC00 && lo <= 0xDFFF {
            i = i + 2
            let cp = 0x10000 + (((u - 0xD800) << 10) | (lo - 0xDC00))
            sb.write_char(Int::unsafe_to_char(cp))
          } else {
            sb.write_char('\u{FFFD}')
          }
        } else {
          sb.write_char('\u{FFFD}')
        }
      } else if u >= 0xDC00 && u <= 0xDFFF {
        sb.write_char('\u{FFFD}')
      } else {
        sb.write_char(Int::unsafe_to_char(u))
      }
    }
    if i < n {
      sb.write_char('\u{FFFD}')
    }
    return sb.to_string()
  }
  let sb = StringBuilder()
  let mut i = 0UL
  let len = n.to_uint64()
  while i < len {
    try {
      let dec = bytes_decode_utf8_at(bs, i)
      sb.write_char(Int::unsafe_to_char(dec.c.reinterpret_as_int()))
      i = i + dec.len
    } catch {
      _ => {
        sb.write_char('\u{FFFD}')
        i = i + 1UL
      }
    }
  }
  sb.to_string()
}

///|
pub let web_cls_dom_exception : UInt = 1U

///|
pub fn[R, V] web_unwrap(_rt : R, _v : V) -> WebUnwrap {
  { cls: 0U, ix: 0U }
}

///|
pub fn[R, P, V] web_world_settle(_rt : R, _p : P, v : V) -> V {
  v
}

///|
pub fn[R, S] web_function_code(_rt : R, src : String, _safe : S) -> String {
  src
}

///|
pub fn[R] web_drop_wrappers(_rt : R) -> Unit {
  ()
}

///|
pub fn[R, T] web_eval_code(_rt : R, arg : T) -> T {
  arg
}

///|
pub fn[R] web_csp_eval(_rt : R) -> String? {
  None
}

///|
pub fn[R] web_muted_script(_rt : R) -> Bool {
  false
}

///|
pub fn[R, A, B] web_home_or(_rt : R, _x : A, fallback : B) -> B {
  fallback
}

///|
pub fn[R, O, I, T] web_node_projection(_rt : R, _o : O, _i : I) -> T {
  abort("web.node_projection")
}

///|
pub fn[R] web_mark_trees(_rt : R) -> Bool {
  false
}

///|
pub fn[R, V] web_is_trusted_script(_rt : R, _v : V) -> Bool {
  false
}

///|
pub fn[R, P] web_handled_rejection(_rt : R, _p : P) -> Unit {
  ()
}

///|
pub fn[R, F, A, T] web_all_call(_rt : R, _f : F, _a : A, fallback : T) -> T {
  fallback
}

///|
pub fn[R] web_dom_exception_name(_rt : R, _h : WebHandle) -> String {
  ""
}

///|
pub fn[R] web_dom_exception_message(_rt : R, _h : WebHandle) -> String {
  ""
}

///|
pub fn[R, A, C] web_made_since(_rt : R, _at : A, _clock : C) -> Bool {
  false
}

///|
pub fn[R, A] web_crosses(_rt : R, _realm : A) -> Bool {
  false
}

///|
pub fn[R, I, K, D] web_lazy_global(_rt : R, _ix : I, _k : K, d : D) -> D {
  d
}

///|
pub fn[R, A] web_free_binding(_rt : R, _at : A) -> Unit {
  ()
}

///|
pub fn[R, F, T, A, G, L, V] web_world_call(
  _rt : R,
  _f : F,
  _this : T,
  _args : A,
  _target : G,
  _realm : L,
) -> V {
  abort("web.world_call")
}

///|
pub fn[R, A] web_trace_binding(_rt : R, _at : A) -> Unit {
  ()
}

///|
pub fn[R, V, L] web_into_world(_rt : R, v : V, _realm : L) -> V {
  v
}
