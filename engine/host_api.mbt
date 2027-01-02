///|
/// Host embedding extensions for `f4ah6o/heme/engine` (H2):
/// - Owner-thread enforcement (`set_owner_thread_provider`, `OwnerThreadError`)
/// - Host MoonBit function registration with receiver (`this_arg`), arguments,
///   JS exception propagation, GC-safe borrowed handle cleanup, and reentrancy
/// - Async `Promise` creation and single-resolution settlement via owner queue

///|
let owner_thread_provider : Ref[(() -> UInt64)?] = { val: None }

///|
/// Install or clear a custom owner-thread token provider.
/// Passing `None` restores the default single-threaded owner token (`0UL`).
pub fn set_owner_thread_provider(provider : (() -> UInt64)?) -> Unit {
  owner_thread_provider.val = provider
}

///|
fn current_owner_token() -> UInt64 {
  match owner_thread_provider.val {
    Some(f) => f()
    None => 0UL
  }
}

///|
pub fn Context::owner_token(self : Context) -> UInt64 {
  self.owner_token
}

///|
/// Dispose the context after verifying owner-thread access.
/// Raises `OwnerThreadError` if called from a non-owner thread.
pub fn Context::try_dispose(self : Context) -> Unit raise EngineError {
  self.ensure_owner_thread()
  self.dispose()
}

///|
/// Clone an existing `JsHandle` into a fresh independently GC-rooted handle.
/// Useful inside host callbacks when retaining a borrowed argument or `this`
/// handle beyond the callback return boundary.
pub fn Context::retain_handle(
  self : Context,
  handle : JsHandle,
) -> JsHandle raise EngineError {
  let raw = self.resolve_handle(handle)
  self.root_handle(raw, handle.kind)
}

///|
#derive(Eq, Debug)
pub(all) suberror HostError {
  ThrowError(JsErrorKind, String)
  ThrowValue(JsValue)
  EngineFailure(JsError)
}

///|
pub(all) struct HostCall {
  ctx : Context
  this_arg : JsValue
  args : Array[JsValue]
}

///|
fn error_kind_to_proto(kind : JsErrorKind) -> UInt {
  match kind {
    SyntaxError => @js.P_SYNTAX_ERROR
    ReferenceError => @js.P_REFERENCE_ERROR
    TypeError => @js.P_TYPE_ERROR
    RangeError => @js.P_RANGE_ERROR
    EvalError => @js.P_EVAL_ERROR
    URIError => @js.P_URI_ERROR
    AggregateError => @js.P_AGGREGATE_ERROR
    _ => @js.P_ERROR
  }
}

///|
fn collect_borrowed_handle(
  out : Array[JsHandle],
  val : JsValue,
) -> Unit {
  match val {
    Object(h) | Array(h) | Function(h) | Symbol(h) | Exception(h) =>
      out.push(h)
    _ => ()
  }
}

///|
fn Context::release_borrowed_handles(
  self : Context,
  handles : Array[JsHandle],
) -> Unit {
  for h in handles {
    self.release_handle(h)
  }
}

