const std = @import("std");
const lint = @import("utoo_lint");
const helpers = @import("../helpers.zig");

fn propTypesOnly() lint.Options {
    var options = lint.Options.allDisabled();
    options.react_prop_types = true;
    return options;
}

test "reports react/prop-types for missing function component props" {
    const source =
        \\import React from 'react';
        \\function Foo(props) {
        \\  return <div>{props.name}{props.user.name}</div>;
        \\}
        \\Foo.propTypes = {
        \\  user: PropTypes.shape({
        \\    id: PropTypes.string,
        \\  }),
        \\};
    ;

    var result = try lint.lintSource(std.testing.allocator, source, "sample.jsx", propTypesOnly());
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(@as(usize, 2), helpers.countRule(result, lint.rules.react_prop_types.id));
    try std.testing.expect(std.mem.eql(u8, result.diagnostics[0].message, "'name' is missing in props validation"));
    try std.testing.expect(std.mem.eql(u8, result.diagnostics[1].message, "'user.name' is missing in props validation"));
}

test "supports configured react/prop-types skipUndeclared" {
    var config = try std.json.parseFromSlice(
        std.json.Value,
        std.testing.allocator,
        "[\"error\",{\"skipUndeclared\":true}]",
        .{},
    );
    defer config.deinit();

    var options = lint.Options{};
    try options.setByRuleConfigValue("react/prop-types", config.value);

    const source =
        \\import React from 'react';
        \\function Foo(props) {
        \\  return <div>{props.name}</div>;
        \\}
    ;

    var result = try lint.lintSource(std.testing.allocator, source, "sample.jsx", options);
    defer result.deinit(std.testing.allocator);

    try std.testing.expect(!helpers.hasRule(result, lint.rules.react_prop_types.id));
}

test "react/prop-types skipUndeclared validates components with declarations, including empty ones" {
    const cases = [_]struct { source: []const u8, count: usize }{
        .{ .source = "function Card(props) { return <div>{props.name}</div>; }", .count = 0 },
        .{ .source = "function Card(props) { return <div>{props.name}</div>; } Card.propTypes = {};", .count = 1 },
        .{ .source = "function Card({title, name}) { return <div>{title}{name}</div>; } Card.propTypes = {title: PropTypes.string};", .count = 1 },
        .{ .source = "function Card(props) { return <div>{props.name}</div>; } Card.propTypes.title = PropTypes.string;", .count = 1 },
        .{ .source = "function Card(props: {}) { return <div>{props.name}</div>; }", .count = 1 },
        .{ .source = "function Card(props: {title: string}) { return <div>{props.title}{props.name}</div>; }", .count = 1 },
        .{ .source = "class Card extends React.Component { static propTypes = {}; render() { return <div>{this.props.name}</div>; } }", .count = 1 },
        .{ .source = "function Card(props) { return <div>{props.name}</div>; } Card.propTypes = {...external};", .count = 0 },
        .{ .source = "function Card(props: Other) { return <div>{props.name}</div>; }", .count = 0 },
    };
    for (cases) |case| {
        var options = propTypesOnly();
        options.react_prop_types_skip_undeclared = true;
        var result = try lint.lintSource(std.testing.allocator, case.source, "fixture.tsx", options);
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(case.count, result.diagnostics.len);
        if (case.count != 0) try std.testing.expectEqualStrings("'name' is missing in props validation", result.diagnostics[0].message);
    }
}

test "react/prop-types skipUndeclared applies per component and preserves ignore" {
    const source =
        \\function Unchecked(props) { return <div>{props.value}</div>; }
        \\function Checked(props) { return <div>{props.value}{props.label}</div>; }
        \\Checked.propTypes = {};
    ;
    var config = try std.json.parseFromSlice(std.json.Value, std.testing.allocator,
        \\["warn",{"skipUndeclared":true,"ignore":["value"]}]
    , .{});
    defer config.deinit();
    var options = lint.Options.allDisabled();
    try options.setByRuleConfigValue("react/prop-types", config.value);
    var result = try lint.lintSource(std.testing.allocator, source, "fixture.tsx", options);
    defer result.deinit(std.testing.allocator);
    try std.testing.expectEqual(1, result.diagnostics.len);
    try std.testing.expectEqualStrings("'label' is missing in props validation", result.diagnostics[0].message);
}

