///|
/// Embeddable Pure MoonBit JavaScript engine public API (`f4ah6o/heme/engine`).
///
/// This package hides all transpiled Blood JS engine internals behind an
/// idiomatic MoonBit API with typed values, GC-rooted handles, structured
/// errors, microtask draining, resource limits, and context isolation.

///|
pub fn engine_version() -> String {
  "0.1.0-h2"
}

///|
/// Install or clear a custom monotonic nanosecond clock provider for
/// wall-clock execution timeouts. Passing `None` restores the deterministic
/// Pure MoonBit poll counter.
pub fn set_clock_provider(provider : (() -> UInt64)?) -> Unit {
  @runtime.perf_set_clock(provider)
}

///|
#derive(Eq, Debug)
pub(all) struct EngineConfig {
  heap_limit_bytes : UInt64
  instruction_budget : UInt64
  timeout_ms : UInt64
  enable_console : Bool
}

///|
pub fn EngineConfig::default() -> EngineConfig {
  {
    heap_limit_bytes: 268_435_456UL,
    instruction_budget: 0UL,
    timeout_ms: 0UL,
    enable_console: true,
  }
}

///|
#derive(Eq, Debug)
pub(all) enum JsErrorKind {
  SyntaxError
  ReferenceError
  TypeError
  RangeError
  EvalError
  URIError
  AggregateError
  TimeoutError
  HeapLimitError
  DisposedError
  OwnerThreadError
  RuntimeError
}

///|
#derive(Eq, Debug)
pub(all) struct JsError {
  kind : JsErrorKind
  name : String
  message : String
  filename : String
  line : Int
  column : Int
  stack : String
}

///|
#derive(Eq, Debug)
pub suberror EngineError {
  EngineError(JsError)
}

///|
#derive(Eq, Debug)
pub(all) enum JsHandleKind {
  Object
  Array
  Function
  Symbol
  Exception
}

///|
#derive(Eq, Debug)
pub(all) struct JsHandle {
  context_id : Int
  id : Int
  generation : Int
  kind : JsHandleKind
}

///|
#derive(Eq, Debug)
pub(all) enum JsValue {
  Undefined
  Null
  Boolean(Bool)
  Number(Double)
  String(String)
  BigInt(String)
  Object(JsHandle)
  Array(JsHandle)
  Function(JsHandle)
  Symbol(JsHandle)
  Exception(JsHandle)
}

///|
#derive(Eq, Debug)
pub(all) enum ConsoleLevel {
  Log
  Info
  Warn
  Error
}

///|
#derive(Eq, Debug)
pub(all) struct ConsoleEntry {
  level : ConsoleLevel
  message : String
}

///|
pub struct Engine {
  config : EngineConfig
}

///|
pub fn Engine::new(config? : EngineConfig = EngineConfig::default()) -> Engine {
  { config, }
}

///|
pub fn Engine::create_context(self : Engine) -> Context {
  Context::new(config=self.config)
}

///|
let console_sinks : Map[Int, (ConsoleLevel, String) -> Unit] = Map([])

///|
let next_context_id : Ref[Int] = { val: 1 }

///|
struct RootSlot {
  mut root : @js.Root?
  mut generation : Int
}

///|
pub struct Context {
  id : Int
  rt : @js.Runtime
  owner_token : UInt64
  mut disposed : Bool
  mut dispose_pending : Bool
  mut in_call_depth : Int
  roots : Array[RootSlot]
  free_root_slots : Array[Int]
  console_entries : Array[ConsoleEntry]
  mut on_console : ((ConsoleLevel, String) -> Unit)?
  mut heap_limit_bytes : UInt64
  mut instruction_budget : UInt64
  mut timeout_ms : UInt64
  mut host_mod_id : UInt?
  mut host_str_mod_id : UInt?
  mut host_ctx_slot : Int?
  host_fns : Array[(HostCall) -> JsValue raise HostError]
  host_str_fns : Array[(String) -> String raise HostError]
  promises : Array[PromiseSlot]
  free_promise_slots : Array[Int]
  host_queue : Array[PendingSettlement]
}

///|
fn format_console_raw(rt : @js.Runtime, v : @js.Value) -> String {
  if v.is_undefined() {
    "undefined"
  } else if v.is_null() {
    "null"
  } else if v.is_bool() {
    if v.bits == @js.c_TRUE.bits {
      "true"
    } else {
      "false"
    }
  } else if v.is_string() {
    rt.to_utf8(v)
  } else if v.is_bigint() {
    rt.to_utf8(rt.bigint_to_string(v, 10U)) + "n"
  } else if v.is_number() {
    format_number(v.as_num())
  } else {
    try {
      rt.to_text(v)
    } catch {
      _ => "[Object]"
    }
  }
}

///|
fn console_mod(rt : @js.Runtime, id : UInt, base : UInt, argc : UInt) -> Bool {
  let ctx_id = (id >> 2).reinterpret_as_int()
  let lvl_bits = (id & 3U).reinterpret_as_int()
  let level = match lvl_bits {
    1 => ConsoleLevel::Info
    2 => ConsoleLevel::Warn
    3 => ConsoleLevel::Error
    _ => ConsoleLevel::Log
  }
  let a : @js.Args = { base, argc }
  let sb = StringBuilder()
  let mut i = 0U
  while i < argc {
    if i > 0U {
      sb.write_char(' ')
    }
    sb.write_string(format_console_raw(rt, rt.arg(a, i)))
    i = i + 1U
  }
  match console_sinks.get(ctx_id) {
    Some(sink) => sink(level, sb.to_string())
    None => ()
  }
  rt.ret = @js.c_UNDEFINED
  true
}