///|
fn Context::dispatch_host_fn(
  self : Context,
  rt : @js.Runtime,
  id : UInt,
  base : UInt,
  argc : UInt,
) -> Bool {
  if self.disposed {
    return rt.threw(
      rt.new_error(@js.P_ERROR, "JavaScript context has been disposed"),
    )
  }
  if current_owner_token() != self.owner_token {
    return rt.threw(
      rt.new_error(
        @js.P_ERROR,
        "JavaScript context accessed from non-owner thread",
      ),
    )
  }
  let idx = id.reinterpret_as_int()
  if idx < 0 || idx >= self.host_fns.length() {
    return rt.threw(
      rt.new_error(@js.P_TYPE_ERROR, "Invalid host function id"),
    )
  }
  let cb = self.host_fns[idx]
  let a : @js.Args = { base, argc }
  let borrowed : Array[JsHandle] = []
  let this_arg = self.from_raw(rt.this(a))
  collect_borrowed_handle(borrowed, this_arg)
  let args : Array[JsValue] = []
  let mut i = 0U
  while i < argc {
    let v = self.from_raw(rt.arg(a, i))
    collect_borrowed_handle(borrowed, v)
    args.push(v)
    i = i + 1U
  }
  self.in_call_depth = self.in_call_depth + 1
  try {
    let ret = cb({ ctx: self, this_arg, args })
    self.in_call_depth = self.in_call_depth - 1
    if self.disposed {
      self.release_borrowed_handles(borrowed)
      return rt.threw(
        rt.new_error(@js.P_ERROR, "JavaScript context has been disposed"),
      )
    }
    let raw_ret = try {
      self.to_raw(ret)
    } catch {
      EngineError(err) => {
        self.release_borrowed_handles(borrowed)
        return rt.threw(
          rt.new_error(error_kind_to_proto(err.kind), err.message),
        )
      }
    }
    self.release_borrowed_handles(borrowed)
    rt.ret = raw_ret
    true
  } catch {
    HostError::ThrowError(kind, message) => {
      self.in_call_depth = self.in_call_depth - 1
      self.release_borrowed_handles(borrowed)
      rt.threw(rt.new_error(error_kind_to_proto(kind), message))
    }
    HostError::ThrowValue(val) => {
      self.in_call_depth = self.in_call_depth - 1
      if self.disposed {
        self.release_borrowed_handles(borrowed)
        return rt.threw(
          rt.new_error(@js.P_ERROR, "JavaScript context has been disposed"),
        )
      }
      let raw_err = try {
        self.to_raw(val)
      } catch {
        EngineError(err) =>
          rt.new_error(error_kind_to_proto(err.kind), err.message)
      }
      self.release_borrowed_handles(borrowed)
      rt.threw(raw_err)
    }
    HostError::EngineFailure(err) => {
      self.in_call_depth = self.in_call_depth - 1
      self.release_borrowed_handles(borrowed)
      rt.threw(rt.new_error(error_kind_to_proto(err.kind), err.message))
    }
  }
}

///|
fn Context::format_string_arg(self : Context, v : @js.Value) -> String {
  if v.is_string() {
    self.rt.to_utf8(v)
  } else if v.is_undefined() {
    ""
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
  } else {
    self.format_raw_depth(v, [], 16)
  }
}

///|
/// Zero-root string dispatch: converts the first argument directly from the
/// runtime stack without creating handles, this, or borrowed arrays.
fn Context::dispatch_host_string_fn(
  self : Context,
  rt : @js.Runtime,
  id : UInt,
  base : UInt,
  argc : UInt,
) -> Bool {
  if self.disposed {
    return rt.threw(
      rt.new_error(@js.P_ERROR, "JavaScript context has been disposed"),
    )
  }
  if current_owner_token() != self.owner_token {
    return rt.threw(
      rt.new_error(
        @js.P_ERROR,
        "JavaScript context accessed from non-owner thread",
      ),
    )
  }
  let idx = id.reinterpret_as_int()
  if idx < 0 || idx >= self.host_str_fns.length() {
    return rt.threw(
      rt.new_error(@js.P_TYPE_ERROR, "Invalid host function id"),
    )
  }
  let cb = self.host_str_fns[idx]
  let arg = if argc == 0U {
    ""
  } else {
    let a : @js.Args = { base, argc }
    self.format_string_arg(rt.arg(a, 0U))
  }
  self.in_call_depth = self.in_call_depth + 1
  try {
    let result = cb(arg)
    self.in_call_depth = self.in_call_depth - 1
    if self.disposed {
      return rt.threw(
        rt.new_error(@js.P_ERROR, "JavaScript context has been disposed"),
      )
    }
    rt.ret = rt.str(result)
    true
  } catch {
    HostError::ThrowError(kind, message) => {
      self.in_call_depth = self.in_call_depth - 1
      rt.threw(rt.new_error(error_kind_to_proto(kind), message))
    }
    HostError::ThrowValue(val) => {
      self.in_call_depth = self.in_call_depth - 1
      if self.disposed {
        return rt.threw(
          rt.new_error(@js.P_ERROR, "JavaScript context has been disposed"),
        )
      }
      let raw_err = try {
        self.to_raw(val)
      } catch {
        EngineError(err) =>
          rt.new_error(error_kind_to_proto(err.kind), err.message)
      }
      rt.threw(raw_err)
    }
    HostError::EngineFailure(err) => {
      self.in_call_depth = self.in_call_depth - 1
      rt.threw(rt.new_error(error_kind_to_proto(err.kind), err.message))
    }
  }
}

