const std = @import("std");
const lint = @import("utoo_lint");
const helpers = @import("../helpers.zig");

test "calls array elements and compound additions retain any operands" {
    const cases = [_]struct { source: []const u8, count: usize }{
        .{ .source = "type Reader<T>=()=>T; declare const read:Reader<any>; const result=read()+1;", .count = 1 },
        .{ .source = "type Values<T>=T[]; function f(x:Values<any>){return x[0]+1;}", .count = 1 },
        .{ .source = "type Reader<T=any>=()=>T; declare const read:Reader; const result=read()+1;", .count = 1 },
        .{ .source = "type Reader<T>=()=>T; type Outer<U>=Reader<U>; declare const read:Outer<any>; const result=read()+1;", .count = 1 },
        .{ .source = "type Values<T>=ReadonlyArray<T>; type Outer<U>=Values<U>; function f(x:Outer<any>){return x[0]+1;}", .count = 1 },
        .{ .source = "type Values<T=number>=T[]; function f(x:Values){return x[0]+1;}", .count = 0 },
        .{ .source = "type Reader<T extends any>=()=>T; declare const read:Reader<number>; const result=read()+1;", .count = 0 },
        .{ .source = "type Values<T extends any>=T[]; function f(x:Values<number>){return x[0]+1;}", .count = 0 },
        .{ .source = "function read<T,U=any>(x:T,y:U):U{return y;} const result=read<number>(1,2)+1;", .count = 1 },
        .{ .source = "function read():any{return 1;} const result=read()+1;", .count = 1 },
        .{ .source = "const read=():any=>1; const result=read()+1;", .count = 1 },
        .{ .source = "const read:()=>any=()=>1; const result=read()+1;", .count = 1 },
        .{ .source = "type Reader=()=>any; declare const read:Reader; const result=read()+1;", .count = 1 },
        .{ .source = "declare function read():any; const result=read()+1;", .count = 1 },
        .{ .source = "function read<T>(x:T):T{return x;} function f(x:any){return read(x)+1;}", .count = 1 },
        .{ .source = "function read<T>(x:T):T{return x;} function f(x:number){return read(x)+1;}", .count = 0 },
        .{ .source = "function read<T>(x:T):T{return x;} function f(x:any){return read<number>(x)+1;}", .count = 0 },
        .{ .source = "function read<T>(x:T):T{return x;} const result=read<any>(1)+1;", .count = 1 },
        .{ .source = "function read<T>(x:T):number{return 1;} function f(x:any){return read(x)+1;}", .count = 0 },
        .{ .source = "function read<T,U>(x:T,y:U):U{return y;} function f(x:any){return read(x,1)+1;}", .count = 0 },
        .{ .source = "function read<T,U>(x:T,y:U):T{return x;} function f(x:any){return read(x,1)+1;}", .count = 1 },
        .{ .source = "function f(x:any[]){return x[0]+1;}", .count = 1 },
        .{ .source = "function f(x:Array<any>){return x[0]+1;}", .count = 1 },
        .{ .source = "type Values=ReadonlyArray<any>; function f(x:Values,i:number){return x[i]+1;}", .count = 1 },
        .{ .source = "function f(x:number[]){return x[0]+1;}", .count = 0 },
        .{ .source = "function f(x:any[]){return x.length+1;}", .count = 0 },
        .{ .source = "function f(x:any[]){return x[\"0\"]+1;}", .count = 1 },
        .{ .source = "function f(x:any){let result=1;result+=x;return result;}", .count = 1 },
        .{ .source = "function f(x:number){let result=1;result+=x;return result;}", .count = 0 },
        .{ .source = "function f(x:any){let result=1;result-=x;return result;}", .count = 0 },
        .{ .source = "function f(x:any){let result:any=1;result+=1;return result;}", .count = 1 },
        .{ .source = "function read():number{return 1;} const result=read()+1;", .count = 0 },
        .{ .source = "function read():any{return 1;} function f(read:()=>number){return read()+1;}", .count = 0 },
    };
    for (cases) |case| {
        var options = lint.Options.allDisabled();
        options.typescript_eslint_restrict_plus_operands = true;
        options.typescript_eslint_restrict_plus_operands_allow_any = false;
        var result = try lint.lintSource(std.testing.allocator, case.source, "fixture.ts", options);
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(case.count, helpers.countRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id));
    }
}

test "legacy checkCompoundAssignments is the inverse of skipCompoundAssignments" {
    const cases = [_]struct { config: []const u8, count: usize }{
        .{ .config = "[\"warn\",{\"checkCompoundAssignments\":false}]", .count = 1 },
        .{ .config = "[\"warn\",{\"checkCompoundAssignments\":true}]", .count = 2 },
        .{ .config = "[\"warn\",{\"checkCompoundAssignments\":true,\"skipCompoundAssignments\":true}]", .count = 1 },
        .{ .config = "[\"warn\",{\"checkCompoundAssignments\":false,\"skipCompoundAssignments\":false}]", .count = 2 },
        .{ .config = "\"warn\"", .count = 2 },
    };
    const rule = lint.rules.typescript_eslint_restrict_plus_operands.id;
    var options = lint.Options.allDisabled();
    for (cases) |case| {
        var config = try std.json.parseFromSlice(std.json.Value, std.testing.allocator, case.config, .{});
        defer config.deinit();
        try options.setByRuleConfigValue(rule, config.value);
        const source = "let total: number = 1; total += 'x'; total + 'x';";
        var result = try lint.lintSource(std.testing.allocator, source, "fixture.ts", options);
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(case.count, helpers.countRule(result, rule));
    }

    var bad = try std.json.parseFromSlice(std.json.Value, std.testing.allocator, "[\"warn\",{\"checkCompoundAssignments\":1}]", .{});
    defer bad.deinit();
    try std.testing.expectError(error.UnsupportedRuleConfigValue, options.setByRuleConfigValue(rule, bad.value));
}