test "supports configured react/prop-types ignore" {
    var config = try std.json.parseFromSlice(
        std.json.Value,
        std.testing.allocator,
        "[\"error\",{\"ignore\":[\"name\",\"user\"]}]",
        .{},
    );
    defer config.deinit();

    var options = lint.Options{};
    try options.setByRuleConfigValue("react/prop-types", config.value);

    const source =
        \\import React from 'react';
        \\function Foo(props) {
        \\  return <div>{props.name}{props.user.name}{props.age}</div>;
        \\}
        \\Foo.propTypes = {};
    ;

    var result = try lint.lintSource(std.testing.allocator, source, "sample.jsx", options);
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(@as(usize, 1), helpers.countRule(result, lint.rules.react_prop_types.id));
    var saw_age = false;
    for (result.diagnostics) |diagnostic| {
        if (std.mem.eql(u8, diagnostic.rule_id, lint.rules.react_prop_types.id)) {
            saw_age = std.mem.eql(u8, diagnostic.message, "'age' is missing in props validation");
        }
    }
    try std.testing.expect(saw_age);
}

test "supports configured react/prop-types customValidators" {
    const source =
        \\import React from 'react';
        \\function Foo(props) {
        \\  return <div>{props.outer.inner}</div>;
        \\}
        \\Foo.propTypes = {
        \\  outer: CustomValidator.shape({}),
        \\};
    ;

    var default_result = try lint.lintSource(std.testing.allocator, source, "sample.jsx", propTypesOnly());
    defer default_result.deinit(std.testing.allocator);
    try std.testing.expectEqual(@as(usize, 1), helpers.countRule(default_result, lint.rules.react_prop_types.id));
    try std.testing.expect(std.mem.eql(u8, default_result.diagnostics[0].message, "'outer.inner' is missing in props validation"));

    var config = try std.json.parseFromSlice(
        std.json.Value,
        std.testing.allocator,
        "[\"error\",{\"customValidators\":[\"CustomValidator\"]}]",
        .{},
    );
    defer config.deinit();

    var options = propTypesOnly();
    try options.setByRuleConfigValue("react/prop-types", config.value);

    var configured_result = try lint.lintSource(std.testing.allocator, source, "sample.jsx", options);
    defer configured_result.deinit(std.testing.allocator);
    try std.testing.expect(!helpers.hasRule(configured_result, lint.rules.react_prop_types.id));
}

test "allows react/prop-types declared object children" {
    const source =
        \\import React from 'react';
        \\function Foo(props) {
        \\  return <div>{props.user.name}</div>;
        \\}
        \\Foo.propTypes = {
        \\  user: PropTypes.object,
        \\};
    ;

    var result = try lint.lintSource(std.testing.allocator, source, "sample.jsx", propTypesOnly());
    defer result.deinit(std.testing.allocator);

    try std.testing.expect(!helpers.hasRule(result, lint.rules.react_prop_types.id));
}

test "reports react/prop-types for destructured parameters" {
    const source =
        \\import React from 'react';
        \\function Foo({ name, user: { id } }) {
        \\  return <div>{name}{id}</div>;
        \\}
        \\Foo.propTypes = {};
    ;

    var result = try lint.lintSource(std.testing.allocator, source, "sample.jsx", propTypesOnly());
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(@as(usize, 3), helpers.countRule(result, lint.rules.react_prop_types.id));
    try std.testing.expect(std.mem.eql(u8, result.diagnostics[0].message, "'name' is missing in props validation"));
    try std.testing.expect(std.mem.eql(u8, result.diagnostics[1].message, "'user' is missing in props validation"));
    try std.testing.expect(std.mem.eql(u8, result.diagnostics[2].message, "'user.id' is missing in props validation"));
}