///|
let host_ctx_slots : Array[Context?] = []

///|
let free_host_ctx_slots : Array[Int] = []

///|
/// Number of live `Context` instances currently registered for host function
/// dispatch (drops to 0 once disposed).
pub fn active_host_context_count() -> Int {
  let mut n = 0
  for slot in host_ctx_slots {
    if slot is Some(_) {
      n = n + 1
    }
  }
  n
}

///|
/// High-water slot capacity of the global host-function context registry.
pub fn host_context_slot_capacity() -> Int {
  host_ctx_slots.length()
}

///|
/// Top-level non-capturing dispatch shim for `@js.Runtime::add_mod`.
/// Avoids a MoonBit native RC cycle (`Context -> Runtime -> mods -> Context`)
/// so disposing and dropping a `Context` immediately frees the entire JS heap.
///
/// The host context slot and unique `Context.id` are stored in the native
/// function's hidden state slots (`new_native_with`) because `native_cell`
/// truncates `id` to 16 bits (`0..65535`). Checking `ctx.id == expected_ctx_id`
/// also guards against stale native functions dispatching into a recycled slot.
fn host_fn_mod(
  rt : @js.Runtime,
  id : UInt,
  base : UInt,
  argc : UInt,
) -> Bool {
  let callee = rt.callee({ base, argc })
  let slot_val = rt.hidden(callee, 2U)
  let ctx_id_val = rt.hidden(callee, 3U)
  if !slot_val.is_int() || !ctx_id_val.is_int() {
    return rt.threw(
      rt.new_error(@js.P_ERROR, "JavaScript context has been disposed"),
    )
  }
  let slot_id = slot_val.as_int()
  let expected_ctx_id = ctx_id_val.as_int()
  if slot_id < 0 || slot_id >= host_ctx_slots.length() {
    return rt.threw(
      rt.new_error(@js.P_ERROR, "JavaScript context has been disposed"),
    )
  }
  match host_ctx_slots[slot_id] {
    Some(ctx) =>
      if ctx.id != expected_ctx_id {
        rt.threw(
          rt.new_error(@js.P_ERROR, "JavaScript context has been disposed"),
        )
      } else {
        ctx.dispatch_host_fn(rt, id, base, argc)
      }
    None =>
      rt.threw(
        rt.new_error(@js.P_ERROR, "JavaScript context has been disposed"),
      )
  }
}

///|
/// Top-level non-capturing dispatch shim for zero-root host string functions.
/// Mirrors host_fn_mod: the context slot and unique Context.id live in the
/// native function's hidden state slots, so the Context -> Runtime -> mods
/// path never captures the Context.
fn host_str_fn_mod(
  rt : @js.Runtime,
  id : UInt,
  base : UInt,
  argc : UInt,
) -> Bool {
  let callee = rt.callee({ base, argc })
  let slot_val = rt.hidden(callee, 2U)
  let ctx_id_val = rt.hidden(callee, 3U)
  if !slot_val.is_int() || !ctx_id_val.is_int() {
    return rt.threw(
      rt.new_error(@js.P_ERROR, "JavaScript context has been disposed"),
    )
  }
  let slot_id = slot_val.as_int()
  let expected_ctx_id = ctx_id_val.as_int()
  if slot_id < 0 || slot_id >= host_ctx_slots.length() {
    return rt.threw(
      rt.new_error(@js.P_ERROR, "JavaScript context has been disposed"),
    )
  }
  match host_ctx_slots[slot_id] {
    Some(ctx) =>
      if ctx.id != expected_ctx_id {
        rt.threw(
          rt.new_error(@js.P_ERROR, "JavaScript context has been disposed"),
        )
      } else {
        ctx.dispatch_host_string_fn(rt, id, base, argc)
      }
    None =>
      rt.threw(
        rt.new_error(@js.P_ERROR, "JavaScript context has been disposed"),
      )
  }
}

