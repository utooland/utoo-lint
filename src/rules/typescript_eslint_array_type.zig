const std = @import("std");
const parser = @import("parser");
const core = @import("../core.zig");

const ast = parser.ast;
const Allocator = std.mem.Allocator;

pub const id = "@typescript-eslint/array-type";

// A file-local binding can change the meaning of either spelling. Cache this
// conservative check once, and only for files with a proposed edit.
pub const State = struct {
    checked: bool = false,
    array: bool = false,
    readonly_array: bool = false,

    fn shadowed(self: *State, tree: *const ast.Tree, readonly: bool) bool {
        if (!self.checked) {
            for (tree.nodes.items(.data)) |data| {
                if (data != .binding_identifier) continue;
                const name = tree.string(data.binding_identifier.name);
                if (std.mem.eql(u8, name, "Array")) self.array = true;
                if (std.mem.eql(u8, name, "ReadonlyArray")) self.readonly_array = true;
            }
            self.checked = true;
        }
        return if (readonly) self.readonly_array else self.array;
    }
};

fn styleFor(options: *const core.Options, readonly: bool) core.TypescriptEslintArrayTypeStyle {
    if (readonly) return options.typescript_eslint_array_type_readonly_style orelse options.typescript_eslint_array_type_style;
    return options.typescript_eslint_array_type_style;
}

pub fn checkTypeReference(
    allocator: Allocator,
    diagnostics: *core.DiagnosticList,
    tree: *const ast.Tree,
    reference: ast.TSTypeReference,
    index: ast.NodeIndex,
    parent: ?ast.NodeIndex,
    options: *const core.Options,
    state: *State,
) Allocator.Error!void {
    const name = typeName(tree, reference.type_name) orelse return;
    const readonly = std.mem.eql(u8, name, "ReadonlyArray");
    if (!readonly and !std.mem.eql(u8, name, "Array")) return;
    const style = styleFor(options, readonly);
    if (style == .generic) return;
    const element = singleTypeArgument(tree, reference.type_arguments) orelse return;
    if (style == .array_simple and !isSimpleType(tree, element)) return;

    // Preserve which array is readonly and the precedence of the element.
    const wrap_array = readonly and parent != null and switch (tree.data(parent.?)) {
        .ts_array_type => true,
        .ts_indexed_access_type => |access| access.object_type == index,
        else => false,
    };
    const wrap_element = switch (tree.data(element)) {
        .ts_union_type, .ts_intersection_type, .ts_function_type, .ts_constructor_type, .ts_conditional_type, .ts_type_operator, .ts_infer_type => true,
        else => false,
    };
    const replacement = try std.fmt.allocPrint(allocator, "{s}{s}{s}{s}{s}[]{s}", .{
        if (wrap_array) "(" else "",
        if (readonly) "readonly " else "",
        if (wrap_element) "(" else "",
        sourceText(tree, element),
        if (wrap_element) ")" else "",
        if (wrap_array) ")" else "",
    });
    defer allocator.free(replacement);
    try report(allocator, diagnostics, tree, state, index, element, readonly, style, replacement);
}

pub fn checkArrayType(
    allocator: Allocator,
    diagnostics: *core.DiagnosticList,
    tree: *const ast.Tree,
    array_type: ast.TSArrayType,
    index: ast.NodeIndex,
    parent: ?ast.NodeIndex,
    options: *const core.Options,
    state: *State,
) Allocator.Error!void {
    const readonly = parent != null and switch (tree.data(parent.?)) {
        .ts_type_operator => |operator| operator.operator == .readonly,
        else => false,
    };
    const style = styleFor(options, readonly);
    const element = array_type.element_type;
    if (style == .array or (style == .array_simple and isSimpleType(tree, element))) return;

    const unwrapped = unwrapParenthesized(tree, element);
    // A parenthesized type can immediately follow a keyword, e.g. keyof(A | B)[].
    const start = tree.span(if (readonly) parent.? else index).start;
    const needs_space = start > 0 and std.ascii.isAlphanumeric(tree.source[start - 1]);
    const replacement = try std.fmt.allocPrint(allocator, "{s}{s}<{s}>", .{
        if (needs_space) " " else "",
        if (readonly) "ReadonlyArray" else "Array",
        sourceText(tree, unwrapped),
    });
    defer allocator.free(replacement);
    try report(allocator, diagnostics, tree, state, if (readonly) parent.? else index, unwrapped, readonly, style, replacement);
}