///|
fn Context::new_with_runtime(
  rt : @js.Runtime,
  config : EngineConfig,
) -> Context {
  let id = next_context_id.val
  next_context_id.val = id + 1
  if config.heap_limit_bytes > 0UL {
    rt.set_heap_limit(config.heap_limit_bytes)
  }
  let entries : Array[ConsoleEntry] = []
  let ctx : Context = {
    id,
    rt,
    owner_token: current_owner_token(),
    disposed: false,
    dispose_pending: false,
    in_call_depth: 0,
    roots: [],
    free_root_slots: [],
    console_entries: entries,
    on_console: None,
    heap_limit_bytes: config.heap_limit_bytes,
    instruction_budget: config.instruction_budget,
    timeout_ms: config.timeout_ms,
    host_mod_id: None,
    host_str_mod_id: None,
    host_ctx_slot: None,
    host_fns: [],
    host_str_fns: [],
    promises: [],
    free_promise_slots: [],
    host_queue: [],
  }
  if config.enable_console {
    console_sinks[id] = fn(level, message) {
      ctx.console_entries.push({ level, message })
      match ctx.on_console {
        Some(cb) => cb(level, message)
        None => ()
      }
    }
    let m = ctx.rt.add_mod({ f: console_mod })
    let cid = id.reinterpret_as_uint()
    let console_obj = ctx.rt.new_object()
    try {
      ctx.rt.set_str(
        console_obj,
        "log",
        ctx.rt.new_native(m, (cid << 2) | 0U, "log", 0U),
      )
      ctx.rt.set_str(
        console_obj,
        "info",
        ctx.rt.new_native(m, (cid << 2) | 1U, "info", 0U),
      )
      ctx.rt.set_str(
        console_obj,
        "warn",
        ctx.rt.new_native(m, (cid << 2) | 2U, "warn", 0U),
      )
      ctx.rt.set_str(
        console_obj,
        "error",
        ctx.rt.new_native(m, (cid << 2) | 3U, "error", 0U),
      )
    } catch {
      _ => ()
    }
    ctx.rt.define_global("console", console_obj)
  }
  ctx
}

///|
/// Create a new isolated JavaScript `Context` by cloning a pre-initialized
/// bootstrap `@js.Runtime` template (skipping repeated builtin installation
/// while deep-copying all mutable runtime state for strict isolation).
pub fn Context::new(
  config? : EngineConfig = EngineConfig::default(),
) -> Context {
  Context::new_with_runtime(clone_from_bootstrap_template(), config)
}

///|
/// Create a new isolated JavaScript `Context` from scratch without using the
/// bootstrap template snapshot (useful for cold-baseline benchmarking).
pub fn Context::new_cold(
  config? : EngineConfig = EngineConfig::default(),
) -> Context {
  Context::new_with_runtime(
    @js.Runtime::with_host(@runtime.WebHost::offline()),
    config,
  )
}

///|
pub fn Context::is_disposed(self : Context) -> Bool {
  self.disposed
}

///|
fn Context::finalize_dispose(self : Context) -> Unit {
  for i = 0; i < self.roots.length(); i = i + 1 {
    let slot = self.roots[i]
    match slot.root {
      Some(r) => {
        self.rt.unroot(r)
        slot.root = None
        slot.generation = slot.generation + 1
      }
      None => ()
    }
  }
  self.free_root_slots.clear()
  self.host_fns.clear()
  self.host_str_fns.clear()
  self.release_host_ctx_slot()
  self.promises.clear()
  self.free_promise_slots.clear()
  self.host_queue.clear()
  console_sinks.remove(self.id)
  self.on_console = None
  self.rt.close()
  self.dispose_pending = false
}

///|
pub fn Context::dispose(self : Context) -> Unit {
  if self.disposed || current_owner_token() != self.owner_token {
    return
  }
  self.disposed = true
  if self.in_call_depth > 0 {
    self.dispose_pending = true
    return
  }
  self.finalize_dispose()
}

///|
pub fn Context::active_handle_count(self : Context) -> Int {
  let mut n = 0
  for slot in self.roots {
    if slot.root is Some(_) {
      n = n + 1
    }
  }
  n
}

///|
pub fn Context::root_slot_capacity(self : Context) -> Int {
  self.roots.length()
}

///|
pub fn Context::set_console_handler(
  self : Context,
  handler : ((ConsoleLevel, String) -> Unit)?,
) -> Unit {
  self.on_console = handler
}

///|
pub fn Context::take_console_entries(self : Context) -> Array[ConsoleEntry] {
  let out = self.console_entries.copy()
  self.console_entries.clear()
  out
}

///|
pub fn Context::set_heap_limit(self : Context, bytes : UInt64) -> Unit {
  self.heap_limit_bytes = bytes
  if !self.disposed && bytes > 0UL {
    self.rt.set_heap_limit(bytes)
  }
}