///|
fn Context::release_host_ctx_slot(self : Context) -> Unit {
  match self.host_ctx_slot {
    Some(slot_id) => {
      if slot_id >= 0 && slot_id < host_ctx_slots.length() {
        host_ctx_slots[slot_id] = None
        free_host_ctx_slots.push(slot_id)
      }
      self.host_ctx_slot = None
      self.host_mod_id = None
    }
    None => ()
  }
  self.host_str_mod_id = None
}

///|
fn Context::ensure_host_mod(self : Context) -> (UInt, Int) {
  let slot_id = match self.host_ctx_slot {
    Some(id) => id
    None => {
      let id = match free_host_ctx_slots.pop() {
        Some(id) => {
          host_ctx_slots[id] = Some(self)
          id
        }
        None => {
          let id = host_ctx_slots.length()
          host_ctx_slots.push(Some(self))
          id
        }
      }
      self.host_ctx_slot = Some(id)
      id
    }
  }
  match self.host_mod_id {
    Some(m) => (m, slot_id)
    None => {
      let m = self.rt.add_mod({ f: host_fn_mod })
      self.host_mod_id = Some(m)
      (m, slot_id)
    }
  }
}

///|
fn Context::ensure_host_str_mod(self : Context) -> (UInt, Int) {
  let slot_id = match self.host_ctx_slot {
    Some(id) => id
    None => {
      let id = match free_host_ctx_slots.pop() {
        Some(id) => {
          host_ctx_slots[id] = Some(self)
          id
        }
        None => {
          let id = host_ctx_slots.length()
          host_ctx_slots.push(Some(self))
          id
        }
      }
      self.host_ctx_slot = Some(id)
      id
    }
  }
  match self.host_str_mod_id {
    Some(m) => (m, slot_id)
    None => {
      let m = self.rt.add_mod({ f: host_str_fn_mod })
      self.host_str_mod_id = Some(m)
      (m, slot_id)
    }
  }
}

///|
/// Register a MoonBit host function callable from JavaScript and return its
/// GC-rooted `JsHandle`.
///
/// Arguments (`call.args`) and receiver (`call.this_arg`) handles passed to
/// `callback` are scoped to the call and automatically released after the
/// callback returns; call `ctx.retain_handle(h)` to keep a handle beyond the
/// call boundary.
pub fn Context::new_function(
  self : Context,
  name : String,
  arity? : Int = 0,
  callback : (HostCall) -> JsValue raise HostError,
) -> JsHandle raise EngineError {
  self.ensure_alive()
  let idx = self.host_fns.length()
  if idx >= 65536 {
    raise EngineError({
      kind: RangeError,
      name: "RangeError",
      message: "Host function table capacity exceeded (max 65536 per context)",
      filename: "<host>",
      line: 0,
      column: 0,
      stack: "",
    })
  }
  let (m, slot_id) = self.ensure_host_mod()
  self.host_fns.push(callback)
  let safe_arity = if arity < 0 { 0U } else { arity.reinterpret_as_uint() }
  let raw_fn = self.rt.new_native_with(
    m,
    idx.reinterpret_as_uint(),
    name,
    safe_arity,
    [@js.Value::int(slot_id), @js.Value::int(self.id)],
  )
  self.root_handle(raw_fn, JsHandleKind::Function)
}

///|
/// Convenience helper: register a MoonBit host function directly on `globalThis`
/// without leaking a MoonBit root handle.
pub fn Context::define_global_function(
  self : Context,
  name : String,
  arity? : Int = 0,
  callback : (HostCall) -> JsValue raise HostError,
) -> Unit raise EngineError {
  let h = self.new_function(name, arity~, callback)
  try {
    self.set_global(name, Function(h))
    self.release_handle(h)
  } catch {
    EngineError(e) => {
      self.release_handle(h)
      raise EngineError(e)
    }
  }
}