test "configured skipCompoundAssignments leaves ordinary addition enabled" {
    for ([_]bool{ false, true }) |skip| {
        var config = try std.json.parseFromSlice(std.json.Value, std.testing.allocator, if (skip)
            "[\"error\",{\"allowAny\":false,\"skipCompoundAssignments\":true}]"
        else
            "[\"error\",{\"allowAny\":false,\"skipCompoundAssignments\":false}]", .{});
        defer config.deinit();
        var options = lint.Options.allDisabled();
        try options.setByRuleConfigValue(lint.rules.typescript_eslint_restrict_plus_operands.id, config.value);
        var result = try lint.lintSource(std.testing.allocator, "function f(x:any){let result=1;result+=x;return x+1;}", "fixture.ts", options);
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(@as(usize, if (skip) 1 else 2), helpers.countRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id));
    }
}

test "reports @typescript-eslint/restrict-plus-operands for mixed and invalid primitive operands" {
    const source =
        \\const count: number = 1;
        \\const label: string = "items";
        \\const enabled: boolean = true;
        \\const mystery: unknown = 1;
        \\count + label;
        \\enabled + count;
        \\mystery + count;
        \\1 + "x";
    ;

    var result = try lint.lintSource(std.testing.allocator, source, "fixture.ts", .{
        .no_unused_expressions = false,
        .typescript_eslint_no_unused_expressions = false,
        .no_unused_vars = false,
        .typescript_eslint_no_unused_vars = false,
        .parser_semantic_errors = false,
    });
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(@as(usize, 4), helpers.countRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id));
    for (result.diagnostics) |diagnostic| {
        if (std.mem.eql(u8, diagnostic.rule_id, lint.rules.typescript_eslint_restrict_plus_operands.id)) {
            try std.testing.expectEqual(lint.Severity.warning, diagnostic.severity);
        }
    }
}

test "allows @typescript-eslint/restrict-plus-operands compatible primitive operands" {
    const source =
        \\const left: number = 1;
        \\const right: number = 2;
        \\const first: string = "a";
        \\const second: string = "b";
        \\left + right;
        \\first + second;
        \\(1 as number) + <number>2;
    ;

    var result = try lint.lintSource(std.testing.allocator, source, "fixture.ts", .{
        .no_unused_expressions = false,
        .typescript_eslint_no_unused_expressions = false,
        .no_unused_vars = false,
        .typescript_eslint_no_unused_vars = false,
        .parser_semantic_errors = false,
    });
    defer result.deinit(std.testing.allocator);

    try std.testing.expect(!helpers.hasRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id));
}

test "supports configured @typescript-eslint/restrict-plus-operands allowNumberAndString" {
    const source =
        \\const count: number = 1;
        \\const label: string = "items";
        \\const enabled: boolean = true;
        \\const mystery: unknown = 1;
        \\count + label;
        \\enabled + count;
        \\mystery + count;
        \\1 + "x";
    ;

    var config = try std.json.parseFromSlice(
        std.json.Value,
        std.testing.allocator,
        "[\"error\",{\"allowNumberAndString\":true}]",
        .{},
    );
    defer config.deinit();

    var options = lint.Options{
        .no_unused_expressions = false,
        .typescript_eslint_no_unused_expressions = false,
        .no_unused_vars = false,
        .typescript_eslint_no_unused_vars = false,
        .parser_semantic_errors = false,
    };
    try options.setByRuleConfigValue("@typescript-eslint/restrict-plus-operands", config.value);

    var result = try lint.lintSource(std.testing.allocator, source, "fixture.ts", options);
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(@as(usize, 2), helpers.countRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id));
}

test "can disable @typescript-eslint/restrict-plus-operands" {
    const source =
        \\const count: number = 1;
        \\const label: string = "items";
        \\count + label;
    ;

    var result = try lint.lintSource(std.testing.allocator, source, "fixture.ts", .{
        .typescript_eslint_restrict_plus_operands = false,
        .no_unused_expressions = false,
        .typescript_eslint_no_unused_expressions = false,
        .no_unused_vars = false,
        .typescript_eslint_no_unused_vars = false,
        .parser_semantic_errors = false,
    });
    defer result.deinit(std.testing.allocator);

    try std.testing.expect(!helpers.hasRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id));
}

test "explicit any operands respect allowAny" {
    const sources = [_][]const u8{
        "export function example(value: any) { return value + 1; }",
        "export function example(value: any) { return 1 + value; }",
        "const value: any = 1; export const result = value + 1;",
        "export const result = (1 as any) + 1;",
    };
    for ([_][]const u8{ "[\"error\",{\"allowAny\":false}]", "[\"error\",{\"allowAny\":true}]", "error" }) |config_source| {
        const json_source = if (std.mem.eql(u8, config_source, "error")) "\"error\"" else config_source;
        var config = try std.json.parseFromSlice(std.json.Value, std.testing.allocator, json_source, .{});
        defer config.deinit();
        var options = lint.Options.allDisabled();
        try options.setByRuleConfigValue(lint.rules.typescript_eslint_restrict_plus_operands.id, config.value);
        for (sources) |source| {
            var result = try lint.lintSource(std.testing.allocator, source, "fixture.ts", options);
            defer result.deinit(std.testing.allocator);
            const count: usize = if (std.mem.indexOf(u8, config_source, "false") != null) 1 else 0;
            try std.testing.expectEqual(count, helpers.countRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id));
        }
    }
}