///|
pub fn Context::set_instruction_budget(self : Context, ticks : UInt64) -> Unit {
  self.instruction_budget = ticks
}

///|
pub fn Context::set_timeout_ms(self : Context, ms : UInt64) -> Unit {
  self.timeout_ms = ms
}

///|
pub fn Context::collect_garbage(self : Context) -> Unit {
  if !self.disposed {
    self.rt.collect()
  }
}

///|
fn Context::ensure_owner_thread(self : Context) -> Unit raise EngineError {
  if current_owner_token() != self.owner_token {
    raise EngineError({
      kind: OwnerThreadError,
      name: "OwnerThreadError",
      message: "JavaScript context accessed from non-owner thread",
      filename: "<context>",
      line: 0,
      column: 0,
      stack: "",
    })
  }
}

///|
fn Context::ensure_alive(self : Context) -> Unit raise EngineError {
  if self.disposed {
    raise EngineError({
      kind: DisposedError,
      name: "DisposedError",
      message: "JavaScript context has been disposed",
      filename: "<context>",
      line: 0,
      column: 0,
      stack: "",
    })
  }
  self.ensure_owner_thread()
}

///|
fn Context::arm_limits(self : Context) -> Unit {
  if self.heap_limit_bytes > 0UL {
    self.rt.set_heap_limit(self.heap_limit_bytes)
  }
  if self.timeout_ms > 0UL {
    let now = @runtime.perf_now_ns()
    self.rt.set_deadline(now + self.timeout_ms * 1_000_000UL)
  } else if self.instruction_budget > 0UL {
    let now = @runtime.perf_now_ns()
    self.rt.set_deadline(now + self.instruction_budget * 100_000UL)
  } else {
    self.rt.set_deadline(0UL)
  }
}

///|
fn Context::begin_limits(self : Context) -> (Bool, (() -> UInt64)?) {
  let prev_clock = @runtime.perf_get_clock()
  let override_clock = self.timeout_ms == 0UL && self.instruction_budget > 0UL
  if override_clock {
    @runtime.perf_set_clock(None)
  }
  self.arm_limits()
  (override_clock, prev_clock)
}

///|
fn end_limits(guard_state : (Bool, (() -> UInt64)?)) -> Unit {
  let (override_clock, prev_clock) = guard_state
  if override_clock {
    @runtime.perf_set_clock(prev_clock)
  }
}

///|
fn Context::root_handle(
  self : Context,
  raw : @js.Value,
  kind : JsHandleKind,
) -> JsHandle {
  let r = self.rt.root(raw)
  match self.free_root_slots.pop() {
    Some(id) => {
      let slot = self.roots[id]
      slot.root = Some(r)
      { context_id: self.id, id, generation: slot.generation, kind }
    }
    None => {
      let id = self.roots.length()
      self.roots.push({ root: Some(r), generation: 1 })
      { context_id: self.id, id, generation: 1, kind }
    }
  }
}

///|
fn Context::resolve_handle(
  self : Context,
  handle : JsHandle,
) -> @js.Value raise EngineError {
  self.ensure_alive()
  if handle.context_id != self.id ||
    handle.id < 0 ||
    handle.id >= self.roots.length() {
    raise EngineError({
      kind: ReferenceError,
      name: "ReferenceError",
      message: "Invalid or foreign JsHandle",
      filename: "<handle>",
      line: 0,
      column: 0,
      stack: "",
    })
  }
  let slot = self.roots[handle.id]
  if slot.generation != handle.generation {
    raise EngineError({
      kind: ReferenceError,
      name: "ReferenceError",
      message: "JsHandle is stale or has been released",
      filename: "<handle>",
      line: 0,
      column: 0,
      stack: "",
    })
  }
  match slot.root {
    Some(r) => self.rt.rooted(r)
    None =>
      raise EngineError({
        kind: ReferenceError,
        name: "ReferenceError",
        message: "JsHandle has been released",
        filename: "<handle>",
        line: 0,
        column: 0,
        stack: "",
      })
  }
}

///|
pub fn Context::release_handle(self : Context, handle : JsHandle) -> Unit {
  if self.disposed {
    return
  }
  if handle.context_id == self.id &&
    handle.id >= 0 &&
    handle.id < self.roots.length() {
    let slot = self.roots[handle.id]
    if slot.generation == handle.generation {
      match slot.root {
        Some(r) => {
          self.rt.unroot(r)
          slot.root = None
          slot.generation = slot.generation + 1
          self.free_root_slots.push(handle.id)
        }
        None => ()
      }
    }
  }
}

///|
fn Context::release_value_if_handle(self : Context, v : JsValue) -> Unit {
  match v {
    Object(h) | Array(h) | Function(h) | Symbol(h) | Exception(h) =>
      self.release_handle(h)
    _ => ()
  }
}

