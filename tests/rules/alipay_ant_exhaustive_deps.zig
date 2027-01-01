const std = @import("std");
const lint = @import("utoo_lint");
const helpers = @import("../helpers.zig");

fn optionsOnly() lint.Options {
    var options = lint.Options.allDisabled();
    options.alipay_ant_exhaustive_deps = true;
    return options;
}

test "reports @alipay/ant/exhaustive-deps hook callback problems" {
    const source =
        \\function App() {
        \\  useEffect();
        \\  useMemo(() => value);
        \\  useEffect(async () => {}, []);
        \\}
    ;

    var result = try lint.lintSource(std.testing.allocator, source, "test.jsx", optionsOnly());
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(@as(usize, 3), helpers.countRule(result, lint.rules.alipay_ant_exhaustive_deps.id));
    try std.testing.expect(std.mem.indexOf(u8, result.diagnostics[0].message, "requires an effect callback") != null);
    try std.testing.expect(std.mem.indexOf(u8, result.diagnostics[1].message, "does nothing when called with only one argument") != null);
    try std.testing.expect(std.mem.indexOf(u8, result.diagnostics[2].message, "Effect callbacks are synchronous") != null);
}

test "reports @alipay/ant/exhaustive-deps dependency array problems" {
    const source =
        \\function App({ foo, bar, deps }) {
        \\  useEffect(() => { console.log(foo); }, []);
        \\  useEffect(() => { console.log(foo); }, [foo, foo]);
        \\  useEffect(() => { console.log(foo); }, deps);
        \\  useEffect(() => { console.log(foo); }, [...deps]);
        \\  useEffect(() => {}, [foo + bar]);
        \\  useEffect(() => {}, ['foo']);
        \\}
    ;

    var result = try lint.lintSource(std.testing.allocator, source, "test.jsx", optionsOnly());
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(@as(usize, 8), helpers.countRule(result, lint.rules.alipay_ant_exhaustive_deps.id));
    try std.testing.expect(std.mem.indexOf(u8, result.diagnostics[0].message, "missing dependency: 'foo'") != null);
    try std.testing.expect(std.mem.indexOf(u8, result.diagnostics[1].message, "duplicate dependency: 'foo'") != null);
    try std.testing.expect(std.mem.indexOf(u8, result.diagnostics[2].message, "not an array literal") != null);
    try std.testing.expect(std.mem.indexOf(u8, result.diagnostics[3].message, "missing dependency: 'foo'") != null);
    try std.testing.expect(std.mem.indexOf(u8, result.diagnostics[4].message, "spread element") != null);
    try std.testing.expect(std.mem.indexOf(u8, result.diagnostics[5].message, "missing dependency: 'foo'") != null);
    try std.testing.expect(std.mem.indexOf(u8, result.diagnostics[6].message, "complex expression") != null);
    try std.testing.expect(std.mem.indexOf(u8, result.diagnostics[7].message, "literal is not a valid dependency") != null);
}

test "tracks @alipay/ant/exhaustive-deps member and imperative handle dependencies" {
    const source =
        \\function App(props, ref) {
        \\  useEffect(() => { console.log(props.foo.bar); }, []);
        \\  useEffect(() => { console.log(props.foo.bar); }, [props.foo]);
        \\  useImperativeHandle(ref, () => props.value, []);
        \\}
    ;

    var result = try lint.lintSource(std.testing.allocator, source, "test.jsx", optionsOnly());
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(@as(usize, 2), helpers.countRule(result, lint.rules.alipay_ant_exhaustive_deps.id));
    try std.testing.expect(std.mem.indexOf(u8, result.diagnostics[0].message, "missing dependency: 'props.foo.bar'") != null);
    try std.testing.expect(std.mem.indexOf(u8, result.diagnostics[1].message, "missing dependency: 'props.value'") != null);
}