test "imported explicit any operands respect allowAny" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(std.testing.io, "src");
    try tmp.dir.writeFile(std.testing.io, .{
        .sub_path = "src/values.ts",
        .data =
        \\export function readAny(): any { return 1; }
        \\export const anyValue: any = 1;
        \\export function readNumber(): number { return 1; }
        \\export const numberValue: number = 1;
        ,
    });
    try tmp.dir.writeFile(std.testing.io, .{
        .sub_path = "src/arrow-values.ts",
        .data = "export const readAny = (): any => 1;\n",
    });
    try tmp.dir.writeFile(std.testing.io, .{
        .sub_path = "src/typed-values.ts",
        .data = "export const readAny: () => any = () => 1;\n",
    });
    try tmp.dir.writeFile(std.testing.io, .{
        .sub_path = "src/declarations.d.ts",
        .data =
        \\export declare const value: any;
        \\export declare function read(): any;
        ,
    });
    try tmp.dir.writeFile(std.testing.io, .{
        .sub_path = "src/js-values.js",
        .data = "export const value = 1;\n",
    });
    try tmp.dir.writeFile(std.testing.io, .{
        .sub_path = "src/js-values.d.ts",
        .data = "export declare const value: any;\n",
    });
    try tmp.dir.createDirPath(std.testing.io, "src/dir-values");
    try tmp.dir.writeFile(std.testing.io, .{
        .sub_path = "src/dir-values.js",
        .data = "export const value = 1;\n",
    });
    try tmp.dir.writeFile(std.testing.io, .{
        .sub_path = "src/dir-values/index.d.ts",
        .data = "export declare const value: any;\n",
    });
    try tmp.dir.writeFile(std.testing.io, .{
        .sub_path = "src/jsx-values.jsx",
        .data = "export const value = 1;\n",
    });
    try tmp.dir.writeFile(std.testing.io, .{
        .sub_path = "src/jsx-values.ts",
        .data = "export const value: number = 1;\n",
    });
    try tmp.dir.writeFile(std.testing.io, .{
        .sub_path = "src/jsx-values.tsx",
        .data = "export const value: any = 1;\n",
    });

    const file_path = try std.fs.path.resolve(std.testing.allocator, &.{
        ".zig-cache",
        "tmp",
        &tmp.sub_path,
        "src",
        "entry.ts",
    });
    defer std.testing.allocator.free(file_path);

    const cases = [_]struct { source: []const u8, count: usize }{
        .{ .source = "import { readAny } from './values'; readAny() + 1;", .count = 1 },
        .{ .source = "import { anyValue } from './values'; 1 + anyValue;", .count = 1 },
        .{ .source = "import { readAny } from './arrow-values'; readAny() + 1;", .count = 1 },
        .{ .source = "import { readAny } from './typed-values'; readAny() + 1;", .count = 1 },
        .{ .source = "import { value } from './declarations'; value + 1;", .count = 1 },
        .{ .source = "import { read } from './declarations'; read() + 1;", .count = 1 },
        .{ .source = "import { value } from './js-values'; value + 1;", .count = 1 },
        .{ .source = "import { value } from './js-values.js'; value + 1;", .count = 1 },
        .{ .source = "import { value } from './dir-values'; value + 1;", .count = 1 },
        .{ .source = "import { value } from './jsx-values.jsx'; value + 1;", .count = 1 },
        .{ .source = "import { readNumber } from './values'; readNumber() + 1;", .count = 0 },
        .{ .source = "import { numberValue } from './values'; numberValue + 1;", .count = 0 },
        .{ .source = "import { anyValue } from './values'; if (typeof anyValue === 'number') { anyValue + 1; }", .count = 0 },
        .{ .source = "import { anyValue } from './values'; function numeric(anyValue: number) { return anyValue + 1; }", .count = 0 },
        .{ .source = "import { readAny as renamedRead, anyValue as renamedValue } from './values'; renamedRead() + renamedValue;", .count = 2 },
    };
    for ([_]bool{ false, true }) |allow_any| {
        var options = lint.Options.allDisabled();
        options.typescript_eslint_restrict_plus_operands = true;
        options.typescript_eslint_restrict_plus_operands_allow_any = allow_any;
        for (cases) |case| {
            var result = try lint.lintSourceWithIo(std.testing.allocator, std.testing.io, case.source, file_path, options);
            defer result.deinit(std.testing.allocator);
            const expected: usize = if (allow_any) 0 else case.count;
            const actual = helpers.countRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id);
            if (actual != expected) std.debug.print("imported operand case: {s}, allowAny={}\n", .{ case.source, allow_any });
            try std.testing.expectEqual(expected, actual);
        }
    }
}

test "addition operand types follow scoped bindings" {
    var options = lint.Options.allDisabled();
    options.typescript_eslint_restrict_plus_operands = true;
    options.typescript_eslint_restrict_plus_operands_allow_any = false;
    const sources = [_][]const u8{
        "function numeric(value: number) { return value + 1; } function dynamic(value: any) { return value + 1; }",
        "function dynamic(value: any) { return value + 1; } function numeric(value: number) { return value + 1; }",
        "const value: any = 1; function numeric(value: number) { return value + 1; } value + 1;",
        "const value: any = 1; function numeric(value = 0) { return value + 1; } value + 1;",
    };
    for (sources) |source| {
        var result = try lint.lintSource(std.testing.allocator, source, "fixture.ts", options);
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(@as(usize, 1), helpers.countRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id));
    }
    options.typescript_eslint_restrict_plus_operands_allow_any = true;
    var result = try lint.lintSource(std.testing.allocator, "(1 as any) + true; false + (1 as any); (1 as any) + 2;", "fixture.ts", options);
    defer result.deinit(std.testing.allocator);
    try std.testing.expectEqual(@as(usize, 2), helpers.countRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id));
    for (result.diagnostics) |diagnostic| try std.testing.expect(std.mem.indexOf(u8, diagnostic.message, "`boolean`") != null);
}