///|
fn Context::from_raw(self : Context, v : @js.Value) -> JsValue {
  if v.is_undefined() {
    Undefined
  } else if v.is_null() {
    Null
  } else if v.is_bool() {
    Boolean(v.bits == @js.c_TRUE.bits)
  } else if v.is_number() {
    Number(v.as_num())
  } else if v.is_string() {
    String(self.rt.to_utf8(v))
  } else if v.is_bigint() {
    BigInt(self.rt.to_utf8(self.rt.bigint_to_string(v, 10U)))
  } else if v.is_symbol() {
    Symbol(self.root_handle(v, JsHandleKind::Symbol))
  } else if v.is_object() {
    let cls = self.rt.class_of(v)
    if cls == @js.CLASS_ERROR {
      Exception(self.root_handle(v, JsHandleKind::Exception))
    } else if cls == @js.CLASS_ARRAY {
      Array(self.root_handle(v, JsHandleKind::Array))
    } else if self.rt.is_callable(v) {
      Function(self.root_handle(v, JsHandleKind::Function))
    } else {
      Object(self.root_handle(v, JsHandleKind::Object))
    }
  } else {
    Undefined
  }
}

///|
fn parse_bigint_decimal(s : String) -> (Bool, Array[UInt64]) raise EngineError {
  let chars = s.to_array()
  let mut idx = 0
  let mut neg = false
  if idx < chars.length() && chars[idx] == '-' {
    neg = true
    idx = idx + 1
  } else if idx < chars.length() && chars[idx] == '+' {
    idx = idx + 1
  }
  if idx >= chars.length() {
    raise EngineError({
      kind: SyntaxError,
      name: "SyntaxError",
      message: "Invalid BigInt decimal string: " + s,
      filename: "<bigint>",
      line: 0,
      column: 0,
      stack: "",
    })
  }
  let limbs : Array[UInt64] = []
  while idx < chars.length() {
    let ch = chars[idx]
    let cp = ch.to_int()
    if cp < '0'.to_int() || cp > '9'.to_int() {
      raise EngineError({
        kind: SyntaxError,
        name: "SyntaxError",
        message: "Invalid BigInt decimal string: " + s,
        filename: "<bigint>",
        line: 0,
        column: 0,
        stack: "",
      })
    }
    let mut carry = (cp - '0'.to_int()).to_uint64()
    for i = 0; i < limbs.length(); i = i + 1 {
      let cur = limbs[i]
      let lo = cur & 0xffff_ffffUL
      let hi = cur >> 32
      let p_lo = lo * 10UL + carry
      let p_hi = hi * 10UL + (p_lo >> 32)
      limbs[i] = (p_lo & 0xffff_ffffUL) | ((p_hi & 0xffff_ffffUL) << 32)
      carry = p_hi >> 32
    }
    if carry > 0UL {
      limbs.push(carry)
    }
    idx = idx + 1
  }
  if limbs.length() == 0 {
    (false, [])
  } else {
    (neg, limbs)
  }
}

///|
fn Context::to_raw(self : Context, v : JsValue) -> @js.Value raise EngineError {
  match v {
    Undefined => @js.c_UNDEFINED
    Null => @js.c_NULL
    Boolean(b) => @js.Value::bool(b)
    Number(d) => @js.Value::num(d)
    String(s) => self.rt.str(s)
    BigInt(dec) => {
      let (neg, limbs) = parse_bigint_decimal(dec)
      self.rt.new_bigint(neg, limbs)
    }
    Object(h) | Array(h) | Function(h) | Symbol(h) | Exception(h) =>
      self.resolve_handle(h)
  }
}

///|
fn split_error_summary(summary : String) -> (String, String) {
  let chars = summary.to_array()
  let n = chars.length()
  let mut split_at = -1
  for i = 0; i + 1 < n; i = i + 1 {
    if chars[i] == ':' && chars[i + 1] == ' ' {
      split_at = i
      break
    }
  }
  if split_at < 0 {
    return (summary, "")
  }
  let name_sb = StringBuilder()
  for i = 0; i < split_at; i = i + 1 {
    name_sb.write_char(chars[i])
  }
  let msg_sb = StringBuilder()
  for i = split_at + 2; i < n; i = i + 1 {
    msg_sb.write_char(chars[i])
  }
  (name_sb.to_string(), msg_sb.to_string())
}

///|
fn unexpected_error(err : Error, filename : String) -> JsError {
  {
    kind: RuntimeError,
    name: "Error",
    message: err.to_string(),
    filename,
    line: 0,
    column: 0,
    stack: "",
  }
}

///|
fn classify_error_kind(name : String, message : String) -> JsErrorKind {
  if message.contains("timed out") || name.contains("timed out") {
    TimeoutError
  } else if message.contains("heap limit") || name.contains("heap limit") {
    HeapLimitError
  } else {
    match name {
      "SyntaxError" => SyntaxError
      "ReferenceError" => ReferenceError
      "TypeError" => TypeError
      "RangeError" => RangeError
      "EvalError" => EvalError
      "URIError" => URIError
      "AggregateError" => AggregateError
      _ => RuntimeError
    }
  }
}

///|
fn Context::extract_error(
  self : Context,
  thrown : @js.Value,
  default_file : String,
) -> JsError {
  let summary = self.rt.error_summary(thrown)
  let stack = self.rt.format_uncaught(thrown)
  let (name, message) = split_error_summary(summary)
  let kind = classify_error_kind(name, message)
  let (filename, line, column) = match self.rt.error_place(thrown) {
    Some((f, l, c)) =>
      (
        if f.length() > 0 { f } else { default_file },
        l.reinterpret_as_int(),
        c.reinterpret_as_int(),
      )
    None => (default_file, 0, 0)
  }
  { kind, name, message, filename, line, column, stack }
}