test "allows @alipay/ant/exhaustive-deps stable values" {
    const source =
        \\const moduleValue = compute();
        \\function helper() {}
        \\function App() {
        \\  const literal = 1;
        \\  const ref = useRef();
        \\  const [state, setState] = useState(0);
        \\  useEffect(() => {
        \\    console.log(moduleValue, literal, ref.current);
        \\    helper();
        \\    setState(1);
        \\  }, []);
        \\}
    ;

    var result = try lint.lintSource(std.testing.allocator, source, "test.jsx", optionsOnly());
    defer result.deinit(std.testing.allocator);

    try std.testing.expect(!helpers.hasRule(result, lint.rules.alipay_ant_exhaustive_deps.id));
}

test "isolates dependencies for each @alipay/ant/exhaustive-deps callback" {
    const source =
        \\function App({ first, second }) {
        \\  useEffect(() => {
        \\    const local = first;
        \\    console.log(local);
        \\  }, []);
        \\  useEffect(() => {
        \\    const local = second;
        \\    console.log(local);
        \\  }, []);
        \\}
    ;

    var result = try lint.lintSource(std.testing.allocator, source, "test.jsx", optionsOnly());
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(@as(usize, 2), helpers.countRule(result, lint.rules.alipay_ant_exhaustive_deps.id));
    try std.testing.expect(std.mem.indexOf(u8, result.diagnostics[0].message, "missing dependency: 'first'") != null);
    try std.testing.expect(std.mem.indexOf(u8, result.diagnostics[1].message, "missing dependency: 'second'") != null);
}

test "named callbacks use lexical bindings and direct dependencies" {
    const valid = [_][]const u8{
        "function App({cb}) { useCallback(cb, [cb]); useEffect(cb); }",
        "function App({x}) { const read = () => x; useMemo(read, [x]); }",
        "function App({x}) { const read = () => x; useMemo(read, [read]); }",
        "function App({x}) { function read() { return x; } useCallback(read, [x]); }",
        "function App({x}) { const read = wrap(x); useMemo(read, [read]); }",
        "function App({cb}) { useImperativeHandle(ref, cb, [, cb]); }",
        "import { read } from './values'; function App() { useMemo(read, []); }",
        "const read = () => 1; function App() { useMemo(read, []); }",
    };
    for (valid) |source| {
        var result = try lint.lintSource(std.testing.allocator, source, "test.tsx", optionsOnly());
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(0, result.diagnostics.len);
    }
}

test "named callbacks report captures and fall back to the callback for opaque values" {
    const cases = [_]struct { source: []const u8, span: []const u8, message: []const u8 }{
        .{ .source = "function App({x}) { const cb = () => x; useMemo(cb, []); }", .span = "[]", .message = "missing dependency: 'x'" },
        .{ .source = "function App({x}) { useCallback(cb, []); function cb() { return x; } }", .span = "[]", .message = "missing dependency: 'x'" },
        .{ .source = "function App({x}) { const cb = function() { return x; }; useEffect(cb, []); }", .span = "[]", .message = "missing dependency: 'x'" },
        .{ .source = "const cb = () => 0; function App({cb}) { useMemo(cb, []); }", .span = "useMemo", .message = "missing dependency: 'cb'" },
        .{ .source = "function App({cb}) { React.useCallback(cb, [cb.call]); }", .span = "React.useCallback", .message = "missing dependency: 'cb'" },
        .{ .source = "function App({x}) { const cb = wrap(x); useMemo(cb, []); }", .span = "useMemo", .message = "missing dependency: 'cb'" },
        .{ .source = "function App({x}) { let cb = () => x; cb = next(); useMemo(cb, [x]); }", .span = "useMemo", .message = "missing dependency: 'cb'" },
        .{ .source = "function App({cb}) { useMemo(cb); }", .span = "useMemo", .message = "only one argument" },
        .{ .source = "function App({cb}) { React.useEffect(cb, []); }", .span = "React.useEffect", .message = "React Hook useEffect has a missing dependency: 'cb'" },
        .{ .source = "function App({x}) { function cb() { cb(); return x; } useEffect(cb, [x]); }", .span = "[x]", .message = "missing dependency: 'cb'" },
        .{ .source = "function App({x}) { const cb = function inner() { inner(); return x; }; useEffect(cb, []); }", .span = "[]", .message = "missing dependency: 'x'" },
    };
    for (cases) |case| {
        var result = try lint.lintSource(std.testing.allocator, case.source, "test.tsx", optionsOnly());
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(1, result.diagnostics.len);
        const diagnostic = result.diagnostics[0];
        try std.testing.expectEqualStrings(case.span, case.source[diagnostic.span.start..diagnostic.span.end]);
        try std.testing.expect(std.mem.indexOf(u8, diagnostic.message, case.message) != null);
    }
}