test "implicit any parameters and any members respect allowAny" {
    const sources = [_][]const u8{
        "export function example(value) { return value + 1; }",
        "export const example = value => value + 1;",
        "export const example = function(value) { return 1 + value; };",
        "export default (value) => value + 1;",
        "export function example(value: unknown) { return (value as any).count + 1; }",
        "export function example(value: any) { return value.nested.count + 1; }",
        "export function example(value: any) { return value['count'] + 1; }",
        "export function example(value: any) { return value?.nested!.count + 1; }",
        "export function example(value = (0 as any)) { return value + 1; }",
        "const value = 0; function example(value) { return value + 1; }",
    };
    for ([_]bool{ false, true }) |allow_any| {
        var options = lint.Options.allDisabled();
        options.typescript_eslint_restrict_plus_operands = true;
        options.typescript_eslint_restrict_plus_operands_allow_any = allow_any;
        for (sources) |source| {
            var result = try lint.lintSource(std.testing.allocator, source, "fixture.ts", options);
            defer result.deinit(std.testing.allocator);
            try std.testing.expectEqual(if (allow_any) @as(usize, 0) else @as(usize, 1), helpers.countRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id));
        }
    }
}

test "does not classify inferred and contextual parameters as implicit any" {
    const sources = [_][]const u8{
        "function example(value = 0) { return value + 1; }",
        "function example(value = 'x') { return value + 'y'; }",
        "const example = (value = 0) => value + 1;",
        "const example: (value: number) => number = value => value + 1;",
        "const example: (value: number) => number = function(value) { return value + 1; };",
        "[1, 2].map(value => value + 1);",
        "[1, 2].map(function(value) { return value + 1; });",
        "function example({ value }: { value: number }) { return value + 1; }",
        "function example(value: { count: number }) { return value.count + 1; }",
        "const example: (value: number) => number = (value = (0 as any)) => value + 1;",
        "[1, 2].map((value = (0 as any)) => value + 1);",
        "[1, 2].map(function(value = (0 as any)) { return value + 1; });",
        "function example(value: unknown) { return (value as any as { count: number }).count + 1; }",
        "type Data = { count: number }; function example(value: unknown) { return (value as any as Data).count + 1; }",
        "function example(value: unknown) { return (<{ count: number }><any>value).count + 1; }",
        "function example<T>(value: T) { return value + 1; }",
    };
    var options = lint.Options.allDisabled();
    options.typescript_eslint_restrict_plus_operands = true;
    options.typescript_eslint_restrict_plus_operands_allow_any = false;
    for (sources) |source| {
        var result = try lint.lintSource(std.testing.allocator, source, "fixture.ts", options);
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(@as(usize, 0), helpers.countRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id));
    }
}

test "resolves scoped aliases and typed properties for addition" {
    const cases = [_]struct { source: []const u8, count: usize }{
        .{ .source = "type Value=any; function example(a:Value){return a+1;}", .count = 1 },
        .{ .source = "type First=any; type Value=First; function example(a:Value){return a+1;}", .count = 1 },
        .{ .source = "interface Data{value:any} function example(a:Data){return a.value+1;}", .count = 1 },
        .{ .source = "type Data={value:any}; function example(a:Data){return a['value']+1;}", .count = 1 },
        .{ .source = "interface Base{value:any} interface Data extends Base{} function example(a:Data){return a.value+1;}", .count = 1 },
        .{ .source = "interface Data{nested:{value:any}} function example(a:Data){return a.nested.value+1;}", .count = 1 },
        .{ .source = "type Value=any; interface Data{value:Value} function example(a:Data){return a?.value+1;}", .count = 1 },
        .{ .source = "type Value=any; function example(){const a=0 as Value; return a+1;}", .count = 1 },
        .{ .source = "type Value=number; function example(a:Value){return a+1;}", .count = 0 },
        .{ .source = "interface Data{value:number} function example(a:Data){return a.value+1;}", .count = 0 },
        .{ .source = "type Value=any; function example(){type Value=number; const a:Value=0;return a+1;}", .count = 0 },
        .{ .source = "type Value=any; function example<Value extends number>(a:Value){return a+1;}", .count = 0 },
        .{ .source = "interface Data{value:any} function example(){interface Data{value:number} const a:Data={value:0};return a.value+1;}", .count = 0 },
        .{ .source = "type Value=Value; function example(a:Value){return a+1;}", .count = 0 },
    };
    for ([_]bool{ false, true }) |allow_any| {
        var options = lint.Options.allDisabled();
        options.typescript_eslint_restrict_plus_operands = true;
        options.typescript_eslint_restrict_plus_operands_allow_any = allow_any;
        for (cases) |case| {
            var result = try lint.lintSource(std.testing.allocator, case.source, "fixture.ts", options);
            defer result.deinit(std.testing.allocator);
            try std.testing.expectEqual(if (allow_any) @as(usize, 0) else case.count, helpers.countRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id));
        }
    }
}

