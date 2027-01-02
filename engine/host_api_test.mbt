///|
test "H2 host function registration: receiver, args, return, and JS exception propagation" {
  let ctx = Context::new()

  // 1. Receiver (`this_arg`) + arguments + return value
  let method_fn = ctx.new_function("scaleAndTag", arity=2, fn(call) {
    let prefix = match call.this_arg {
      Object(h) => {
        let prop = call.ctx.get_property(h, "tag") catch {
          EngineError(e) => raise HostError::EngineFailure(e)
        }
        match prop {
          String(s) => s
          Object(ph) | Array(ph) | Function(ph) | Symbol(ph) | Exception(ph) => {
            call.ctx.release_handle(ph)
            "none"
          }
          _ => "none"
        }
      }
      _ => "unbound"
    }
    let a = match call.args.get(0) {
      Some(Number(n)) => n
      _ => 0.0
    }
    let b = match call.args.get(1) {
      Some(Number(n)) => n
      _ => 1.0
    }
    String(prefix + ":" + (a * b).to_int().to_string())
  })
  let obj = ctx.new_object()
  ctx.set_property(obj, "tag", String("heme"))
  ctx.set_property(obj, "compute", Function(method_fn))
  ctx.set_global("hostObj", Object(obj))
  ctx.release_handle(method_fn)
  ctx.release_handle(obj)

  assert_eq(ctx.eval("hostObj.compute(6, 7)"), String("heme:42"))
  assert_eq(
    ctx.eval("hostObj.compute.call({ tag: 'custom' }, 3, 9)"),
    String("custom:27"),
  )
  assert_eq(
    ctx.eval("const f = hostObj.compute; f(2, 5)"),
    String("unbound:10"),
  )
  assert_eq(ctx.eval("hostObj.compute.length"), Number(2.0))
  assert_eq(ctx.eval("hostObj.compute.name"), String("scaleAndTag"))

  // Returning borrowed `this_arg` or `args[0]` directly works without stale handle
  ctx.define_global_function("echoArg0", arity=1, fn(call) {
    match call.args.get(0) {
      Some(v) => v
      None => Undefined
    }
  })
  assert_eq(
    ctx.eval("const o = { k: 99 }; echoArg0(o) === o"),
    Boolean(true),
  )

  // 2. HostError::ThrowError propagates as real JS Error instance catchable in JS
  ctx.define_global_function("mustBePositive", arity=1, fn(call) {
    match call.args.get(0) {
      Some(Number(n)) =>
        if n <= 0.0 {
          raise HostError::ThrowError(RangeError, "value must be positive")
        } else {
          Number(n)
        }
      _ => raise HostError::ThrowError(TypeError, "expected number")
    }
  })
  assert_eq(
    ctx.eval(
      "(() => { try { mustBePositive('x'); return 'no-throw'; } catch (e) { return (e instanceof TypeError) + ':' + e.message; } })()",
    ),
    String("true:expected number"),
  )
  assert_eq(
    ctx.eval(
      "(() => { try { mustBePositive(-5); return 'no-throw'; } catch (e) { return (e instanceof RangeError) + ':' + e.message; } })()",
    ),
    String("true:value must be positive"),
  )

  // Uncaught host error surfaces as structured EngineError
  let uncaught_ok = try {
    ignore(ctx.eval("mustBePositive(-1)", filename="host_throw.js"))
    false
  } catch {
    EngineError(e) =>
      e.kind == RangeError && e.message == "value must be positive"
  }
  assert_true(uncaught_ok)

  // 3. HostError::ThrowValue propagates arbitrary JS values
  ctx.define_global_function("throwRaw", fn(_call) {
    raise HostError::ThrowValue(String("raw-host-sentinel"))
  })
  assert_eq(
    ctx.eval(
      "(() => { try { throwRaw(); } catch (e) { return e; } })()",
    ),
    String("raw-host-sentinel"),
  )

  ctx.dispose()
}