test "react/prop-types reports the complete destructured property, including aliases and defaults" {
    const cases = [_]struct { source: []const u8, span: []const u8 }{
        .{ .source = "const Card = ({visible = false}) => <div/>;", .span = "visible = false" },
        .{ .source = "function Card({visible: show = true}) { return <div>{show}</div>; }", .span = "visible: show = true" },
        .{ .source = "function Card({visible: show}) { return <div>{show}</div>; }", .span = "visible: show" },
        .{ .source = "function Card(props) { const {visible = flags.show} = props; return <div/>; }", .span = "visible = flags.show" },
        .{ .source = "function Card({visible}) { return <div>{visible}</div>; }", .span = "visible" },
    };
    for (cases) |case| {
        var result = try lint.lintSource(std.testing.allocator, case.source, "fixture.tsx", propTypesOnly());
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(1, result.diagnostics.len);
        const diagnostic = result.diagnostics[0];
        try std.testing.expectEqualStrings("'visible' is missing in props validation", diagnostic.message);
        try std.testing.expectEqualStrings(case.span, case.source[diagnostic.span.start..diagnostic.span.end]);
    }
}

test "reports react/prop-types for class components" {
    const source =
        \\import React from 'react';
        \\class Foo extends React.Component {
        \\  render() {
        \\    return <div>{this.props.name}</div>;
        \\  }
        \\}
        \\Foo.propTypes = {};
    ;

    var result = try lint.lintSource(std.testing.allocator, source, "sample.jsx", propTypesOnly());
    defer result.deinit(std.testing.allocator);

    try std.testing.expectEqual(@as(usize, 1), helpers.countRule(result, lint.rules.react_prop_types.id));
    try std.testing.expect(std.mem.eql(u8, result.diagnostics[0].message, "'name' is missing in props validation"));
}

test "does not treat uppercase non components as react/prop-types components" {
    const source =
        \\function Foo(props) {
        \\  return props.name;
        \\}
    ;

    var result = try lint.lintSource(std.testing.allocator, source, "sample.jsx", propTypesOnly());
    defer result.deinit(std.testing.allocator);

    try std.testing.expect(!helpers.hasRule(result, lint.rules.react_prop_types.id));
}

test "can disable react/prop-types" {
    const source =
        \\import React from 'react';
        \\function Foo(props) {
        \\  return <div>{props.name}</div>;
        \\}
    ;

    var options = propTypesOnly();
    options.react_prop_types = false;
    var result = try lint.lintSource(std.testing.allocator, source, "sample.jsx", options);
    defer result.deinit(std.testing.allocator);

    try std.testing.expect(!helpers.hasRule(result, lint.rules.react_prop_types.id));
}

test "React function component type arguments declare props" {
    const sources = [_][]const u8{
        "import React from 'react'; export const Example: React.FC<{ value: string }> = props => <span>{props.value}</span>;",
        "import * as R from 'react'; export const Example: R.FunctionComponent<{ value: string }> = ({ value }) => <span>{value}</span>;",
        "import type { FC as Component } from 'react'; type Props = { value: string }; export const Example: Component<Props> = props => <span>{props.value}</span>;",
        "import { FunctionComponent } from 'react'; interface Props { value: string } export const Example: FunctionComponent<Props> = props => <span>{props.value}</span>;",
        "import React from 'react'; type Props = { value: string }; const Example: React.ForwardRefRenderFunction<HTMLSpanElement, Props> = (props, ref) => <span ref={ref}>{props.value}</span>;",
        "import type { ForwardRefRenderFunction as Render } from 'react'; const Example: Render<HTMLSpanElement, { value: string }> = ({value}, ref) => <span ref={ref}>{value}</span>;",
    };
    for (sources) |source| {
        var result = try lint.lintSource(std.testing.allocator, source, "fixture.tsx", propTypesOnly());
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(@as(usize, 0), helpers.countRule(result, lint.rules.react_prop_types.id));
    }
    for ([_][]const u8{
        "import React from 'react'; export const Example: React.FC<{ declared: string }> = props => <span>{props.missing}</span>;",
        "import { FC } from './other'; export const Example: FC<{ value: string }> = props => <span>{props.value}</span>;",
        "import React from 'react'; const Example: React.ForwardRefRenderFunction<{ value: string }> = props => <span>{props.value}</span>;",
        "import React from 'react'; const Example: React.ForwardRefRenderFunction<{ missing: string }, { value: string }> = props => <span>{props.missing}</span>;",
        "import type { ForwardRefRenderFunction } from './other'; const Example: ForwardRefRenderFunction<unknown, { value: string }> = props => <span>{props.value}</span>;",
    }) |source| {
        var result = try lint.lintSource(std.testing.allocator, source, "fixture.tsx", propTypesOnly());
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(@as(usize, 1), helpers.countRule(result, lint.rules.react_prop_types.id));
    }
}