test "does not infer reassigned variables from stale initializers" {
    const cases = [_][]const u8{
        "let value=null; value=1; value+1;",
        "var value=null; value=1; value+1;",
        "let value=null; [value]=[1]; value+1;",
        "let value=null; function change(){value=1;} change(); value+1;",
    };
    var options = lint.Options.allDisabled();
    options.typescript_eslint_restrict_plus_operands = true;
    options.typescript_eslint_restrict_plus_operands_allow_any = false;
    for (cases) |source| {
        var result = try lint.lintSource(std.testing.allocator, source, "fixture.ts", options);
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(@as(usize, 0), helpers.countRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id));
    }
}

test "callbacks to any callees have uncontextualized parameters" {
    const cases = [_]struct { source: []const u8, count: usize }{
        .{ .source = "function example(items:any){return items.map((value,index)=>index+1);}", .count = 1 },
        .{ .source = "function example(items:any){return items['map'](function(value,index){return index+1;});}", .count = 1 },
        .{ .source = "type Dynamic=any; function example(items:Dynamic){return items?.map((value,index)=>index+1);}", .count = 1 },
        .{ .source = "interface Data{map:any} function example(items:Data){return items.map((value,index)=>index+1);}", .count = 1 },
        .{ .source = "function example(fn:any){return fn((value)=>value+1);}", .count = 1 },
        .{ .source = "function example(fn:any){return fn(({value})=>value+1);}", .count = 1 },
        .{ .source = "function example(fn:any){return fn(({data:{value}})=>value+1);}", .count = 1 },
        .{ .source = "function example(fn:any){return fn(([value])=>value+1);}", .count = 1 },
        .{ .source = "function example(fn:any){return fn(({value}:{value:any})=>value+1);}", .count = 1 },
        .{ .source = "function example(fn:any){return fn(({value}:{value:number})=>value+1);}", .count = 0 },
        .{ .source = "function example(fn:any){return fn(({value=0})=>value+1);}", .count = 0 },
        .{ .source = "function example(fn:any){return fn(([value]:number[])=>value+1);}", .count = 0 },
        .{ .source = "function example(items:{value:number}[]){return items.map(({value})=>value+1);}", .count = 0 },

        .{ .source = "const callback:any=(value)=>value+1;", .count = 1 },
        .{ .source = "function example(items:number[]){return items.map((value,index)=>index+1);}", .count = 0 },
        .{ .source = "function example(items:any){return items.map((value,index:number)=>index+1);}", .count = 0 },
        .{ .source = "function example(items:any){return items.map((value,index=0)=>index+1);}", .count = 0 },
        .{ .source = "function example(items:any){return items.map((value,index:number=0 as any)=>index+1);}", .count = 0 },
        .{ .source = "function example(fn:(cb:(value:number)=>number)=>number){return fn(value=>value+1);}", .count = 0 },
        .{ .source = "function example(items:any){function inner(items:number[]){return items.map((value,index)=>index+1);} return inner([]);}", .count = 0 },
    };
    for ([_]bool{ false, true }) |allow_any| {
        var options = lint.Options.allDisabled();
        options.typescript_eslint_restrict_plus_operands = true;
        options.typescript_eslint_restrict_plus_operands_allow_any = allow_any;
        for (cases) |case| {
            var result = try lint.lintSource(std.testing.allocator, case.source, "fixture.ts", options);
            defer result.deinit(std.testing.allocator);
            try std.testing.expectEqual(if (allow_any) @as(usize, 0) else case.count, helpers.countRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id));
        }
    }
}