///|
fn Context::eval_armed(
  self : Context,
  source : String,
  filename : String,
) -> JsValue raise EngineError {
  try {
    let raw = self.rt.eval_script(source, filename)
    self.from_raw(raw)
  } catch {
    @js.Throw(v~) => raise EngineError(self.extract_error(v, filename))
    err => raise EngineError(unexpected_error(err, filename))
  }
}

///|
fn Context::drain_microtasks_armed(self : Context) -> Unit raise EngineError {
  try {
    self.rt.run_jobs()
  } catch {
    @js.Throw(v~) => raise EngineError(self.extract_error(v, "<microtask>"))
    err => raise EngineError(unexpected_error(err, "<microtask>"))
  }
}

///|
pub fn Context::eval(
  self : Context,
  source : String,
  filename? : String = "<eval>",
) -> JsValue raise EngineError {
  self.ensure_alive()
  let outermost = self.in_call_depth == 0
  let guard_state = if outermost {
    Some(self.begin_limits())
  } else {
    None
  }
  self.in_call_depth = self.in_call_depth + 1
  try {
    let v = self.eval_armed(source, filename)
    self.in_call_depth = self.in_call_depth - 1
    match guard_state {
      Some(gs) => end_limits(gs)
      None => ()
    }
    if self.in_call_depth == 0 && self.dispose_pending {
      self.finalize_dispose()
    }
    v
  } catch {
    EngineError(e) => {
      self.in_call_depth = self.in_call_depth - 1
      match guard_state {
        Some(gs) => end_limits(gs)
        None => ()
      }
      if self.in_call_depth == 0 && self.dispose_pending {
        self.finalize_dispose()
      }
      raise EngineError(e)
    }
  }
}

///|
pub fn Context::drain_microtasks(self : Context) -> Unit raise EngineError {
  self.ensure_alive()
  let outermost = self.in_call_depth == 0
  let guard_state = if outermost {
    Some(self.begin_limits())
  } else {
    None
  }
  self.in_call_depth = self.in_call_depth + 1
  try {
    self.drain_microtasks_armed()
    self.in_call_depth = self.in_call_depth - 1
    match guard_state {
      Some(gs) => end_limits(gs)
      None => ()
    }
    if self.in_call_depth == 0 && self.dispose_pending {
      self.finalize_dispose()
    }
  } catch {
    EngineError(e) => {
      self.in_call_depth = self.in_call_depth - 1
      match guard_state {
        Some(gs) => end_limits(gs)
        None => ()
      }
      if self.in_call_depth == 0 && self.dispose_pending {
        self.finalize_dispose()
      }
      raise EngineError(e)
    }
  }
}

///|
pub fn Context::eval_and_drain(
  self : Context,
  source : String,
  filename? : String = "<eval>",
) -> JsValue raise EngineError {
  self.ensure_alive()
  let outermost = self.in_call_depth == 0
  let guard_state = if outermost {
    Some(self.begin_limits())
  } else {
    None
  }
  self.in_call_depth = self.in_call_depth + 1
  try {
    let v = self.eval_armed(source, filename)
    if !self.disposed {
      self.drain_microtasks_armed()
    }
    self.in_call_depth = self.in_call_depth - 1
    match guard_state {
      Some(gs) => end_limits(gs)
      None => ()
    }
    if self.in_call_depth == 0 && self.dispose_pending {
      self.finalize_dispose()
    }
    v
  } catch {
    EngineError(e) => {
      self.in_call_depth = self.in_call_depth - 1
      match guard_state {
        Some(gs) => end_limits(gs)
        None => ()
      }
      if self.in_call_depth == 0 && self.dispose_pending {
        self.finalize_dispose()
      }
      raise EngineError(e)
    }
  }
}

///|
pub fn Context::get_global(
  self : Context,
  name : String,
) -> JsValue raise EngineError {
  self.ensure_alive()
  try {
    let g = self.rt.global()
    let raw = self.rt.get_str(g, name)
    self.from_raw(raw)
  } catch {
    @js.Throw(v~) => raise EngineError(self.extract_error(v, "<global>"))
    err => raise EngineError(unexpected_error(err, "<global>"))
  }
}

///|
pub fn Context::set_global(
  self : Context,
  name : String,
  value : JsValue,
) -> Unit raise EngineError {
  self.ensure_alive()
  let raw = self.to_raw(value)
  try {
    let g = self.rt.global()
    self.rt.set_str(g, name, raw)
  } catch {
    @js.Throw(v~) => raise EngineError(self.extract_error(v, "<global>"))
    err => raise EngineError(unexpected_error(err, "<global>"))
  }
}