///|
test "H2 invalid/foreign/stale JsHandle and non-function call rejection" {
  let ctx_a = Context::new()
  let ctx_b = Context::new()

  let obj_a = ctx_a.new_object()
  ctx_a.set_property(obj_a, "v", Number(1.0))

  // Foreign handle rejected in ctx_b
  let foreign_rejected = try {
    ignore(ctx_b.get_property(obj_a, "v"))
    false
  } catch {
    EngineError(e) => e.kind == ReferenceError
  }
  assert_true(foreign_rejected)

  // Calling a non-function handle raises TypeError
  let non_fn_rejected = try {
    ignore(ctx_a.call_function(obj_a, []))
    false
  } catch {
    EngineError(e) => e.kind == TypeError
  }
  assert_true(non_fn_rejected)

  // Released handle becomes stale and is rejected
  ctx_a.release_handle(obj_a)
  let stale_rejected = try {
    ignore(ctx_a.get_property(obj_a, "v"))
    false
  } catch {
    EngineError(e) => e.kind == ReferenceError
  }
  assert_true(stale_rejected)

  // Fabricated out-of-range handle rejected
  let bogus : JsHandle = {
    context_id: obj_a.context_id,
    id: 99999,
    generation: 1,
    kind: Object,
  }
  let bogus_rejected = try {
    ignore(ctx_a.get_property(bogus, "v"))
    false
  } catch {
    EngineError(e) => e.kind == ReferenceError
  }
  assert_true(bogus_rejected)

  ctx_a.dispose()
  ctx_b.dispose()
}

///|
test "H2 GC-safe handle hold/release and 100k host call stress" {
  let ctx = Context::new()

  // Retain a borrowed handle across callback return and GC cycles
  let retained_box : Ref[JsHandle?] = { val: None }
  ctx.define_global_function("captureObj", arity=1, fn(call) {
    match call.args.get(0) {
      Some(Object(h)) => {
        let owned = call.ctx.retain_handle(h) catch {
          EngineError(e) => raise HostError::EngineFailure(e)
        }
        retained_box.val = Some(owned)
        Boolean(true)
      }
      _ => Boolean(false)
    }
  })
  assert_eq(
    ctx.eval("captureObj({ secret: 'gc-safe-payload' })"),
    Boolean(true),
  )
  ctx.collect_garbage()
  let retained = match retained_box.val {
    Some(h) => h
    None => abort("expected retained handle")
  }
  assert_eq(ctx.get_property(retained, "secret"), String("gc-safe-payload"))
  ctx.release_handle(retained)
  assert_eq(ctx.active_handle_count(), 0)

  // 100,000 host function calls passing freshly allocated JS objects must not leak root slots
  ctx.define_global_function("bump", arity=1, fn(call) {
    match call.args.get(0) {
      Some(Number(n)) => Number(n + 1.0)
      _ => Number(0.0)
    }
  })
  assert_eq(
    ctx.eval(
      "let acc = 0; for (let i = 0; i < 100000; i++) { acc = bump(acc); } acc",
    ),
    Number(100000.0),
  )
  assert_eq(ctx.active_handle_count(), 0)
  assert_true(ctx.root_slot_capacity() <= 8)

  // 100,000 handle create/release cycles reuse root slots with zero leaks
  for i = 0; i < 100000; i = i + 1 {
    let h = ctx.new_object()
    ctx.release_handle(h)
  }
  assert_eq(ctx.active_handle_count(), 0)
  assert_true(ctx.root_slot_capacity() <= 8)

  ctx.dispose()
}

///|
test "H2 reentrancy: nested JS -> Host -> JS -> Host and exception unwinding" {
  let ctx = Context::new()

  ctx.define_global_function("reenter", arity=1, fn(call) {
    let depth = match call.args.get(0) {
      Some(Number(n)) => n.to_int()
      _ => 0
    }
    if depth <= 0 {
      return Number(1.0)
    }
    let next_expr = "reenter(" + (depth - 1).to_string() + ") + " + depth.to_string()
    call.ctx.eval(next_expr) catch {
      EngineError(e) => raise HostError::EngineFailure(e)
    }
  })
  // 1 + 1 + 2 + 3 + 4 = 11
  assert_eq(ctx.eval("reenter(4)"), Number(11.0))

  // Reentrant exception propagation: JS -> Host -> JS throws -> Host catches/rethrows -> outer JS catches
  ctx.define_global_function("reenterThrow", fn(call) {
    call.ctx.eval("throw new TypeError('inner-boom')") catch {
      EngineError(e) => raise HostError::EngineFailure(e)
    }
  })
  assert_eq(
    ctx.eval(
      "(() => { try { reenterThrow(); return 'miss'; } catch (e) { return (e instanceof TypeError) + ':' + e.message; } })()",
    ),
    String("true:inner-boom"),
  )

  ctx.dispose()
}