test "typeof guards narrow operands only on the corresponding live path" {
    const cases = [_]struct { source: []const u8, count: usize }{
        .{ .source = "function example(a:unknown){if(typeof a==='number'){return a+1;}return 0;}", .count = 0 },
        .{ .source = "function example(a:unknown){if(typeof a!=='number')return 0;return a+1;}", .count = 0 },
        .{ .source = "function example(a:unknown){if(typeof a==='string')return a+'x';return '';}", .count = 0 },
        .{ .source = "function example(a:unknown){if('number'===typeof a)return a+1;return 0;}", .count = 0 },
        .{ .source = "function example(a:unknown){if(typeof a!=='number'){}else{return a+1;}return 0;}", .count = 0 },
        .{ .source = "function example(a:unknown){if(typeof a!=='number'){throw new Error();}return a+1;}", .count = 0 },
        .{ .source = "function example(a:unknown){if(!(typeof a==='number'))return 0;return a+1;}", .count = 0 },
        .{ .source = "function example(a:unknown,flag:boolean){if(flag && typeof a==='number')return a+1;return 0;}", .count = 0 },
        .{ .source = "function example(a:unknown,flag:boolean){if(typeof a!=='number'||flag)return 0;return a+1;}", .count = 0 },
        .{ .source = "function example(a:unknown){return typeof a==='number' && a+1;}", .count = 0 },
        .{ .source = "function example(a:unknown){return typeof a==='number' ? a+1 : 0;}", .count = 0 },
        .{ .source = "function example(a:unknown,other:unknown){if(typeof a==='number'){const inner=()=>{a=other;};return a+1;}return 0;}", .count = 0 },
        .{ .source = "function example(a:unknown,other:unknown,flag:boolean){if(typeof a==='number'){while(flag){console.log(a+1);a=other;}}}", .count = 1 },
        .{ .source = "function example(a:unknown,other:unknown,flag:boolean){while(flag){if(typeof a==='number'){console.log(a+1);}a=other;}}", .count = 0 },
        .{ .source = "function example(a:unknown,other:unknown){while(typeof a==='number'){console.log(a+1);a=other;}}", .count = 0 },
        .{ .source = "function example(a:unknown,other:unknown,flag:boolean){if(typeof a==='number'){for(;flag;){console.log(a+1);a=other;}}}", .count = 1 },
        .{ .source = "function example(a:any){a=1;return a+1;}", .count = 1 },
        .{ .source = "function example(a:any){if(typeof a==='number'){a=1;return a+1;}return 0;}", .count = 1 },
        .{ .source = "function example(a:unknown){a=1;return a+1;}", .count = 1 },
        .{ .source = "function example(a:any,values:any[]){if(typeof a==='number'){for(a of values){}return a+1;}return 0;}", .count = 1 },
        .{ .source = "function example(a:any,values:any[]){if(typeof a==='number'){for(a of values){console.log(a+1);}}}", .count = 1 },
        .{ .source = "function example(a:any,values:object){if(typeof a==='number'){for(a in values){}return a+1;}return 0;}", .count = 1 },
        .{ .source = "function example(a:any,values:any[]){for(a of values){if(typeof a==='number')console.log(a+1);}}", .count = 0 },
        .{ .source = "function example(a:unknown){return a+1;}", .count = 1 },
        .{ .source = "function example(a:unknown,b=a+1){if(typeof a!=='number')throw 0;}", .count = 1 },
        .{ .source = "function example(a:unknown){if(typeof a==='number'){}return a+1;}", .count = 1 },
        .{ .source = "function example(a:unknown){if(typeof a==='number')return 0;return a+1;}", .count = 1 },
        .{ .source = "function example(a:unknown,flag:boolean){if(typeof a!=='number'){if(flag)return 0;}return a+1;}", .count = 1 },
        .{ .source = "function example(a:unknown,flag:boolean){if(typeof a==='number'||flag)return a+1;return 0;}", .count = 1 },
        .{ .source = "function example(a:unknown,other:unknown){if(typeof a!=='number')return 0;a=other;return a+1;}", .count = 1 },
        .{ .source = "function example(a:unknown,other:unknown){if(typeof a==='number'){[a]=[other];return a+1;}return 0;}", .count = 1 },
        .{ .source = "function example(a:unknown,other:unknown,flag:boolean){if(typeof a==='number'){while(flag){a=other;}return a+1;}return 0;}", .count = 1 },
        .{ .source = "function example(a:unknown){if(typeof a==='number'){function inner(a:unknown){return a+1;}return inner(a);}return 0;}", .count = 1 },
        .{ .source = "function example(a:unknown){function inner(){if(typeof a!=='number')return 0;}return a+1;}", .count = 1 },
        .{ .source = "function example(a:unknown,other:unknown){if(typeof a==='number' && (a=other,true)){return a+1;}return 0;}", .count = 1 },
    };
    var options = lint.Options.allDisabled();
    options.typescript_eslint_restrict_plus_operands = true;
    options.typescript_eslint_restrict_plus_operands_allow_any = false;
    for (cases) |case| {
        var result = try lint.lintSource(std.testing.allocator, case.source, "fixture.ts", options);
        defer result.deinit(std.testing.allocator);
        const count = helpers.countRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id);
        if (count != case.count) std.debug.print("flow case: {s}\n", .{case.source});
        try std.testing.expectEqual(case.count, count);
    }
}

test "bigint addition accepts matching operands and rejects mixed numeric types" {
    const cases = [_]struct { source: []const u8, count: usize }{
        .{ .source = "export function example(a:bigint,b:bigint){return a+b;}", .count = 0 },
        .{ .source = "export const result=1n+2n+3n;", .count = 0 },
        .{ .source = "export function example(a:bigint,b:number){return a+b;}", .count = 1 },
        .{ .source = "export const result=1+2n;", .count = 1 },
        .{ .source = "export const result=1n+2;", .count = 1 },
        .{ .source = "export const result=1+2;", .count = 0 },
    };
    for ([_]bool{ false, true }) |allow_number_and_string| {
        var options = lint.Options.allDisabled();
        options.typescript_eslint_restrict_plus_operands = true;
        options.typescript_eslint_restrict_plus_operands_allow_number_and_string = allow_number_and_string;
        options.typescript_eslint_restrict_plus_operands_allow_any = false;
        for (cases) |case| {
            var result = try lint.lintSource(std.testing.allocator, case.source, "fixture.ts", options);
            defer result.deinit(std.testing.allocator);
            try std.testing.expectEqual(case.count, helpers.countRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id));
        }
    }
}

test "bigint results do not mask invalid operand diagnostics" {
    var options = lint.Options.allDisabled();
    options.typescript_eslint_restrict_plus_operands = true;
    const cases = [_][]const u8{ "1n + 2n + true;", "true + (1n + 2n);" };
    for (cases) |source| {
        var result = try lint.lintSource(std.testing.allocator, source, "fixture.ts", options);
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(@as(usize, 1), helpers.countRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id));
        try std.testing.expect(std.mem.indexOf(u8, result.diagnostics[0].message, "Got `boolean`") != null);
    }
}