fn report(
    allocator: Allocator,
    diagnostics: *core.DiagnosticList,
    tree: *const ast.Tree,
    state: *State,
    index: ast.NodeIndex,
    element: ast.NodeIndex,
    readonly: bool,
    style: core.TypescriptEslintArrayTypeStyle,
    replacement: []const u8,
) Allocator.Error!void {
    const span = tree.span(index);
    const inner = tree.span(element);
    const generic = tree.data(index) == .ts_type_reference;
    const simple = isSimpleType(tree, element);
    const display = if (simple and inner.end - inner.start <= 80 and std.mem.indexOfAny(u8, sourceText(tree, element), "\r\n") == null)
        sourceText(tree, element)
    else
        "T";
    const qualifier: []const u8 = if (style != .array_simple) "" else if (generic) " for simple types" else " for non-simple types";
    const name: []const u8 = if (readonly) "ReadonlyArray" else "Array";
    const prefix: []const u8 = if (readonly) "readonly " else "";
    const message = if (generic)
        try std.fmt.allocPrint(allocator, "Array type using '{s}<{s}>' is forbidden{s}. Use '{s}{s}[]' instead.", .{ name, display, qualifier, prefix, display })
    else
        try std.fmt.allocPrint(allocator, "Array type using '{s}{s}[]' is forbidden{s}. Use '{s}<{s}>' instead.", .{ prefix, display, qualifier, name, display });
    defer allocator.free(message);

    if (state.shadowed(tree, readonly) or
        tree.commentsIn(.{ .start = span.start, .end = inner.start }).len != 0 or
        tree.commentsIn(.{ .start = inner.end, .end = span.end }).len != 0)
    {
        return core.addDiagnostic(allocator, diagnostics, .warning, id, message, span);
    }
    try core.addDiagnosticWithFix(allocator, diagnostics, .warning, id, message, span, .{ .span = span, .replacement = replacement });
}

fn singleTypeArgument(tree: *const ast.Tree, index: ast.NodeIndex) ?ast.NodeIndex {
    if (index == .null) return null;

    return switch (tree.data(index)) {
        .ts_type_parameter_instantiation => |instantiation| {
            const params = tree.extra(instantiation.params);
            if (params.len != 1) return null;
            return params[0];
        },
        else => null,
    };
}

fn isSimpleType(tree: *const ast.Tree, index: ast.NodeIndex) bool {
    if (index == .null) return false;

    var current = unwrapParenthesized(tree, index);
    while (tree.data(current) == .ts_type_reference) {
        const reference = tree.data(current).ts_type_reference;
        if (reference.type_arguments == .null) return true;
        const name = typeName(tree, reference.type_name) orelse return false;
        if (!std.mem.eql(u8, name, "Array")) return false;
        current = unwrapParenthesized(tree, singleTypeArgument(tree, reference.type_arguments) orelse return false);
    }
    return switch (tree.data(current)) {
        .ts_array_type => true,
        .ts_any_keyword,
        .ts_bigint_keyword,
        .ts_boolean_keyword,
        .ts_intrinsic_keyword,
        .ts_never_keyword,
        .ts_null_keyword,
        .ts_number_keyword,
        .ts_object_keyword,
        .ts_string_keyword,
        .ts_symbol_keyword,
        .ts_this_type,
        .ts_undefined_keyword,
        .ts_unknown_keyword,
        .ts_void_keyword,
        => true,
        else => false,
    };
}

fn unwrapParenthesized(tree: *const ast.Tree, index: ast.NodeIndex) ast.NodeIndex {
    var current = index;
    while (current != .null) {
        switch (tree.data(current)) {
            .ts_parenthesized_type => |parenthesized| current = parenthesized.type_annotation,
            else => return current,
        }
    }
    return current;
}

fn typeName(tree: *const ast.Tree, index: ast.NodeIndex) ?[]const u8 {
    if (index == .null) return null;

    return switch (tree.data(index)) {
        .identifier_reference => |identifier| tree.string(identifier.name),
        .identifier_name => |identifier| tree.string(identifier.name),
        else => null,
    };
}

fn sourceText(tree: *const ast.Tree, index: ast.NodeIndex) []const u8 {
    const span = tree.span(index);
    const start: usize = @intCast(span.start);
    const end: usize = @intCast(span.end);
    if (start > end or end > tree.source.len) return "Array<T>";
    return tree.source[start..end];
}
