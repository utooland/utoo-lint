const std = @import("std");
const lint = @import("utoo_lint");
const helpers = @import("../helpers.zig");

test "reports @typescript-eslint/member-ordering for fishlint class member order" {
    const source =
        \\class Example {
        \\  method() {}
        \\  field = 1;
        \\  private static privateValue = 1;
        \\  public static publicValue = 1;
        \\  constructor() {}
        \\  lateField = 2;
        \\  protected protectedMethod() {}
        \\  public publicMethod() {}
        \\}
    ;

    var result = try lint.lintSource(std.testing.allocator, source, "fixture.ts", .{
        .no_empty_block_statements = false,
        .typescript_eslint_explicit_member_accessibility = false,
        .typescript_eslint_no_empty_function = false,
        .no_unused_vars = false,
        .typescript_eslint_no_unused_vars = false,
        .parser_semantic_errors = false,
    });
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(@as(usize, 6), helpers.countRule(result, lint.rules.typescript_eslint_member_ordering.id));
    for (result.diagnostics) |diagnostic| {
        if (std.mem.eql(u8, diagnostic.rule_id, lint.rules.typescript_eslint_member_ordering.id)) {
            try std.testing.expectEqual(lint.Severity.warning, diagnostic.severity);
        }
    }
}

test "allows @typescript-eslint/member-ordering correct fishlint order" {
    const source =
        \\class Example {
        \\  public static publicValue = 1;
        \\  protected static protectedValue = 1;
        \\  private static privateValue = 1;
        \\  public static publicMethod() {}
        \\  field = 1;
        \\  constructor() {}
        \\  public method() {}
        \\  protected protectedMethod() {}
        \\  private privateMethod() {}
        \\}
    ;

    var result = try lint.lintSource(std.testing.allocator, source, "fixture.ts", .{
        .no_empty_block_statements = false,
        .typescript_eslint_explicit_member_accessibility = false,
        .typescript_eslint_no_empty_function = false,
        .no_unused_vars = false,
        .typescript_eslint_no_unused_vars = false,
        .parser_semantic_errors = false,
    });
    defer result.deinit(std.testing.allocator);

    try std.testing.expect(!helpers.hasRule(result, lint.rules.typescript_eslint_member_ordering.id));
}

test "member-ordering reports complete declarations and the first later group" {
    const source =
        \\class Example {
        \\  private x = 1;
        \\  protected later() {}
        \\  public static value = 2;
        \\  public run() {
        \\    return 1;
        \\  }
        \\}
    ;
    var options = lint.Options.allDisabled();
    options.typescript_eslint_member_ordering = true;
    var result = try lint.lintSource(std.testing.allocator, source, "fixture.ts", options);
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(2, result.diagnostics.len);
    const field = result.diagnostics[0];
    const method = result.diagnostics[1];
    try std.testing.expectEqualStrings("public static value = 2;", source[field.span.start..field.span.end]);
    try std.testing.expectEqualStrings("Member value should be declared before all private instance field definitions.", field.message);
    try std.testing.expectEqualStrings("public run() {\n    return 1;\n  }", source[method.span.start..method.span.end]);
    try std.testing.expectEqualStrings("Member run should be declared before all protected instance method definitions.", method.message);
}

test "member-ordering treats function fields as methods and ignores unranked accessors" {
    const cases = [_]struct { source: []const u8, count: usize }{
        .{ .source = "class A { fn = () => 1; value = 1; }", .count = 1 },
        .{ .source = "class A { fn = function() {}; value = 1; }", .count = 1 },
        .{ .source = "class A { get x() { return 1; } set x(v: number) {} value = 1; }", .count = 0 },
        .{ .source = "class A { static fn = function() {}; value = 1; }", .count = 0 },
    };
    for (cases) |case| {
        var options = lint.Options.allDisabled();
        options.typescript_eslint_member_ordering = true;
        var result = try lint.lintSource(std.testing.allocator, case.source, "fixture.ts", options);
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(case.count, result.diagnostics.len);
    }
}

test "can disable @typescript-eslint/member-ordering" {
    const source =
        \\class Example {
        \\  method() {}
        \\  field = 1;
        \\}
    ;

    var result = try lint.lintSource(std.testing.allocator, source, "fixture.ts", .{
        .typescript_eslint_member_ordering = false,
        .no_empty_block_statements = false,
        .typescript_eslint_explicit_member_accessibility = false,
        .typescript_eslint_no_empty_function = false,
        .no_unused_vars = false,
        .typescript_eslint_no_unused_vars = false,
        .parser_semantic_errors = false,
    });
    defer result.deinit(std.testing.allocator);

    try std.testing.expect(!helpers.hasRule(result, lint.rules.typescript_eslint_member_ordering.id));
}