test "any call results propagate through chained calls without erasing typed controls" {
    const cases = [_]struct { source: []const u8, count: usize }{
        .{ .source = "export function example(items:any){return items.map((value,index)=>index+1);}", .count = 1 },
        .{ .source = "export function example(items:any){return items.map(value=>value).map((value,index)=>index+1);}", .count = 1 },
        .{ .source = "export function example(items:any){return items.slice(0).map((value,index)=>index+1);}", .count = 1 },
        .{ .source = "export function example(items:any){return items.map(value=>value).slice(0).map((value,index)=>index+1);}", .count = 1 },
        .{ .source = "export function example(items:number[]){return items.map(value=>value).slice(0).map((value,index)=>index+1);}", .count = 0 },
        .{ .source = "export function example(items:any){return items?.slice(0)?.map((value,index)=>index+1);}", .count = 1 },
        .{ .source = "export function example(items:any){return items['slice'](0)['map'](function(value,index){return index+1;});}", .count = 1 },
        .{ .source = "export function example(items:any){const sliced=items.slice(0);return sliced.map((value,index)=>index+1);}", .count = 1 },
        .{ .source = "export function example(items:any){return items.slice(0).map(({value})=>value+1);}", .count = 1 },
        .{ .source = "export function example(items:any){return items.slice(0).map((value,index:number)=>index+1);}", .count = 0 },
        .{ .source = "export function example(items:any){return items.slice(0).map((value,index=0)=>index+1);}", .count = 0 },
        .{ .source = "export function example(items:any){return (items.slice(0) as number[]).map((value,index)=>index+1);}", .count = 0 },
        .{ .source = "export function example(items:{slice:(start:number)=>number[]}){return items.slice(0).map((value,index)=>index+1);}", .count = 0 },
        .{ .source = "export function example(fn:any){return fn()+1;}", .count = 1 },
        .{ .source = "export function example(items:any){function inner(items:number[]){return items.slice(0).map((value,index)=>index+1);}return inner([]);}", .count = 0 },
    };
    for ([_]bool{ false, true }) |allow_any| {
        var options = lint.Options.allDisabled();
        options.typescript_eslint_restrict_plus_operands = true;
        options.typescript_eslint_restrict_plus_operands_allow_any = allow_any;
        for (cases) |case| {
            var result = try lint.lintSource(std.testing.allocator, case.source, "fixture.ts", options);
            defer result.deinit(std.testing.allocator);
            const expected: usize = if (allow_any) 0 else case.count;
            const actual = helpers.countRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id);
            if (actual != expected) std.debug.print("call chain case: {s}\n", .{case.source});
            try std.testing.expectEqual(expected, actual);
        }
    }
}

test "destructured any sources retain their type through defaults and callback chains" {
    const cases = [_]struct { source: []const u8, count: usize }{
        .{ .source = "declare const source: {value:number}; declare const fallback:any; const {value}=source||fallback; value+1;", .count = 0 },
        .{ .source = "declare const source: {value:number}; declare const fallback:any; const {value}=source??fallback; value+1;", .count = 0 },
        .{ .source = "declare const source: {value:number}; declare const fallback:any; (source||fallback).value+1;", .count = 0 },
        .{ .source = "function f(input:any){const {value}=input;return value+1;}", .count = 1 },
        .{ .source = "function f(input:any){const {items}=input;return items.map((v,i)=>i+1);}", .count = 1 },
        .{ .source = "function f(input:{items:any}){const {items}=input;return items.map((v,i)=>i+1);}", .count = 1 },
        .{ .source = "function f(input:any){const {items=[]}=input;return items.map((v,i)=>i+1);}", .count = 1 },
        .{ .source = "function f(input:any){const {items}=input||{};return items.slice(0).map((v,i)=>i+1);}", .count = 1 },
        .{ .source = "function f(input:any){const {value:renamed}=input??{};return renamed+1;}", .count = 1 },
        .{ .source = "function f(input:{nested:any}){const {nested:{value}}=input;return value+1;}", .count = 1 },
        .{ .source = "function f(input:{value:number}){const {value}=input;return value+1;}", .count = 0 },
        .{ .source = "function f(input:{items:number[]}){const {items}=input;return items.map((v,i)=>i+1);}", .count = 0 },
        .{ .source = "function f(input:{value:string}){const {value}=input;return value+1;}", .count = 1 },
        .{ .source = "function f(input:any){const {value}=input;return typeof value === \"number\" ? value+1 : 0;}", .count = 0 },
        .{ .source = "function f(input:any){const {value}=input;return (value as number)+1;}", .count = 0 },
    };
    for (cases) |case| {
        var options = lint.Options.allDisabled();
        options.typescript_eslint_restrict_plus_operands = true;
        options.typescript_eslint_restrict_plus_operands_allow_any = false;
        var result = try lint.lintSource(std.testing.allocator, case.source, "fixture.ts", options);
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(case.count, helpers.countRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id));
    }
}

test "restrict-plus-operands reports once in either semantic dispatch path" {
    const source = "export function example(value:any){return value+1;}";
    var options = lint.Options.allDisabled();
    options.typescript_eslint_restrict_plus_operands = true;
    options.typescript_eslint_restrict_plus_operands_allow_any = false;
    for ([_]?std.Io{ null, std.testing.io }) |io| {
        var result = try lint.lintSourceWithIo(std.testing.allocator, io, source, "fixture.ts", options);
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(@as(usize, 1), helpers.countRule(result, lint.rules.typescript_eslint_restrict_plus_operands.id));
        try std.testing.expect(options.typescript_eslint_restrict_plus_operands);
        try std.testing.expect(!options.typescript_eslint_restrict_plus_operands_allow_any);
    }
}