test "React class props use the first type argument and preserve runtime propTypes" {
    const cases = [_]struct { source: []const u8, count: usize }{
        .{ .source = "import React from 'react'; interface Props { value: string } class Example extends React.Component<Props> { render() { return <span>{this.props.value}</span>; } }", .count = 0 },
        .{ .source = "import { PureComponent as Base } from 'react'; class Example extends Base<{ value: string }> { render() { return <span>{this.props.value}</span>; } }", .count = 0 },
        .{ .source = "import * as R from 'react'; class Example extends R.PureComponent<{ value: string }, { missing: string }> { render() { return <span>{this.props.value}{this.props.missing}</span>; } }", .count = 1 },
        .{ .source = "import React from 'react'; class Example extends React.Component<{ value: string }> { static propTypes = { other: PropTypes.string }; render() { return <span>{this.props.value}{this.props.other}</span>; } }", .count = 0 },
        .{ .source = "import { Component } from './other'; class Example extends Component<{ missing: string }> { render() { return <span>{this.props.missing}</span>; } }", .count = 1 },
    };
    for (cases) |case| {
        var result = try lint.lintSource(std.testing.allocator, case.source, "fixture.tsx", propTypesOnly());
        defer result.deinit(std.testing.allocator);
        try std.testing.expect(!helpers.hasRule(result, "parse"));
        try std.testing.expectEqual(case.count, helpers.countRule(result, lint.rules.react_prop_types.id));
        if (case.count == 1) try std.testing.expectEqualStrings("'missing' is missing in props validation", result.diagnostics[0].message);
    }
}

test "checks anonymous default-export components" {
    const sources = [_][]const u8{
        "export default (props) => { const { value } = props; return <span>{value}</span>; };",
        "export default ({ value }) => <span>{value}</span>;",
        "export default ((props) => <span>{props.value}</span>);",
        "export default function(props) { return <span>{props.value}</span>; }",
    };
    for (sources) |source| {
        var result = try lint.lintSource(std.testing.allocator, source, "fixture.tsx", propTypesOnly());
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(@as(usize, 1), helpers.countRule(result, lint.rules.react_prop_types.id));
        try std.testing.expectEqualStrings("'value' is missing in props validation", result.diagnostics[0].message);
    }
    for ([_][]const u8{
        "export default (props) => props.value;",
        "export default () => <span>hello</span>;",
    }) |source| {
        var result = try lint.lintSource(std.testing.allocator, source, "fixture.tsx", propTypesOnly());
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(@as(usize, 0), helpers.countRule(result, lint.rules.react_prop_types.id));
    }
}

test "React FC props support wrappers intersections and methods" {
    const sources = [_][]const u8{
        "import React from 'react'; type Props = { value: string }; const Example: React.FC<Props> = React.memo(props => <span>{props.value}</span>);",
        "import React from 'react'; type Props = { value: string }; const Example: React.FC<Props> = React.forwardRef((props, ref) => <span>{props.value}</span>);",
        "import React from 'react'; type Base = { base: string }; type Props = Base & { value: string }; const Example: React.FC<Props> = props => <span>{props.base}{props.value}</span>;",
        "import React from 'react'; interface Props { onClick(): void } const Example: React.FC<Props> = props => <button onClick={() => props.onClick()}/>;",
    };
    for (sources) |source| {
        var result = try lint.lintSource(std.testing.allocator, source, "fixture.tsx", propTypesOnly());
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(@as(usize, 0), helpers.countRule(result, lint.rules.react_prop_types.id));
    }
}