///|
pub fn Context::call_function(
  self : Context,
  func : JsHandle,
  this_arg? : JsValue = Undefined,
  args : Array[JsValue],
) -> JsValue raise EngineError {
  self.ensure_alive()
  let f_raw = self.resolve_handle(func)
  if !self.rt.is_callable(f_raw) {
    raise EngineError({
      kind: TypeError,
      name: "TypeError",
      message: "JsHandle is not callable",
      filename: "<call>",
      line: 0,
      column: 0,
      stack: "",
    })
  }
  let this_raw = self.to_raw(this_arg)
  let raw_args : Array[@js.Value] = []
  for a in args {
    raw_args.push(self.to_raw(a))
  }
  let outermost = self.in_call_depth == 0
  let guard_state = if outermost {
    Some(self.begin_limits())
  } else {
    None
  }
  self.in_call_depth = self.in_call_depth + 1
  try {
    let res = self.rt.call(f_raw, this_raw, raw_args)
    let out = self.from_raw(res)
    self.in_call_depth = self.in_call_depth - 1
    match guard_state {
      Some(gs) => end_limits(gs)
      None => ()
    }
    if self.in_call_depth == 0 && self.dispose_pending {
      self.finalize_dispose()
    }
    out
  } catch {
    @js.Throw(v~) => {
      self.in_call_depth = self.in_call_depth - 1
      match guard_state {
        Some(gs) => end_limits(gs)
        None => ()
      }
      if self.in_call_depth == 0 && self.dispose_pending {
        self.finalize_dispose()
      }
      raise EngineError(self.extract_error(v, "<call>"))
    }
    err => {
      self.in_call_depth = self.in_call_depth - 1
      match guard_state {
        Some(gs) => end_limits(gs)
        None => ()
      }
      if self.in_call_depth == 0 && self.dispose_pending {
        self.finalize_dispose()
      }
      raise EngineError(unexpected_error(err, "<call>"))
    }
  }
}

///|
fn Context::raw_to_string_result(self : Context, v : @js.Value) -> String? {
  if v.is_undefined() {
    None
  } else if v.is_null() {
    Some("null")
  } else if v.is_bool() {
    Some(if v.bits == @js.c_TRUE.bits { "true" } else { "false" })
  } else if v.is_number() {
    Some(format_number(v.as_num()))
  } else if v.is_string() {
    Some(self.rt.to_utf8(v))
  } else {
    None
  }
}

///|
/// Call a JavaScript function with string arguments and return the primitive
/// result as a string without rooting it. Non-string primitive results are
/// converted to their JavaScript string form; objects, functions, symbols,
/// BigInts, and undefined yield None. The receiver is undefined (so
/// non-strict callees observe globalThis).
pub fn Context::call_function_str(
  self : Context,
  callee : JsHandle,
  args : Array[String],
) -> String? raise EngineError {
  self.ensure_alive()
  let f_raw = self.resolve_handle(callee)
  if !self.rt.is_callable(f_raw) {
    raise EngineError({
      kind: TypeError,
      name: "TypeError",
      message: "JsHandle is not callable",
      filename: "<call>",
      line: 0,
      column: 0,
      stack: "",
    })
  }
  let raw_args : Array[@js.Value] = []
  for a in args {
    raw_args.push(self.rt.str(a))
  }
  let outermost = self.in_call_depth == 0
  let guard_state = if outermost {
    Some(self.begin_limits())
  } else {
    None
  }
  self.in_call_depth = self.in_call_depth + 1
  try {
    let res = self.rt.call(f_raw, @js.c_UNDEFINED, raw_args)
    let out = self.raw_to_string_result(res)
    self.in_call_depth = self.in_call_depth - 1
    match guard_state {
      Some(gs) => end_limits(gs)
      None => ()
    }
    if self.in_call_depth == 0 && self.dispose_pending {
      self.finalize_dispose()
    }
    out
  } catch {
    @js.Throw(v~) => {
      self.in_call_depth = self.in_call_depth - 1
      match guard_state {
        Some(gs) => end_limits(gs)
        None => ()
      }
      if self.in_call_depth == 0 && self.dispose_pending {
        self.finalize_dispose()
      }
      raise EngineError(self.extract_error(v, "<call>"))
    }
    err => {
      self.in_call_depth = self.in_call_depth - 1
      match guard_state {
        Some(gs) => end_limits(gs)
        None => ()
      }
      if self.in_call_depth == 0 && self.dispose_pending {
        self.finalize_dispose()
      }
      raise EngineError(unexpected_error(err, "<call>"))
    }
  }
}

///|
pub fn Context::call_global(
  self : Context,
  name : String,
  args : Array[JsValue],
) -> JsValue raise EngineError {
  let gval = self.get_global(name)
  match gval {
    Function(f) =>
      try {
        let res = self.call_function(f, args)
        self.release_handle(f)
        res
      } catch {
        EngineError(e) => {
          self.release_handle(f)
          raise EngineError(e)
        }
      }
    other => {
      self.release_value_if_handle(other)
      raise EngineError({
        kind: TypeError,
        name: "TypeError",
        message: "Global '" + name + "' is not a function",
        filename: "<global>",
        line: 0,
        column: 0,
        stack: "",
      })
    }
  }
}

///|
pub fn Context::new_object(self : Context) -> JsHandle raise EngineError {
  self.ensure_alive()
  let obj = self.rt.new_object()
  self.root_handle(obj, JsHandleKind::Object)
}

///|
pub fn Context::new_array(
  self : Context,
  items : Array[JsValue],
) -> JsHandle raise EngineError {
  self.ensure_alive()
  let raw_items : Array[@js.Value] = []
  for it in items {
    raw_items.push(self.to_raw(it))
  }
  let arr = self.rt.new_array(raw_items)
  self.root_handle(arr, JsHandleKind::Array)
}

