///|
test "E5 bootstrap template cloning preserves strict cross-context isolation" {
  warm_bootstrap_template()
  let ctx_a = Context::new()
  let ctx_b = Context::new()

  // Mutate builtins, prototypes, globals, Symbol registry, and RegExp in ctx_a
  ignore(
    ctx_a.eval(
      "globalThis.leaked = 'from-a';\n" +
      "Object.prototype.polluted = 123;\n" +
      "Array.prototype.extraTag = 'a-arr';\n" +
      "String.prototype.extraStr = 'a-str';\n" +
      "Map.prototype.extraMap = true;\n" +
      "Symbol.for('shared-key');\n" +
      "RegExp.prototype.customRx = 99;\n" +
      "JSON.customFlag = 'dirty';\n",
    ),
  )

  // ctx_b (cloned before mutation) must see completely clean builtins & globals
  assert_eq(ctx_b.eval("typeof globalThis.leaked"), String("undefined"))
  assert_eq(ctx_b.eval("typeof ({}).polluted"), String("undefined"))
  assert_eq(ctx_b.eval("typeof ([]).extraTag"), String("undefined"))
  assert_eq(ctx_b.eval("typeof ('x').extraStr"), String("undefined"))
  assert_eq(ctx_b.eval("typeof (new Map()).extraMap"), String("undefined"))
  assert_eq(ctx_b.eval("typeof (/a/).customRx"), String("undefined"))
  assert_eq(ctx_b.eval("typeof JSON.customFlag"), String("undefined"))

  // Fresh ctx_c (cloned after ctx_a mutations) must also be completely clean
  let ctx_c = Context::new()
  assert_eq(ctx_c.eval("typeof globalThis.leaked"), String("undefined"))
  assert_eq(ctx_c.eval("typeof ({}).polluted"), String("undefined"))
  assert_eq(ctx_c.eval("typeof ([]).extraTag"), String("undefined"))
  assert_eq(ctx_c.eval("typeof JSON.customFlag"), String("undefined"))

  // Mutating console in ctx_a does not affect ctx_b or ctx_c
  ignore(ctx_a.eval("console.log('only-a')"))
  ignore(ctx_b.eval("console.log('only-b')"))
  assert_eq(ctx_a.console_entries().length(), 1)
  assert_eq(ctx_a.console_entries()[0].message, "only-a")
  assert_eq(ctx_b.console_entries().length(), 1)
  assert_eq(ctx_b.console_entries()[0].message, "only-b")
  assert_eq(ctx_c.console_entries().length(), 0)

  ctx_a.dispose()
  ctx_b.dispose()
  ctx_c.dispose()
}

///|
test "E5 CompiledScript parses once and evaluates safely across contexts, throws, and GC" {
  let script = compile_script(
    "globalThis.__acc = (globalThis.__acc || 0) + 1;\n" +
    "function fib(n) { return n <= 1 ? n : fib(n - 1) + fib(n - 2); }\n" +
    "fib(10) + globalThis.__acc;\n",
    filename="<bootstrap.js>",
  )
  let throwing = compile_script(
    "if (globalThis.__shouldThrow) { throw new RangeError('boom-compiled'); }\n" +
    "'ok-after-throw';\n",
    filename="<throw.js>",
  )

  // Invalid syntax rejected at compile_script time with SyntaxError
  let bad_syntax = try {
    ignore(compile_script("function ( {", filename="<bad.js>"))
    false
  } catch {
    EngineError(e) => e.kind == SyntaxError && e.filename == "<bad.js>"
  }
  assert_true(bad_syntax)

  for i = 0; i < 20; i = i + 1 {
    let ctx = Context::new()
    assert_eq(ctx.eval_compiled(script, filename="<bootstrap.js>"), Number(56.0))
    assert_eq(ctx.eval_compiled(script, filename="<bootstrap.js>"), Number(57.0))

    // Force an uncaught throw in one context, run GC, and confirm cached script
    // remains intact and reusable in subsequent contexts.
    ignore(ctx.eval("globalThis.__shouldThrow = true"))
    let threw = try {
      ignore(ctx.eval_compiled(throwing, filename="<throw.js>"))
      false
    } catch {
      EngineError(e) => e.kind == RangeError && e.message == "boom-compiled"
    }
    assert_true(threw)
    ctx.collect_garbage()
    ignore(ctx.eval("globalThis.__shouldThrow = false"))
    assert_eq(
      ctx.eval_compiled(throwing, filename="<throw.js>"),
      String("ok-after-throw"),
    )
    ctx.dispose()
  }
}

///|
test "E5 template-cloned contexts recycle host slots cleanly across 200 cycles" {
  let base_active = active_host_context_count()
  let script = compile_script("hostTag('ok')", filename="<cycle.js>")
  for i = 0; i < 200; i = i + 1 {
    let ctx = Context::new()
    let expected = "c-" + i.to_string()
    ctx.define_global_function("hostTag", arity=1, fn(call) {
      match call.args.get(0) {
        Some(String(s)) => String(expected + ":" + s)
        _ => String(expected)
      }
    })
    assert_eq(
      ctx.eval_compiled(script, filename="<cycle.js>"),
      String(expected + ":ok"),
    )
    ctx.dispose()
  }
  assert_eq(active_host_context_count(), base_active)
  assert_true(host_context_slot_capacity() <= base_active + 4)

  // Verify cold constructor still produces a valid isolated context
  let cold = Context::new_cold()
  assert_eq(cold.eval("JSON.stringify({ ok: 1 + 2 })"), String("{\"ok\":3}"))
  cold.dispose()
}