test "nested destructured props are checked against shape validators" {
    const cases = [_]struct { source: []const u8, count: usize }{
        .{ .source = "function Example({ data }) { ({ data } = fallback); return <span>{data.name}</span>; } Example.propTypes = { data: PropTypes.shape({}) };", .count = 0 },
        .{ .source = "function Example({ data }) { [data] = fallback; return <span>{data.name}</span>; } Example.propTypes = { data: PropTypes.shape({}) };", .count = 0 },
        .{ .source = "function Example({ data }) { ({ nested: [data = {}] } = fallback); return <span>{data.name}</span>; } Example.propTypes = { data: PropTypes.shape({}) };", .count = 0 },
        .{ .source = "function Example({ data }) { [...data] = fallback; return <span>{data.name}</span>; } Example.propTypes = { data: PropTypes.shape({}) };", .count = 0 },
        .{ .source = "function Example({ data }) { return <span>{data.name}</span>; } Example.propTypes = { data: PropTypes.shape({}) };", .count = 1 },
        .{ .source = "function Example({ data: alias }) { return <span>{alias.name}</span>; } Example.propTypes = { data: PropTypes.shape({}) };", .count = 1 },
        .{ .source = "function Example(props) { const { data } = props; return <span>{data.name}</span>; } Example.propTypes = { data: PropTypes.shape({}) };", .count = 1 },
        .{ .source = "function Example({ data }) { return <span>{data.name}</span>; } Example.propTypes = { data: PropTypes.shape({ name: PropTypes.string }) };", .count = 0 },
        .{ .source = "function Example({ data }) { function inner(data) { return data.name; } return <span>{inner({})}</span>; } Example.propTypes = { data: PropTypes.shape({}) };", .count = 0 },
        .{ .source = "function Example({ data }) { data = {}; return <span>{data.name}</span>; } Example.propTypes = { data: PropTypes.shape({}) };", .count = 0 },
        .{ .source = "function Example({ data }) { return <span>{data.name}</span>; }", .count = 2 },
    };
    for (cases) |case| {
        var result = try lint.lintSource(std.testing.allocator, case.source, "fixture.tsx", propTypesOnly());
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(case.count, helpers.countRule(result, lint.rules.react_prop_types.id));
        if (case.count == 1) try std.testing.expectEqualStrings("'data.name' is missing in props validation", result.diagnostics[0].message);
    }
}

test "typed props validate members and unresolved imported intersections" {
    const cases = [_]struct { source: []const u8, count: usize }{
        .{ .source = "import React from 'react'; const Example: React.FC<{value:string}> = ({value}) => <span>{value.slice(1)}</span>;", .count = 0 },
        .{ .source = "function Example({items}:{items:string[]}) { return <span>{items.length}{items.map(x=>x)}</span>; }", .count = 0 },
        .{ .source = "import type {Data} from './types'; function Example({data}:{data:Data}) { return <span>{data.name}</span>; }", .count = 0 },
        .{ .source = "interface Data {name:string} function Example({data}:{data:Data}) { return <span>{data.name}</span>; }", .count = 0 },
        .{ .source = "import type {Base} from './types'; function Example(props: Base & {other:number}) { const {value} = props; return <span>{value}</span>; }", .count = 0 },
        .{ .source = "import type {Base} from './types'; interface Props extends Base {other:number} function Example(props: Props) { return <span>{props.value}</span>; }", .count = 0 },
        .{ .source = "import type {Base} from './types'; interface Middle extends Base {} interface Props extends Middle {other:number} function Example(props: Props) { return <span>{props.value}</span>; }", .count = 0 },
        .{ .source = "interface Base {value:string} interface Props extends Base {other:number} function Example(props: Props) { return <span>{props.value}{props.missing}</span>; }", .count = 1 },
        .{ .source = "import type * as Types from './types'; interface Props extends Types.Base {other:number} function Example(props: Props) { return <span>{props.value}</span>; }", .count = 0 },
        .{ .source = "import type * as Types from './types'; function Example(props: Types.Base) { return <span>{props.value}</span>; }", .count = 0 },
        .{ .source = "interface Base {value:string} function Example(props: Base & {other:number}) { return <span>{props.value}{props.missing}</span>; }", .count = 1 },
        .{ .source = "import type {Data} from './types'; function Example(props:{data:Data}) { return <span>{props.data.name}{props.missing}</span>; }", .count = 1 },
        .{ .source = "function Example(props:{value:string}) { return <span>{props.missing}</span>; }", .count = 1 },
    };
    for (cases) |case| {
        var result = try lint.lintSource(std.testing.allocator, case.source, "fixture.tsx", propTypesOnly());
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(case.count, helpers.countRule(result, lint.rules.react_prop_types.id));
        if (case.count == 1) try std.testing.expectEqualStrings("'missing' is missing in props validation", result.diagnostics[0].message);
    }
}