///|
pub fn Context::get_property(
  self : Context,
  handle : JsHandle,
  key : String,
) -> JsValue raise EngineError {
  let obj = self.resolve_handle(handle)
  try {
    let raw = self.rt.get_str(obj, key)
    self.from_raw(raw)
  } catch {
    @js.Throw(v~) => raise EngineError(self.extract_error(v, "<property>"))
    err => raise EngineError(unexpected_error(err, "<property>"))
  }
}

///|
pub fn Context::set_property(
  self : Context,
  handle : JsHandle,
  key : String,
  value : JsValue,
) -> Unit raise EngineError {
  let obj = self.resolve_handle(handle)
  let raw = self.to_raw(value)
  try {
    self.rt.set_str(obj, key, raw)
  } catch {
    @js.Throw(v~) => raise EngineError(self.extract_error(v, "<property>"))
    err => raise EngineError(unexpected_error(err, "<property>"))
  }
}

///|
pub fn Context::array_length(
  self : Context,
  handle : JsHandle,
) -> Int raise EngineError {
  let arr = self.resolve_handle(handle)
  if self.rt.class_of(arr) == @js.CLASS_ARRAY {
    self.rt.array_len(arr.ix()).reinterpret_as_int()
  } else {
    let len_val = self.get_property(handle, "length")
    match len_val {
      Number(n) => n.to_int()
      other => {
        self.release_value_if_handle(other)
        0
      }
    }
  }
}

///|
pub fn Context::array_get(
  self : Context,
  handle : JsHandle,
  index : Int,
) -> JsValue raise EngineError {
  let arr = self.resolve_handle(handle)
  try {
    let raw = self.rt.get(arr, @js.Key::index(index.reinterpret_as_uint()))
    self.from_raw(raw)
  } catch {
    @js.Throw(v~) => raise EngineError(self.extract_error(v, "<array>"))
    err => raise EngineError(unexpected_error(err, "<array>"))
  }
}

///|
pub fn Context::same_handle(
  self : Context,
  a : JsHandle,
  b : JsHandle,
) -> Bool raise EngineError {
  let va = self.resolve_handle(a)
  let vb = self.resolve_handle(b)
  self.rt.strict_eq(va, vb)
}

///|
fn format_number(d : Double) -> String {
  if d != d {
    "NaN"
  } else if d == @runtime.f64_infinity {
    "Infinity"
  } else if d == -@runtime.f64_infinity {
    "-Infinity"
  } else if @runtime.f64_to_bits(d) == 0x8000_0000_0000_0000UL {
    "-0"
  } else if d >= -9007199254740991.0 &&
    d <= 9007199254740991.0 &&
    d.to_int64().to_double() == d {
    d.to_int64().to_string()
  } else {
    d.to_string()
  }
}

///|
fn json_escape_str(s : String) -> String {
  let sb = StringBuilder()
  sb.write_char('"')
  for ch in s {
    match ch {
      '"' => sb.write_string("\\\"")
      '\\' => sb.write_string("\\\\")
      '\n' => sb.write_string("\\n")
      '\r' => sb.write_string("\\r")
      '\t' => sb.write_string("\\t")
      _ => {
        let cp = ch.to_int()
        if cp < 0x20 {
          let hex = "0123456789abcdef"
          sb.write_string("\\u00")
          sb.write_char(
            Int::unsafe_to_char(hex.code_unit_at((cp >> 4) & 0xf).to_int()),
          )
          sb.write_char(Int::unsafe_to_char(hex.code_unit_at(cp & 0xf).to_int()))
        } else {
          sb.write_char(ch)
        }
      }
    }
  }
  sb.write_char('"')
  sb.to_string()
}

///|
fn has_u64(arr : Array[UInt64], x : UInt64) -> Bool {
  for v in arr {
    if v == x {
      return true
    }
  }
  false
}

///|
fn Context::format_raw_depth(
  self : Context,
  v : @js.Value,
  ancestors : Array[UInt64],
  depth : Int,
) -> String {
  if v.is_undefined() {
    "undefined"
  } else if v.is_null() {
    "null"
  } else if v.is_bool() {
    if v.bits == @js.c_TRUE.bits {
      "true"
    } else {
      "false"
    }
  } else if v.is_number() {
    format_number(v.as_num())
  } else if v.is_string() {
    json_escape_str(self.rt.to_utf8(v))
  } else if v.is_bigint() {
    self.rt.to_utf8(self.rt.bigint_to_string(v, 10U)) + "n"
  } else if v.is_symbol() {
    try {
      self.rt.to_text(v)
    } catch {
      _ => "Symbol()"
    }
  } else if v.is_object() {
    let cls = self.rt.class_of(v)
    if cls == @js.CLASS_ERROR {
      return self.rt.error_summary(v)
    }
    if self.rt.is_callable(v) {
      return "[Function]"
    }
    if has_u64(ancestors, v.bits) {
      return "[Circular]"
    }
    if depth <= 0 {
      return if cls == @js.CLASS_ARRAY { "[Array]" } else { "[Object]" }
    }
    ancestors.push(v.bits)
    let out = if cls == @js.CLASS_ARRAY {
      let n = self.rt.array_len(v.ix()).reinterpret_as_int()
      let sb = StringBuilder()
      sb.write_char('[')
      for i = 0; i < n; i = i + 1 {
        if i > 0 {
          sb.write_string(", ")
        }
        let elem = try {
          self.rt.get(v, @js.Key::index(i.reinterpret_as_uint()))
        } catch {
          _ => @js.c_UNDEFINED
        }
        sb.write_string(self.format_raw_depth(elem, ancestors, depth - 1))
      }
      sb.write_char(']')
      sb.to_string()
    } else {
      let keys = try {
        self.rt.own_keys(v.ix())
      } catch {
        _ => []
      }
      let sb = StringBuilder()
      sb.write_string("{")
      let mut count = 0
      for k in keys {
        if k.is_symbol() {
          continue
        }
        if count > 0 {
          sb.write_string(", ")
        }
        let kname = self.rt.key_text(k)
        sb.write_string(kname)
        sb.write_string(": ")
        let pv = try {
          self.rt.get(v, k)
        } catch {
          _ => @js.c_UNDEFINED
        }
        sb.write_string(self.format_raw_depth(pv, ancestors, depth - 1))
        count = count + 1
      }
      sb.write_string("}")
      sb.to_string()
    }
    ignore(ancestors.pop())
    out
  } else {
    "undefined"
  }
}