///|
test "H2 owner-thread enforcement and post-dispose / reentrant-dispose safety" {
  let thread_id : Ref[UInt64] = { val: 101UL }
  set_owner_thread_provider(Some(fn() { thread_id.val }))

  let ctx = Context::new()
  assert_eq(ctx.owner_token(), 101UL)
  assert_eq(ctx.eval("2 + 3"), Number(5.0))

  // Switch to foreign thread -> all Context operations fail with OwnerThreadError
  thread_id.val = 202UL
  let eval_blocked = try {
    ignore(ctx.eval("1 + 1"))
    false
  } catch {
    EngineError(e) => e.kind == OwnerThreadError
  }
  assert_true(eval_blocked)

  let drain_blocked = try {
    ignore(ctx.drain_host_queue())
    false
  } catch {
    EngineError(e) => e.kind == OwnerThreadError
  }
  assert_true(drain_blocked)

  let dispose_blocked = try {
    ctx.try_dispose()
    false
  } catch {
    EngineError(e) => e.kind == OwnerThreadError
  }
  assert_true(dispose_blocked)

  // Restore owner thread -> succeeds
  thread_id.val = 101UL
  assert_eq(ctx.eval("10 + 20"), Number(30.0))

  // Reentrant dispose inside host callback unwinds cleanly without crashing
  // and releases its host context slot once the call unwinds.
  let active_before_reentrant = active_host_context_count()
  ctx.define_global_function("selfDispose", fn(call) {
    call.ctx.dispose()
    Undefined
  })
  assert_eq(active_host_context_count(), active_before_reentrant + 1)
  let reentrant_disposed = try {
    ignore(ctx.eval("selfDispose()"))
    false
  } catch {
    EngineError(_) => true
  }
  assert_true(reentrant_disposed)
  assert_true(ctx.is_disposed())
  assert_eq(active_host_context_count(), active_before_reentrant)

  // Post-dispose operations fail with DisposedError
  let post_eval = try {
    ignore(ctx.eval("1"))
    false
  } catch {
    EngineError(e) => e.kind == DisposedError
  }
  assert_true(post_eval)

  let post_promise = try {
    ignore(ctx.new_promise())
    false
  } catch {
    EngineError(e) => e.kind == DisposedError
  }
  assert_true(post_promise)

  set_owner_thread_provider(None)
}

///|
test "H2 async Promise single-resolution via owner queue, delayed settlement, and multi-context isolation" {
  let thread_id : Ref[UInt64] = { val: 1UL }
  set_owner_thread_provider(Some(fn() { thread_id.val }))

  let ctx_a = Context::new()
  let ctx_b = Context::new()

  let pending_resolve : Ref[DeferredPromise?] = { val: None }
  let pending_reject : Ref[DeferredPromise?] = { val: None }

  ctx_a.define_global_function("makeDelayedResolve", fn(call) {
    let p = call.ctx.new_promise() catch {
      EngineError(e) => raise HostError::EngineFailure(e)
    }
    pending_resolve.val = Some(p)
    Object(p.promise_handle())
  })

  ctx_a.define_global_function("makeDelayedReject", fn(call) {
    let p = call.ctx.new_promise() catch {
      EngineError(e) => raise HostError::EngineFailure(e)
    }
    pending_reject.val = Some(p)
    Object(p.promise_handle())
  })

  ignore(
    ctx_a.eval_and_drain(
      "var resolvedLog = []; var rejectedLog = [];\n" +
      "makeDelayedResolve().then(v => resolvedLog.push(v));\n" +
      "makeDelayedReject().catch(e => rejectedLog.push(e));\n",
    ),
  )

  let p1 = match pending_resolve.val {
    Some(p) => p
    None => abort("expected p1")
  }
  let p2 = match pending_reject.val {
    Some(p) => p
    None => abort("expected p2")
  }

  // Foreign context cannot enqueue settlement on ctx_a's promise
  let foreign_p_err = try {
    ignore(ctx_b.enqueue_resolve(p1, String("wrong-ctx")))
    false
  } catch {
    EngineError(e) => e.kind == ReferenceError
  }
  assert_true(foreign_p_err)

  // Simulate worker thread enqueuing onto owner queue (without touching JS runtime)
  thread_id.val = 99UL
  assert_eq(ctx_a.enqueue_resolve(p1, String("first-win")), true)
  // Second resolve & reject MUST be ignored (single-resolution invariant)
  assert_eq(ctx_a.enqueue_resolve(p1, String("second-ignored")), false)
  assert_eq(ctx_a.enqueue_reject(p1, String("reject-ignored")), false)

  assert_eq(ctx_a.enqueue_reject(p2, String("err-first")), true)
  assert_eq(ctx_a.enqueue_resolve(p2, String("resolve-ignored")), false)
  assert_eq(ctx_a.pending_host_queue_len(), 2)

  // Worker thread cannot drain host queue
  let worker_drain_blocked = try {
    ignore(ctx_a.drain_host_queue())
    false
  } catch {
    EngineError(e) => e.kind == OwnerThreadError
  }
  assert_true(worker_drain_blocked)

  // Owner thread drains queue and runs microtasks
  thread_id.val = 1UL
  assert_eq(ctx_a.drain_host_queue(), 2)
  assert_eq(ctx_a.pending_host_queue_len(), 0)
  assert_true(ctx_a.is_promise_settled(p1))
  assert_true(ctx_a.is_promise_settled(p2))

  // Post-settlement attempts still return false
  assert_eq(ctx_a.resolve_promise(p1, String("late")), false)
  assert_eq(ctx_a.reject_promise(p2, String("late")), false)

  assert_eq(ctx_a.eval("resolvedLog.join(',')"), String("first-win"))
  assert_eq(ctx_a.eval("rejectedLog.join(',')"), String("err-first"))
  assert_eq(ctx_b.eval("typeof resolvedLog"), String("undefined"))

  ctx_a.release_promise(p1)
  ctx_a.release_promise(p2)
  ctx_a.dispose()
  ctx_b.dispose()
  set_owner_thread_provider(None)
}