test "restrict-plus-operands highlights each invalid operand and preserves pair diagnostics" {
    const cases = [_]struct { source: []const u8, spans: []const []const u8 }{
        .{ .source = "function f(x: any) { return (x.value) + 1; }", .spans = &.{"x.value"} },
        .{ .source = "function f(x: any) { return 1 + ((x.items.length)); }", .spans = &.{"x.items.length"} },
        .{ .source = "function f(x: any) { return 1 + (x.items[0].value || 1); }", .spans = &.{"x.items[0].value || 1"} },
        .{ .source = "function f(x: any) { let total = 0; total += x; }", .spans = &.{"x"} },
        .{ .source = "function f(value: any, other) { return value + other; }", .spans = &.{ "value", "other" } },
        .{ .source = "function f(x: any) { return 1 + (x as any); }", .spans = &.{"x as any"} },
        .{ .source = "function f(x: unknown) { return 1 + x; }", .spans = &.{"x"} },
        .{ .source = "function f(x: boolean) { return x + 1; }", .spans = &.{"x"} },
        .{ .source = "function f(x: bigint) { return x + 1; }", .spans = &.{"x + 1"} },
        .{ .source = "function f(a: any, b: any) { return (a + b) + 1; }", .spans = &.{ "a", "a + b", "b" } },
    };
    var options = lint.Options.allDisabled();
    options.typescript_eslint_restrict_plus_operands = true;
    options.typescript_eslint_restrict_plus_operands_allow_any = false;
    for (cases) |case| {
        var result = try lint.lintSource(std.testing.allocator, case.source, "fixture.ts", options);
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(case.spans.len, result.diagnostics.len);
        for (case.spans) |expected| {
            for (result.diagnostics) |diagnostic| {
                if (std.mem.eql(u8, expected, case.source[diagnostic.span.start..diagnostic.span.end])) break;
            } else return error.MissingOperandSpan;
        }
    }
}

test "restrict-plus-operands keeps allowAny for a pair of any operands" {
    var options = lint.Options.allDisabled();
    options.typescript_eslint_restrict_plus_operands = true;
    options.typescript_eslint_restrict_plus_operands_allow_any = true;
    var result = try lint.lintSource(std.testing.allocator, "function f(a:any, b:any) { return a + b; }", "fixture.ts", options);
    defer result.deinit(std.testing.allocator);
    try std.testing.expectEqual(0, result.diagnostics.len);
}

test "restrict-plus-operands honors boolean, nullish and regexp switches independently" {
    const rule = lint.rules.typescript_eslint_restrict_plus_operands.id;
    const cases = [_]struct { source: []const u8, option: []const u8 }{
        .{ .source = "function f(x: boolean) { return x + 's'; }", .option = "allowBoolean" },
        .{ .source = "const x = 's' + false;", .option = "allowBoolean" },
        .{ .source = "function f(x: null) { return x + 's'; }", .option = "allowNullish" },
        .{ .source = "function f(x: undefined) { return 's' + x; }", .option = "allowNullish" },
        .{ .source = "const x = 's' + null;", .option = "allowNullish" },
        .{ .source = "const x = undefined + 's';", .option = "allowNullish" },
        .{ .source = "const x = 's' + void 0;", .option = "allowNullish" },
        .{ .source = "const x = 's' + /abc/;", .option = "allowRegExp" },
        .{ .source = "const x = new RegExp('abc') + 's';", .option = "allowRegExp" },
        .{ .source = "const x = 's' + RegExp('abc');", .option = "allowRegExp" },
        .{ .source = "function f(x: RegExp) { return x + 's'; }", .option = "allowRegExp" },
    };
    for ([_][]const u8{ "allowBoolean", "allowNullish", "allowRegExp" }) |option| {
        var settings: [100]u8 = undefined;
        var options = lint.Options.allDisabled();
        const json = try std.fmt.bufPrint(&settings, "[\"warn\",{{\"{s}\":true}}]", .{option});
        var config = try std.json.parseFromSlice(std.json.Value, std.testing.allocator, json, .{});
        defer config.deinit();
        try options.setByRuleConfigValue(rule, config.value);
        for (cases) |case| {
            var result = try lint.lintSource(std.testing.allocator, case.source, "fixture.ts", options);
            defer result.deinit(std.testing.allocator);
            const expected: usize = if (std.mem.eql(u8, option, case.option)) 0 else 1;
            if (result.diagnostics.len != expected) std.debug.print("option {s}: {s}\n", .{ option, case.source });
            try std.testing.expectEqual(expected, result.diagnostics.len);
        }
    }
}

test "restrict-plus-operands preserves numeric regexp checks and shadowed names" {
    const rule = lint.rules.typescript_eslint_restrict_plus_operands.id;
    var options = lint.Options.allDisabled();
    var config = try std.json.parseFromSlice(std.json.Value, std.testing.allocator,
        \\["warn",{"allowBoolean":true,"allowNullish":true,"allowRegExp":true}]
    , .{});
    defer config.deinit();
    try options.setByRuleConfigValue(rule, config.value);
    const cases = [_]struct { source: []const u8, span: []const u8 }{
        .{ .source = "const x = 1 + /re/;", .span = "/re/" },
        .{ .source = "const x = /re/ + 1;", .span = "/re/" },
        .{ .source = "function f(x: unknown) { return true + x; }", .span = "x" },
        .{ .source = "function f(undefined: number) { return 's' + undefined; }", .span = "'s' + undefined" },
        .{ .source = "type RegExp = number; function f(x: RegExp) { return x + 's'; }", .span = "x + 's'" },
        .{ .source = "function RegExp(): number { return 1; } const x = 's' + RegExp();", .span = "'s' + RegExp()" },
    };
    for (cases) |case| {
        var result = try lint.lintSource(std.testing.allocator, case.source, "fixture.ts", options);
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(1, result.diagnostics.len);
        const span = result.diagnostics[0].span;
        try std.testing.expectEqualStrings(case.span, case.source[span.start..span.end]);
    }
    try options.setByRuleConfigValue(rule, .{ .string = "warn" });
    try std.testing.expect(!options.typescript_eslint_restrict_plus_operands_allow_boolean);
    try std.testing.expect(!options.typescript_eslint_restrict_plus_operands_allow_nullish);
    try std.testing.expect(!options.typescript_eslint_restrict_plus_operands_allow_regexp);
}