///|
pub fn Context::format_value(
  self : Context,
  value : JsValue,
) -> String raise EngineError {
  self.ensure_alive()
  let raw = self.to_raw(value)
  let ancestors : Array[UInt64] = []
  self.format_raw_depth(raw, ancestors, 16)
}

///|
fn Context::raw_to_json_value(
  self : Context,
  v : @js.Value,
  ancestors : Array[UInt64],
  depth : Int,
) -> String {
  if v.is_undefined() {
    "{\"type\":\"undefined\"}"
  } else if v.is_null() {
    "{\"type\":\"null\",\"value\":null}"
  } else if v.is_bool() {
    let b = if v.bits == @js.c_TRUE.bits { "true" } else { "false" }
    "{\"type\":\"boolean\",\"value\":" + b + "}"
  } else if v.is_number() {
    let d = v.as_num()
    if d != d ||
      d == @runtime.f64_infinity ||
      d == -@runtime.f64_infinity ||
      @runtime.f64_to_bits(d) == 0x8000_0000_0000_0000UL {
      "{\"type\":\"number\",\"special\":" +
      json_escape_str(format_number(d)) +
      "}"
    } else {
      "{\"type\":\"number\",\"value\":" + format_number(d) + "}"
    }
  } else if v.is_string() {
    "{\"type\":\"string\",\"value\":" + json_escape_str(self.rt.to_utf8(v)) + "}"
  } else if v.is_bigint() {
    "{\"type\":\"bigint\",\"value\":" +
    json_escape_str(self.rt.to_utf8(self.rt.bigint_to_string(v, 10U))) +
    "}"
  } else if v.is_symbol() {
    let desc = try {
      self.rt.to_text(v)
    } catch {
      _ => "Symbol()"
    }
    "{\"type\":\"symbol\",\"value\":" + json_escape_str(desc) + "}"
  } else if v.is_object() {
    let cls = self.rt.class_of(v)
    if cls == @js.CLASS_ERROR {
      return "{\"type\":\"exception\",\"value\":" +
        json_escape_str(self.rt.error_summary(v)) +
        "}"
    }
    if self.rt.is_callable(v) {
      return "{\"type\":\"function\"}"
    }
    if has_u64(ancestors, v.bits) {
      return "{\"type\":\"circular\"}"
    }
    if depth <= 0 {
      return "{\"type\":\"truncated\"}"
    }
    ancestors.push(v.bits)
    let out = if cls == @js.CLASS_ARRAY {
      let n = self.rt.array_len(v.ix()).reinterpret_as_int()
      let sb = StringBuilder()
      sb.write_string("{\"type\":\"array\",\"value\":[")
      for i = 0; i < n; i = i + 1 {
        if i > 0 {
          sb.write_char(',')
        }
        let elem = try {
          self.rt.get(v, @js.Key::index(i.reinterpret_as_uint()))
        } catch {
          _ => @js.c_UNDEFINED
        }
        sb.write_string(self.raw_to_json_value(elem, ancestors, depth - 1))
      }
      sb.write_string("]}")
      sb.to_string()
    } else {
      let keys = try {
        self.rt.own_keys(v.ix())
      } catch {
        _ => []
      }
      let sb = StringBuilder()
      sb.write_string("{\"type\":\"object\",\"value\":{")
      let mut count = 0
      for k in keys {
        if k.is_symbol() {
          continue
        }
        if count > 0 {
          sb.write_char(',')
        }
        sb.write_string(json_escape_str(self.rt.key_text(k)))
        sb.write_char(':')
        let pv = try {
          self.rt.get(v, k)
        } catch {
          _ => @js.c_UNDEFINED
        }
        sb.write_string(self.raw_to_json_value(pv, ancestors, depth - 1))
        count = count + 1
      }
      sb.write_string("}}")
      sb.to_string()
    }
    ignore(ancestors.pop())
    out
  } else {
    "{\"type\":\"undefined\"}"
  }
}

///|
pub fn Context::to_json_string(
  self : Context,
  value : JsValue,
) -> String raise EngineError {
  self.ensure_alive()
  let raw = self.to_raw(value)
  let ancestors : Array[UInt64] = []
  self.raw_to_json_value(raw, ancestors, 16)
}
