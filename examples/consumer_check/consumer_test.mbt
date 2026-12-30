///|
test "clean external consumer uses f4ah6o/heme/engine for eval, functions, exceptions, promises, GC, and dispose" {
  let eng = @engine.Engine::new()
  let ctx_a = eng.create_context()
  let ctx_b = eng.create_context()

  // 1. Eval + primitives + BigInt
  assert_eq(ctx_a.eval("1 + 2 * 3", filename="math.js"), @engine.JsValue::Number(7.0))
  assert_eq(
    ctx_a.eval("9007199254740993n * 2n", filename="big.js"),
    @engine.JsValue::BigInt("18014398509481986"),
  )
  assert_eq(ctx_a.eval("undefined"), @engine.JsValue::Undefined)
  assert_eq(ctx_a.eval("null"), @engine.JsValue::Null)
  assert_eq(ctx_a.eval("false"), @engine.JsValue::Boolean(false))

  // 2. Function calls (call_global and call_function with explicit this_arg)
  ignore(
    ctx_a.eval(
      "function mul(a, b) { return a * b; }\n" +
      "function readTag(prefix) { return prefix + ':' + this.label; }\n",
      filename="funcs.js",
    ),
  )
  assert_eq(
    ctx_a.call_global("mul", [@engine.JsValue::Number(6.0), @engine.JsValue::Number(7.0)]),
    @engine.JsValue::Number(42.0),
  )
  let obj = ctx_a.new_object()
  ctx_a.set_property(obj, "label", @engine.JsValue::String("heme"))
  let fn_handle = match ctx_a.get_global("readTag") {
    @engine.JsValue::Function(f) => f
    _ => abort("expected Function handle")
  }
  assert_eq(
    ctx_a.call_function(
      fn_handle,
      this_arg=@engine.JsValue::Object(obj),
      [@engine.JsValue::String("engine")],
    ),
    @engine.JsValue::String("engine:heme"),
  )
  ctx_a.release_handle(fn_handle)

  // 3. Context isolation + GC rooting survival
  ctx_a.set_global("hostObj", @engine.JsValue::Object(obj))
  assert_eq(ctx_b.eval("typeof hostObj"), @engine.JsValue::String("undefined"))
  let fetched = match ctx_a.eval("hostObj") {
    @engine.JsValue::Object(h) => h
    _ => abort("expected Object handle")
  }
  assert_true(ctx_a.same_handle(obj, fetched))
  ctx_a.collect_garbage()
  assert_eq(ctx_a.get_property(fetched, "label"), @engine.JsValue::String("heme"))
  ctx_a.release_handle(fetched)
  ctx_a.release_handle(obj)

  // 4. Promise + async/await microtask drain
  ignore(
    ctx_a.eval_and_drain(
      "var asyncOut = []; async function run(x) { const y = await Promise.resolve(x * 3); asyncOut.push(y); return y; } run(14);",
      filename="async.js",
    ),
  )
  let out_arr = match ctx_a.get_global("asyncOut") {
    @engine.JsValue::Array(h) => h
    _ => abort("expected Array handle")
  }
  assert_eq(ctx_a.array_length(out_arr), 1)
  assert_eq(ctx_a.array_get(out_arr, 0), @engine.JsValue::Number(42.0))
  ctx_a.release_handle(out_arr)

  // 5. Structured JS exception with filename & line
  let got_err = try {
    ignore(ctx_a.eval("\nthrow new TypeError('bad input');", filename="check.js"))
    false
  } catch {
    @engine.EngineError(e) =>
      e.kind == @engine.JsErrorKind::TypeError &&
      e.filename == "check.js" &&
      e.line == 2 &&
      e.message == "bad input"
  }
  assert_true(got_err)

  // 6. Dispose rejects subsequent operations
  ctx_a.dispose()
  assert_true(ctx_a.is_disposed())
  let disposed_err = try {
    ignore(ctx_a.eval("1 + 1"))
    false
  } catch {
    @engine.EngineError(e) => e.kind == @engine.JsErrorKind::DisposedError
  }
  assert_true(disposed_err)
  ctx_b.dispose()
}

///|
test "clean external consumer uses H2 host functions and async Promise owner queue" {
  let ctx = @engine.Context::new()
  assert_eq(ctx.eval("typeof $262"), @engine.JsValue::String("undefined"))

  let p_ref : Ref[@engine.DeferredPromise?] = { val: None }
  ctx.define_global_function("hostFetch", arity=1, fn(call) {
    let p = call.ctx.new_promise() catch {
      @engine.EngineError(e) => raise @engine.HostError::EngineFailure(e)
    }
    p_ref.val = Some(p)
    @engine.JsValue::Object(p.promise_handle())
  })

  ignore(ctx.eval_and_drain("var fetched = null; hostFetch('ok').then(v => { fetched = v; });"))
  let p = match p_ref.val {
    Some(dp) => dp
    None => abort("expected DeferredPromise")
  }
  assert_eq(ctx.enqueue_resolve(p, @engine.JsValue::String("payload-ok")), true)
  assert_eq(ctx.enqueue_resolve(p, @engine.JsValue::String("ignored")), false)
  assert_eq(ctx.drain_host_queue(), 1)
  assert_eq(ctx.eval("fetched"), @engine.JsValue::String("payload-ok"))
  ctx.release_promise(p)
  ctx.dispose()
}