test "can disable @alipay/ant/exhaustive-deps" {
    const source =
        \\function App({ foo }) {
        \\  useEffect(() => { console.log(foo); }, []);
        \\}
    ;

    var options = optionsOnly();
    options.alipay_ant_exhaustive_deps = false;
    var result = try lint.lintSource(std.testing.allocator, source, "test.jsx", options);
    defer result.deinit(std.testing.allocator);

    try std.testing.expect(!helpers.hasRule(result, lint.rules.alipay_ant_exhaustive_deps.id));
}

test "Ant groups dependency names at the dependency list in priority order" {
    const cases = [_]struct { source: []const u8, span: []const u8, message: []const u8 }{
        .{ .source = "function App({a,b}) { return useMemo(() => a, [a,b]); }", .span = "[a,b]", .message = "an unnecessary dependency: 'b'. Either exclude it" },
        .{ .source = "function App({a,b,c}) { useCallback(() => a, [c,b,a,a]); }", .span = "[c,b,a,a]", .message = "unnecessary dependencies: 'b' and 'c'. Either exclude them" },
        .{ .source = "function App({a,b,c}) { useEffect(() => [c,a,b], []); }", .span = "[]", .message = "missing dependencies: 'a', 'b', and 'c'. Either include them" },
        .{ .source = "function App({a,b,c}) { useMemo(() => [b,a], [c,c]); }", .span = "[c,c]", .message = "missing dependencies: 'a' and 'b'" },
        .{ .source = "function App({a,b}) { useEffect(() => [b,a], [b,b,a,a,a]); }", .span = "[b,b,a,a,a]", .message = "duplicate dependencies: 'a' and 'b'. Either omit them" },
        .{ .source = "function App({x}) { useMemo(() => x.id, [x, x.id]); }", .span = "[x, x.id]", .message = "an unnecessary dependency: 'x.id'" },
        .{ .source = "function App({x}) { useMemo(() => [x.id,x], []); }", .span = "[]", .message = "a missing dependency: 'x'" },
        .{ .source = "function App({a}) { useCallback(wrap(() => a), [a]); }", .span = "useCallback", .message = "whose dependencies are unknown" },
    };
    for (cases) |case| {
        var result = try lint.lintSource(std.testing.allocator, case.source, "fixture.tsx", optionsOnly());
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(1, result.diagnostics.len);
        const diagnostic = result.diagnostics[0];
        try std.testing.expectEqualStrings(case.span, case.source[diagnostic.span.start..diagnostic.span.end]);
        try std.testing.expect(std.mem.indexOf(u8, diagnostic.message, case.message) != null);
    }
}

test "Ant allows extra effect triggers, stable locals and covering object dependencies" {
    const source =
        \\function App({x, extra}) {
        \\  const ref = useRef();
        \\  const [v, setValue] = useState(0);
        \\  useEffect(() => console.log(x), [x, extra]);
        \\  useLayoutEffect(() => console.log(x), [x, extra]);
        \\  useCallback(() => setValue(x), [x, setValue]);
        \\  useCallback(() => setValue(x), [x]);
        \\  useMemo(() => ref.current, [ref]);
        \\  useMemo(() => x.id, [x]);
        \\}
    ;
    var result = try lint.lintSource(std.testing.allocator, source, "fixture.tsx", optionsOnly());
    defer result.deinit(std.testing.allocator);
    try std.testing.expectEqual(0, result.diagnostics.len);
}