///|
/// Register a zero-root host function (String) -> String as a global function
/// of arity 1. The function receives its first argument converted to a string
/// (missing arguments become "") and returns a JS string. The temporary root
/// handle used for installation is released before returning.
pub fn Context::register_host_string_fn(
  self : Context,
  name : String,
  callback : (String) -> String raise HostError,
) -> Unit raise EngineError {
  self.ensure_alive()
  let idx = self.host_str_fns.length()
  if idx >= 65536 {
    raise EngineError({
      kind: RangeError,
      name: "RangeError",
      message: "Host string function table capacity exceeded (max 65536 per context)",
      filename: "<host>",
      line: 0,
      column: 0,
      stack: "",
    })
  }
  let (m, slot_id) = self.ensure_host_str_mod()
  self.host_str_fns.push(callback)
  let raw_fn = self.rt.new_native_with(
    m,
    idx.reinterpret_as_uint(),
    name,
    1U,
    [@js.Value::int(slot_id), @js.Value::int(self.id)],
  )
  let h = self.root_handle(raw_fn, JsHandleKind::Function)
  try {
    self.set_global(name, Function(h))
    self.release_handle(h)
  } catch {
    EngineError(e) => {
      self.release_handle(h)
      raise EngineError(e)
    }
  }
}

///|
struct PromiseSlot {
  mut handle : JsHandle?
  mut generation : Int
  mut queued : Bool
  mut settled : Bool
}

///|
struct PendingSettlement {
  promise_id : Int
  generation : Int
  is_reject : Bool
  value : JsValue
}

///|
#derive(Eq, Debug)
pub(all) struct DeferredPromise {
  context_id : Int
  id : Int
  generation : Int
  handle : JsHandle
}

///|
pub fn DeferredPromise::promise_handle(self : DeferredPromise) -> JsHandle {
  self.handle
}

///|
/// Create a new JavaScript `Promise` owned by this `Context` that can be
/// settled at most once via the owner-thread settlement queue.
pub fn Context::new_promise(
  self : Context,
) -> DeferredPromise raise EngineError {
  self.ensure_alive()
  let raw_p = self.rt.new_promise()
  let handle = self.root_handle(raw_p, JsHandleKind::Object)
  match self.free_promise_slots.pop() {
    Some(id) => {
      let slot = self.promises[id]
      slot.handle = Some(handle)
      slot.queued = false
      slot.settled = false
      { context_id: self.id, id, generation: slot.generation, handle }
    }
    None => {
      let id = self.promises.length()
      self.promises.push({
        handle: Some(handle),
        generation: 1,
        queued: false,
        settled: false,
      })
      { context_id: self.id, id, generation: 1, handle }
    }
  }
}

///|
fn Context::validate_promise_slot(
  self : Context,
  promise : DeferredPromise,
) -> PromiseSlot raise EngineError {
  if self.disposed {
    raise EngineError({
      kind: DisposedError,
      name: "DisposedError",
      message: "JavaScript context has been disposed",
      filename: "<promise>",
      line: 0,
      column: 0,
      stack: "",
    })
  }
  if promise.context_id != self.id ||
    promise.id < 0 ||
    promise.id >= self.promises.length() {
    raise EngineError({
      kind: ReferenceError,
      name: "ReferenceError",
      message: "Invalid or foreign DeferredPromise",
      filename: "<promise>",
      line: 0,
      column: 0,
      stack: "",
    })
  }
  let slot = self.promises[promise.id]
  if slot.generation != promise.generation || slot.handle is None {
    raise EngineError({
      kind: ReferenceError,
      name: "ReferenceError",
      message: "DeferredPromise is stale or has been released",
      filename: "<promise>",
      line: 0,
      column: 0,
      stack: "",
    })
  }
  slot
}

///|
fn Context::enqueue_settlement(
  self : Context,
  promise : DeferredPromise,
  is_reject : Bool,
  value : JsValue,
) -> Bool raise EngineError {
  let slot = self.validate_promise_slot(promise)
  match value {
    Object(h) | Array(h) | Function(h) | Symbol(h) | Exception(h) =>
      if h.context_id != self.id {
        raise EngineError({
          kind: ReferenceError,
          name: "ReferenceError",
          message: "Foreign JsHandle cannot settle DeferredPromise",
          filename: "<promise>",
          line: 0,
          column: 0,
          stack: "",
        })
      }
    _ => ()
  }
  if slot.settled || slot.queued {
    return false
  }
  slot.queued = true
  self.host_queue.push({
    promise_id: promise.id,
    generation: promise.generation,
    is_reject,
    value,
  })
  true
}