test "forwardRef second generic declares props through React wrappers" {
    const cases = [_]struct { source: []const u8, count: usize }{
        .{ .source = "import React from 'react'; type Props={name:string}; export const Example=React.forwardRef<HTMLDivElement,Props>((props,ref)=><div ref={ref}>{props.name}</div>);", .count = 0 },
        .{ .source = "import {forwardRef} from 'react'; interface Props {name:string} const Example=forwardRef<HTMLDivElement,Props>(({name},ref)=><div ref={ref}>{name}</div>);", .count = 0 },
        .{ .source = "import {forwardRef as forward, memo} from 'react'; const Example=memo(forward<HTMLDivElement,{name:string}>((props,ref)=><div>{props.name}</div>));", .count = 0 },
        .{ .source = "import * as React from 'react'; const Example=React.memo(React.forwardRef<HTMLDivElement,{name:string}>((props,ref)=><div>{props.missing}</div>));", .count = 1 },
        .{ .source = "import React from 'react'; import type {Props} from './props'; const Example=React.forwardRef<HTMLDivElement,Props>((props,ref)=><div>{props.name}</div>);", .count = 0 },
        .{ .source = "import React from 'react'; const Example=React.forwardRef<{name:string}>((props,ref)=><div>{props.name}</div>);", .count = 1 },
        .{ .source = "import React from 'react'; const Example=React.forwardRef((props,ref)=><div>{props.name}</div>);", .count = 1 },
        .{ .source = "import React from 'react'; const Example=React.forwardRef((props:{name:string},ref)=><div>{props.name}</div>);", .count = 0 },
    };
    for (cases) |case| {
        var result = try lint.lintSource(std.testing.allocator, case.source, "fixture.tsx", propTypesOnly());
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(case.count, helpers.countRule(result, lint.rules.react_prop_types.id));
    }
}

test "react/prop-types does not require nested validation through logical fallbacks" {
    const cases = [_][]const u8{
        "function Card(props) { const {user} = props; const {a,b} = user || {}; return <div>{a}{b}</div>; }",
        "function Card(props) { const {a,b} = props.user ?? {}; return <div>{a}{b}</div>; }",
        "function Card({user}) { const alias = user || other; return <div>{alias.a}</div>; }",
        "function Card({user}) { return <div>{(user ?? {}).a}</div>; }",
    };
    for (cases) |source| {
        var result = try lint.lintSource(std.testing.allocator, source, "fixture.tsx", propTypesOnly());
        defer result.deinit(std.testing.allocator);
        try std.testing.expectEqual(1, result.diagnostics.len);
        try std.testing.expectEqualStrings("'user' is missing in props validation", result.diagnostics[0].message);
    }
}

test "react/prop-types preserves direct reads after a fallback and nested usage for unused shapes" {
    const source =
        \\function Card({user}) {
        \\  const {name, extra} = user || {};
        \\  return <div>{name}{extra}{user.extra}</div>;
        \\}
        \\Card.propTypes = {user: PropTypes.shape({ name: PropTypes.string, other: PropTypes.string })};
    ;
    var options = propTypesOnly();
    options.react_no_unused_prop_types = true;
    options.react_no_unused_prop_types_skip_shape_props = false;
    var result = try lint.lintSource(std.testing.allocator, source, "fixture.tsx", options);
    defer result.deinit(std.testing.allocator);
    try std.testing.expectEqual(2, result.diagnostics.len);
    try std.testing.expectEqualStrings("'user.extra' is missing in props validation", result.diagnostics[0].message);
    try std.testing.expectEqualStrings("'user.other' PropType is defined but prop is never used", result.diagnostics[1].message);
    const start = std.mem.indexOf(u8, source, "user.extra").? + "user.".len;
    try std.testing.expectEqual(start, result.diagnostics[0].span.start);
}