///|
test "H2 outer timeout enforced across reentrant host calls and no test262 hooks in production" {
  let ctx = Context::new(
    config={ ..EngineConfig::default(), instruction_budget: 200UL },
  )

  // Production library must NOT expose Test262 hooks ($262)
  assert_eq(ctx.eval("typeof $262"), String("undefined"))

  // Outer instruction budget must not be reset by reentrant host calls
  ctx.define_global_function("reenterNoop", fn(call) {
    call.ctx.eval("1 + 1") catch {
      EngineError(e) => raise HostError::EngineFailure(e)
    }
  })
  let timed_out = try {
    ignore(ctx.eval("while (true) { reenterNoop(); }"))
    false
  } catch {
    EngineError(e) => e.kind == TimeoutError
  }
  assert_true(timed_out)

  ctx.dispose()
}

///|
test "H2 host_mod dispose breaks Runtime RC cycle and recycles slots across 200 contexts" {
  let base_active = active_host_context_count()
  // 2 concurrent host-enabled contexts must dispatch independently without cross-talk
  let ctx_a = Context::new()
  let ctx_b = Context::new()
  ctx_a.define_global_function("who", fn(_call) { String("ctx_a") })
  ctx_b.define_global_function("who", fn(_call) { String("ctx_b") })
  assert_eq(active_host_context_count(), base_active + 2)
  assert_eq(ctx_a.eval("who()"), String("ctx_a"))
  assert_eq(ctx_b.eval("who()"), String("ctx_b"))
  ctx_a.dispose()
  assert_eq(active_host_context_count(), base_active + 1)
  assert_eq(ctx_b.eval("who()"), String("ctx_b"))
  ctx_b.dispose()
  assert_eq(active_host_context_count(), base_active)

  // 200 sequential create -> register host fn -> eval -> dispose cycles must
  // recycle slots (no unbounded registry growth and no Context->Runtime RC cycle)
  for i = 0; i < 200; i = i + 1 {
    let ctx = Context::new()
    let expected = i
    ctx.define_global_function("seq", fn(_call) { Number(expected.to_double()) })
    assert_eq(ctx.eval("seq()"), Number(expected.to_double()))
    ctx.dispose()
  }
  assert_eq(active_host_context_count(), base_active)
  assert_true(host_context_slot_capacity() <= base_active + 4)
}

