///|
/// Cold-startup acceleration primitives for `f4ah6o/heme/engine` (Phase E5):
/// - Lazy pre-initialized bootstrap `@js.Runtime` template cloning via
///   `@js.copy_window` with explicit deep-copying of all mutable sub-tables
///   (`PropTable`/`Prop`, `Wasm_Realm`, `ExoticMod`) for strict context
///   isolation and zero hand edits to `generated/**`.
/// - `CompiledScript` parse-once / execute-many AST reuse via `@js_parse.parse`
///   and `@js.Runtime::eval_program`, sharing immutable AST arrays safely across
///   isolated `Context`s.

///|
let bootstrap_runtime_template : Ref[@js.Runtime?] = { val: None }

///|
let next_cloned_serial : Ref[UInt] = { val: 3U }

///|
fn alloc_cloned_serial() -> UInt {
  let s = next_cloned_serial.val
  next_cloned_serial.val = s + 2U
  s
}

///|
fn get_or_init_bootstrap_template() -> @js.Runtime {
  match bootstrap_runtime_template.val {
    Some(tmpl) => tmpl
    None => {
      let tmpl = @js.Runtime::with_host(@runtime.WebHost::offline())
      bootstrap_runtime_template.val = Some(tmpl)
      tmpl
    }
  }
}

///|
fn clone_from_bootstrap_template() -> @js.Runtime {
  let tmpl = get_or_init_bootstrap_template()
  let heaps : Array[@js.Runtime] = []
  if @js.copy_window(heaps, tmpl) && heaps.length() > 0 {
    let rt = heaps[0]
    // Deep-copy `tables` (`PropTable` + `Prop`), `wasm.realms`, and `exotic_mod`
    // because `@js.copy_window` performs a shallow `.copy()` on `tables` and
    // `wasm.realms`.
    rt.tables = rt.tables.map(fn(t) {
      @js.PropTable::{
        props: t.props.map(fn(p) { p._bmoon_copy() }),
        index: t.index.copy(),
        live: t.live,
        marked: t.marked,
      }
    })
    rt.wasm.realms = rt.wasm.realms.map(fn(r) { r.clone() })
    rt.exotic_mod = tmpl.exotic_mod.clone()
    rt.serial = alloc_cloned_serial()
    rt
  } else {
    @js.Runtime::with_host(@runtime.WebHost::offline())
  }
}

///|
/// Eagerly initialize the shared read-only bootstrap `@js.Runtime` template.
/// Calling this once before creating contexts makes subsequent `Context::new()`
/// calls skip builtin installation.
pub fn warm_bootstrap_template() -> Unit {
  ignore(get_or_init_bootstrap_template())
}

///|
/// An immutable, pre-parsed JavaScript script that can be evaluated across
/// multiple isolated `Context` instances without re-parsing the source text.
pub struct CompiledScript {
  priv program : @js_parse.Program
}

///|
/// Parse a JavaScript script once into a reusable `CompiledScript`.
/// Uses eager parsing (`lazy_: false`) so the parsed AST is complete and
/// read-only across all `Context` instances.
pub fn compile_script(
  source : String,
  filename? : String = "<eval>",
) -> CompiledScript raise EngineError {
  let tree = try {
    @js_parse.parse(
      @runtime.to_byte_array(source),
      @js_parse.Goal::Script,
      @js_parse.Options::{
        ..@js_parse.Options::_bmoon_default(),
        web_compat: true,
        lazy_: false,
      },
    )
  } catch {
    @js_parse.SyntaxError(message~, pos=_) =>
      raise EngineError({
        kind: SyntaxError,
        name: "SyntaxError",
        message,
        filename,
        line: 0,
        column: 0,
        stack: "",
      })
    err => raise EngineError(unexpected_error(err, filename))
  }
  { program: tree }
}

///|
fn Context::eval_compiled_armed(
  self : Context,
  script : CompiledScript,
  filename : String,
) -> JsValue raise EngineError {
  if self.rt.heap_limit > 0UL &&
    script.program.source.length().to_uint64() > self.rt.heap_limit {
    self.rt.terminated = true
    raise EngineError({
      kind: HeapLimitError,
      name: "RangeError",
      message: "JavaScript source exceeds heap limit",
      filename,
      line: 0,
      column: 0,
      stack: "",
    })
  }
  // Construct a fresh `Program` struct shell sharing the immutable AST arrays
  // with `spans: []` so neither `discard_body` (on uncaught throw) nor
  // `@js_parse.shed` (under GC pressure) can ever mutate `script.program`.
  let shell : @js_parse.Program = { ..script.program, spans: [] }
  try {
    let raw = self.rt.eval_program(shell, filename, true)
    self.from_raw(raw)
  } catch {
    @js.Throw(v~) => raise EngineError(self.extract_error(v, filename))
    err => raise EngineError(unexpected_error(err, filename))
  }
}

///|
/// Evaluate a pre-parsed `CompiledScript` in this `Context` with full timeout,
/// instruction-budget, owner-thread, and reentrant-dispose enforcement.
pub fn Context::eval_compiled(
  self : Context,
  script : CompiledScript,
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
    let v = self.eval_compiled_armed(script, filename)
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