///|
/// Enqueue a Promise fulfillment onto the context's owner queue.
/// Returns `true` if enqueued, or `false` if the promise was already queued or
/// settled (enforcing single-resolution). Safe to call before draining on the
/// owner thread without touching `@js.Runtime`.
pub fn Context::enqueue_resolve(
  self : Context,
  promise : DeferredPromise,
  value : JsValue,
) -> Bool raise EngineError {
  self.enqueue_settlement(promise, false, value)
}

///|
/// Enqueue a Promise rejection onto the context's owner queue.
/// Returns `true` if enqueued, or `false` if the promise was already queued or
/// settled (enforcing single-resolution).
pub fn Context::enqueue_reject(
  self : Context,
  promise : DeferredPromise,
  reason : JsValue,
) -> Bool raise EngineError {
  self.enqueue_settlement(promise, true, reason)
}

///|
pub fn Context::pending_host_queue_len(self : Context) -> Int {
  self.host_queue.length()
}

///|
pub fn Context::is_promise_settled(
  self : Context,
  promise : DeferredPromise,
) -> Bool raise EngineError {
  self.ensure_alive()
  let slot = self.validate_promise_slot(promise)
  slot.settled
}

///|
/// Drain all pending Promise settlements on the owner thread in FIFO order and
/// run JavaScript microtasks. Returns the number of promises settled.
pub fn Context::drain_host_queue(self : Context) -> Int raise EngineError {
  self.ensure_alive()
  let mut settled_count = 0
  while !self.disposed && self.host_queue.length() > 0 {
    let batch = self.host_queue.copy()
    self.host_queue.clear()
    for item in batch {
      if self.disposed {
        break
      }
      if item.promise_id < 0 || item.promise_id >= self.promises.length() {
        continue
      }
      let slot = self.promises[item.promise_id]
      if slot.generation != item.generation || slot.settled {
        continue
      }
      match slot.handle {
        Some(h) => {
          let p_raw = self.resolve_handle(h)
          let v_raw = self.to_raw(item.value)
          slot.settled = true
          if item.is_reject {
            self.rt.reject(p_raw, v_raw)
          } else {
            self.rt.resolve(p_raw, v_raw)
          }
          settled_count = settled_count + 1
        }
        None => ()
      }
    }
    if !self.disposed {
      self.drain_microtasks()
    }
  }
  settled_count
}

///|
/// Convenience owner-thread helper: enqueue fulfillment and drain host queue
/// and microtasks. Returns `false` if already queued or settled.
pub fn Context::resolve_promise(
  self : Context,
  promise : DeferredPromise,
  value : JsValue,
) -> Bool raise EngineError {
  self.ensure_alive()
  let enqueued = self.enqueue_resolve(promise, value)
  if enqueued {
    ignore(self.drain_host_queue())
  }
  enqueued
}

///|
/// Convenience owner-thread helper: enqueue rejection and drain host queue and
/// microtasks. Returns `false` if already queued or settled.
pub fn Context::reject_promise(
  self : Context,
  promise : DeferredPromise,
  reason : JsValue,
) -> Bool raise EngineError {
  self.ensure_alive()
  let enqueued = self.enqueue_reject(promise, reason)
  if enqueued {
    ignore(self.drain_host_queue())
  }
  enqueued
}

///|
/// Release the GC root for a `DeferredPromise` and invalidate its slot.
pub fn Context::release_promise(
  self : Context,
  promise : DeferredPromise,
) -> Unit {
  if self.disposed {
    return
  }
  if promise.context_id == self.id &&
    promise.id >= 0 &&
    promise.id < self.promises.length() {
    let slot = self.promises[promise.id]
    if slot.generation == promise.generation {
      match slot.handle {
        Some(h) => {
          self.release_handle(h)
          slot.handle = None
          slot.generation = slot.generation + 1
          slot.queued = false
          slot.settled = false
          self.free_promise_slots.push(promise.id)
        }
        None => ()
      }
    }
  }
}