///|
test "H3 call_function_str: non-strict receiver, string arguments, and root-free results" {
  let ctx = Context::new()
  ignore(
    ctx.eval(
      "void (globalThis.strThis = function() { return (this === globalThis ? 'G' : 'X') + ':' + arguments[0]; });\n" +
      "void (globalThis.strKinds = function(kind) { if (kind === 'undefined') return undefined; if (kind === 'null') return null; if (kind === 'bool') return true; if (kind === 'num') return 42; if (kind === 'str') return 'ok'; return { a: 1 }; });",
    ),
  )

  // Non-strict callee receives undefined this, which JS coerces to globalThis
  let fn_this = match ctx.get_global("strThis") {
    Function(h) => h
    _ => abort("expected strThis function")
  }
  assert_eq(ctx.call_function_str(fn_this, ["abc"]), Some("G:abc"))
  assert_eq(ctx.call_function_str(fn_this, []), Some("G:undefined"))
  assert_eq(ctx.call_function_str(fn_this, ["", "ignored"]), Some("G:"))
  ctx.release_handle(fn_this)

  // Primitive results convert without rooting; non-primitives and undefined yield None
  let fn_kinds = match ctx.get_global("strKinds") {
    Function(h) => h
    _ => abort("expected strKinds function")
  }
  let r_undef : String? = ctx.call_function_str(fn_kinds, ["undefined"])
  assert_true(r_undef is None)
  assert_eq(ctx.call_function_str(fn_kinds, ["null"]), Some("null"))
  assert_eq(ctx.call_function_str(fn_kinds, ["bool"]), Some("true"))
  assert_eq(ctx.call_function_str(fn_kinds, ["num"]), Some("42"))
  assert_eq(ctx.call_function_str(fn_kinds, ["str"]), Some("ok"))
  let r_obj : String? = ctx.call_function_str(fn_kinds, ["obj"])
  assert_true(r_obj is None)
  ctx.release_handle(fn_kinds)
  assert_eq(ctx.active_handle_count(), 0)

  // Non-function handle rejected with TypeError
  let obj = ctx.new_object()
  let non_fn_rejected = try {
    ignore(ctx.call_function_str(obj, []))
    false
  } catch {
    EngineError(e) => e.kind == TypeError
  }
  assert_true(non_fn_rejected)
  ctx.release_handle(obj)

  ctx.dispose()
}

///|
test "H3 register_host_string_fn: argument passthrough (empty, UTF-8, missing), coercion, and arity" {
  let ctx = Context::new()
  ctx.register_host_string_fn("echoStr", fn(s) { "[" + s + "]" })
  assert_eq(ctx.active_handle_count(), 0)
  assert_eq(ctx.eval("echoStr.length"), Number(1.0))
  assert_eq(ctx.eval("echoStr.name"), String("echoStr"))

  // Empty string, UTF-8, missing argument, and primitive coercions
  assert_eq(ctx.eval("echoStr('')"), String("[]"))
  assert_eq(ctx.eval("echoStr('日本語🚀')"), String("[日本語🚀]"))
  assert_eq(ctx.eval("echoStr()"), String("[]"))
  assert_eq(ctx.eval("echoStr(undefined)"), String("[]"))
  assert_eq(ctx.eval("echoStr(null)"), String("[null]"))
  assert_eq(ctx.eval("echoStr(true)"), String("[true]"))
  assert_eq(ctx.eval("echoStr(42)"), String("[42]"))
  assert_eq(ctx.eval("echoStr({ a: 1 })"), String("[{a: 1}]"))

  // Same host function invoked through call_function_str
  let f = match ctx.get_global("echoStr") {
    Function(h) => h
    _ => abort("expected echoStr function")
  }
  assert_eq(ctx.call_function_str(f, []), Some("[]"))
  assert_eq(ctx.call_function_str(f, [""]), Some("[]"))
  assert_eq(ctx.call_function_str(f, ["日本語🚀"]), Some("[日本語🚀]"))
  assert_eq(ctx.call_function_str(f, ["", "ignored"]), Some("[]"))
  ctx.release_handle(f)
  assert_eq(ctx.active_handle_count(), 0)
  ctx.dispose()
}

///|
test "H3 register_host_string_fn: HostError propagation as JS exception and EngineError" {
  let ctx = Context::new()
  ctx.register_host_string_fn("mustBeNonEmpty", fn(s) {
    if s == "" {
      raise HostError::ThrowError(RangeError, "string must not be empty")
    }
    s
  })
  assert_eq(
    ctx.eval(
      "(() => { try { mustBeNonEmpty(''); return 'no-throw'; } catch (e) { return (e instanceof RangeError) + ':' + e.message; } })()",
    ),
    String("true:string must not be empty"),
  )
  assert_eq(ctx.eval("mustBeNonEmpty('ok')"), String("ok"))

  // Uncaught error surfaces as structured EngineError through eval
  let uncaught_ok = try {
    ignore(ctx.eval("mustBeNonEmpty('')", filename="host_str_throw.js"))
    false
  } catch {
    EngineError(e) =>
      e.kind == RangeError && e.message == "string must not be empty"
  }
  assert_true(uncaught_ok)

  // ...and through call_function_str
  let f = match ctx.get_global("mustBeNonEmpty") {
    Function(h) => h
    _ => abort("expected mustBeNonEmpty function")
  }
  let direct_ok = try {
    ignore(ctx.call_function_str(f, [""]))
    false
  } catch {
    EngineError(e) =>
      e.kind == RangeError && e.message == "string must not be empty"
  }
  assert_true(direct_ok)
  ctx.release_handle(f)

  // HostError::ThrowValue propagates arbitrary JS values
  ctx.register_host_string_fn("throwStrValue", fn(_s) {
    raise HostError::ThrowValue(String("raw-host-str-sentinel"))
  })
  assert_eq(
    ctx.eval(
      "(() => { try { throwStrValue('x'); return 'miss'; } catch (e) { return e; } })()",
    ),
    String("raw-host-str-sentinel"),
  )
  ctx.dispose()
}

///|
test "H3 register_host_string_fn: reentrant dispose inside callback is safe" {
  let base_active = active_host_context_count()
  let ctx = Context::new()
  ctx.register_host_string_fn("strSelfDispose", fn(_s) {
    ctx.dispose()
    "unreachable"
  })
  assert_eq(active_host_context_count(), base_active + 1)
  let f = match ctx.get_global("strSelfDispose") {
    Function(h) => h
    _ => abort("expected strSelfDispose function")
  }
  let via_call = try {
    ignore(ctx.call_function_str(f, ["x"]))
    false
  } catch {
    EngineError(_) => true
  }
  assert_true(via_call)
  assert_true(ctx.is_disposed())
  assert_eq(active_host_context_count(), base_active)
  ctx.release_handle(f)

  // Reentrant dispose through JS eval also unwinds cleanly
  let ctx2 = Context::new()
  ctx2.register_host_string_fn("strSelfDispose2", fn(_s) {
    ctx2.dispose()
    "unreachable"
  })
  let via_eval = try {
    ignore(ctx2.eval("strSelfDispose2('x')"))
    false
  } catch {
    EngineError(_) => true
  }
  assert_true(via_eval)
  assert_true(ctx2.is_disposed())
  assert_eq(active_host_context_count(), base_active)
}

///|
test "H3 register_host_string_fn: 1000 create/register/call/dispose cycles leave no leak" {
  let base_active = active_host_context_count()
  for i = 0; i < 1000; i = i + 1 {
    let ctx = Context::new()
    ctx.register_host_string_fn("echoCycle", fn(s) { s })
    let f = match ctx.get_global("echoCycle") {
      Function(h) => h
      _ => abort("expected echoCycle function")
    }
    assert_eq(ctx.call_function_str(f, ["v"]), Some("v"))
    ctx.release_handle(f)
    ctx.dispose()
  }
  assert_eq(active_host_context_count(), base_active)
  assert_true(host_context_slot_capacity() <= base_active + 4)
}

///|
test "H3 register_host_string_fn: shares host context slot with regular host functions in either order" {
  let base_active = active_host_context_count()

  // String function first, regular host function second
  let ctx = Context::new()
  ctx.register_host_string_fn("strFirst", fn(s) { "S:" + s })
  ctx.define_global_function("fnSecond", fn(_call) { String("F") })
  assert_eq(active_host_context_count(), base_active + 1)
  assert_eq(ctx.eval("strFirst('a')"), String("S:a"))
  assert_eq(ctx.eval("fnSecond()"), String("F"))
  ctx.dispose()
  assert_eq(active_host_context_count(), base_active)

  // Regular host function first, string function second
  let ctx2 = Context::new()
  ctx2.define_global_function("fnFirst", fn(_call) { String("F") })
  ctx2.register_host_string_fn("strSecond", fn(s) { "S:" + s })
  assert_eq(active_host_context_count(), base_active + 1)
  assert_eq(ctx2.eval("fnFirst()"), String("F"))
  assert_eq(ctx2.eval("strSecond('b')"), String("S:b"))
  ctx2.dispose()
  assert_eq(active_host_context_count(), base_active)
}
