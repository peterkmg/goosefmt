// Regression tests for Goose grammar-sensitive formatting and diagnostics.

import os;
import std;

import config;
import formatter;
import lexer;
import linter;

fn formatted(source: const u8[:], compact_empty: bool = false, preserve_single: bool = false) -> u8[>..] {
    return formatter::format_source(source, formatter::FormatConfig {
            indent_width: 4,
            final_newline: true,
            compact_empty_blocks: compact_empty,
            preserve_single_item_blocks: preserve_single,
        });
}

fn code_tokens(source: const u8[:]) -> lexer::Token[>..] {
    let tokens = lexer::lex(source);
    let imports, namespace_end, first_declaration = formatter::scan_imports(tokens);
    var result: lexer::Token[>..] = [];
    var i: i64 = 0;
    var entry: i64 = 0;
    while i < tokens.len {
        if entry < imports.len && i == imports[entry].first {
            i = imports[entry].last + 1;
            entry += 1;
            continue;
        }
        if tokens[i].kind != lexer::NEWLINE && tokens[i].kind != lexer::COMMENT {
            result.push(tokens[i]);
        }
        i += 1;
    }
    return result;
}

fn assert_tokens_preserved(source: const u8[:], actual: const u8[:]) {
    let before = code_tokens(source);
    let after = code_tokens(actual);
    assert(before.len == after.len);
    for i in before.len {
        assert(before[i].text == after[i].text);
        assert(before[i].kind == after[i].kind);
    }
}

fn expect_format(source: const u8[:], expected: const u8[:], compact_empty: bool = false, preserve_single: bool = false) {
    let actual = formatted(source, compact_empty, preserve_single);
    if actual != expected {
        print("Unexpected format:\n", actual, "Expected:\n", expected);
    }
    assert(actual == expected);
    let second = formatted(actual, compact_empty, preserve_single);
    assert(second == actual);
    assert_tokens_preserved(source, actual);
}

fn expect_fragment(source: const u8[:], fragment: const u8[:]) {
    let actual = formatted(source);
    if find(actual, fragment) < 0 {
        print("Missing fragment: ", fragment, "\n", actual);
    }
    assert(find(actual, fragment) >= 0);
    let second = formatted(actual);
    assert(second == actual);
    assert_tokens_preserved(source, actual);
}

fn count_rule(source: const u8[:], rule: i32, options: config::Options) -> i64 {
    let issues = linter::lint(source, options);
    var count: i64 = 0;
    for issue in issues {
        if issue.rule == rule {
            count += 1;
        }
    }
    return count;
}

fn expect_rule(source: const u8[:], rule: i32, expected: i64) {
    let actual = count_rule(source, rule, config::defaults());
    if actual != expected {
        print("Rule ", rule, ": expected ", expected, ", got ", actual, "\n", source, "\n");
    }
    assert(actual == expected);
}

fn test_statement_blocks() {
    expect_format("fn f(){let v,ok=parse_int(s);for x,i in xs{return x,i,1;}}",
        "fn f() {\n    let v, ok = parse_int(s);\n    for x, i in xs {\n        return x, i, 1;\n    }\n}\n");
    expect_fragment("fn f(){if ok{return 1,2;}else if other{return 3,4;}else{return 5,6;}}",
        "} else if other {");
    expect_fragment("fn f(){guard ok else{return 1,2;}while ok {return 3,4;}loop{break;}}", "return 3, 4;");
    expect_fragment("struct Pair{a:i32,b:i32}", "    a: i32,\n    b: i32");
    expect_fragment("fn f(){let p=Pair{a:1,b:2};}", "        a: 1,\n        b: 2");
    expect_fragment("fn f(){match p {A=>1,B=>2,}}", "        A => 1,\n        B => 2,");
}

fn test_loop_bindings() {
    expect_format("fn f(){match n{0=>for &client,i in srv.clients{use(&client,i);},_=>0}}",
        "fn f() {\n    match n {\n        0 => for &client, i in srv.clients {\n            use(&client, i);\n        },\n        _ => 0\n    }\n}\n");
    expect_fragment("fn f(){match n{0=>for &client:Client,i:u8 in srv.clients{}}}",
        "0 => for &client: Client, i: u8 in srv.clients {");
    expect_fragment("fn f(){for &client,\ni in srv.clients{use(&client,i);}}", "for &client,\n    i in srv.clients");
}

fn test_braces_in_arguments() {
    let expected = "fn f() {\n    srv.clients.push(Client {\n        active: true,\n        fd: fd,\n        ..\n    });\n}\n";
    expect_format("fn f() {\n    srv.clients.push(Client {active:true,fd:fd,..});\n}\n", expected);
    expect_rule(expected, 1, 0);
    expect_rule("fn f() {\n    push(Client {\n        active: true\n        });\n}\n", 1, 1);

    let wrapped = "fn f() {\n    push(\n        Client {\n            meta: Meta {\n                fd: fd\n            },\n            active: true\n        }\n    );\n}\n";
    expect_format("fn f() {\n    push(\nClient {meta:Meta{fd:fd},active:true}\n);\n}\n", wrapped);
    expect_rule(wrapped, 1, 0);
}

fn test_continued_block_headers() {
    let guard_body = "fn f() {\n    guard !valid(a)\n        && !valid(b) else {\n            report();\n            return;\n    }\n}\n";
    expect_format("fn f(){\nguard !valid(a)\n&& !valid(b) else{report();return;}\n}", guard_body);
    expect_rule(guard_body, 1, 0);
    let if_body = "fn f() {\n    if (a\n        && b) {\n            work();\n    }\n}\n";
    expect_format("fn f(){\nif (a\n&& b) {\nwork();\n}\n}", if_body);
    expect_rule(if_body, 1, 0);
}

fn test_block_styles() {
    expect_format("fn noop() {}\n", "fn noop() {\n}\n");
    expect_format("fn noop() {\r\n \t\r\n}\r\n", "fn noop() {}\n", true);
    expect_format("fn f(){/* keep */}", "fn f() {\n    /* keep */\n}\n", true);
    expect_format("fn f() { if ok {} }\n", "fn f() { if ok {} }\n", true, true);
    expect_format("fn f() { if ok {} }\n", "fn f() {\n    if ok {\n    }\n}\n", false, true);

    expect_format("fn f(){\nguard ready() else{return 1;}\n}",
        "fn f() {\n    guard ready() else { return 1; }\n}\n", false, true);
    expect_format("fn f(ok:bool)->i32 {if ok{0}else{1}}",
        "fn f(ok: bool) -> i32 { if ok { 0 } else { 1 } }\n", false, true);
    expect_format("fn f(ok: bool) -> i32 {\n    if ok {\n        0\n    } else { 1 }\n}\n",
        "fn f(ok: bool) -> i32 {\n    if ok {\n        0\n    } else { 1 }\n}\n", false, true);
    expect_format("fn f(){if ok {work();cleanup();}}",
        "fn f() {\n    if ok {\n        work();\n        cleanup();\n    }\n}\n", false, true);
    expect_format("fn f(){let values=[0;4];}", "fn f() { let values = [0; 4]; }\n", false, true);
}

fn test_inline_struct_literals() {
    let cfg = formatter::FormatConfig {
        indent_width: 4,
        final_newline: true,
        compact_empty_blocks: true,
        inline_struct_literals: true,
        max_line_length: 65,
    };
    let single = "fn f() -> render::Acquisition {\n    return render::Acquisition { index: link.index, .. };\n}\n";
    let actual = formatter::format_source(
        "fn f() -> render::Acquisition {\n    return render::Acquisition {\n        index: link.index,\n        ..\n    };\n}\n",
        cfg
    );
    assert(actual == single);
    assert(formatter::format_source(actual, cfg) == actual);
    expect_rule(actual, 1, 0);

    let shorthand = "fn f() {\n    return DisplaySync { callback }, true;\n}\n";
    let shorthand_actual = formatter::format_source(
        "fn f() {\n    return DisplaySync {\n        callback\n    }, true;\n}\n",
        cfg
    );
    assert(shorthand_actual == shorthand);
    assert(formatter::format_source(shorthand_actual, cfg) == shorthand_actual);

    let match_arm = "fn f(x: i32) {\n    match x {\n        0 => render::Acquisition { index: 0, .. },\n        _ => render::Acquisition {}\n    }\n}\n";
    let match_actual = formatter::format_source(
        "fn f(x: i32) {\n    match x {\n        0 => render::Acquisition {\n            index: 0,\n            ..\n        },\n        _ => render::Acquisition {}\n    }\n}\n",
        cfg
    );
    assert(match_actual == match_arm);
    assert(formatter::format_source(match_actual, cfg) == match_actual);

    let overflow = "fn f() -> render::Acquisition {\n    return render::Acquisition {\n        first_very_long_field: first_value,\n        second_very_long_field: second_value,\n        ..\n    };\n}\n";
    let overflow_actual = formatter::format_source(
        "fn f() -> render::Acquisition {\n    return render::Acquisition { first_very_long_field: first_value, second_very_long_field: second_value, .. };\n}\n",
        cfg
    );
    assert(overflow_actual == overflow);
    assert(formatter::format_source(overflow_actual, cfg) == overflow_actual);

    let trailing = "fn f() {\n    let p = Pair {\n        a: 1,\n        b: 2,\n    };\n}\n";
    assert(formatter::format_source(trailing, cfg) == trailing);

    let decl = "struct Pair {\n    a: i32,\n    b: i32\n}\n";
    assert(formatter::format_source("struct Pair{a:i32,b:i32}", cfg) == decl);

    let nested = "fn f() {\n    let c = Client {\n        meta: Meta { fd: fd },\n        very_long_status_flag_field: true\n    };\n}\n";
    let nested_actual = formatter::format_source(
        "fn f() {\n    let c = Client { meta: Meta { fd: fd }, very_long_status_flag_field: true };\n}\n",
        cfg
    );
    assert(nested_actual == nested);
    assert(formatter::format_source(nested_actual, cfg) == nested_actual);

    var options = config::defaults();
    assert(!options.inline_struct_literals);
    assert(config::set_boolean(options, "format", "inline_struct_literals", "true") == "");
    assert(options.inline_struct_literals);
}

fn test_boolean_operator_wrapping() {
    let before_cfg = formatter::FormatConfig {
        indent_width: 2,
        final_newline: true,
        preserve_single_item_blocks: true,
        max_line_length: 80,
        break_boolean_operators: formatter::BOOL_BREAK_BEFORE,
    };
    let expected = "fn same(fd: i32, path: const u8[:]) -> bool {\n  return linux::fstat(fd, file) == 0\n    && linux::fstatat(linux::AT_FDCWD, path[0], 0, link) == 0\n    && file.inode == link.inode\n    && file.device == link.device;\n}\n";
    let actual = formatter::format_source(
        "fn same(fd: i32, path: const u8[:]) -> bool {\n  return linux::fstat(fd, file) == 0 && linux::fstatat(linux::AT_FDCWD, path[0], 0, link) == 0 && file.inode == link.inode && file.device == link.device;\n}\n",
        before_cfg
    );
    assert(actual == expected);
    assert(formatter::format_source(actual, before_cfg) == actual);
    var two_space = config::defaults();
    two_space.indent_width = 2;
    assert(count_rule(actual, 1, two_space) == 0);

    let guard_expected = "fn prepare(b: Nested&, cfg: Config) -> bool {\n  guard !b.open\n    && b.parent_fd < 0\n    && cfg.display.len > 0\n    && cfg.offscreen_width == 0 else { return false; }\n  return true;\n}\n";
    let guard_actual = formatter::format_source(
        "fn prepare(b: Nested&, cfg: Config) -> bool {\n  guard !b.open && b.parent_fd < 0 && cfg.display.len > 0 &&\n    cfg.offscreen_width == 0 else { return false; }\n  return true;\n}\n",
        before_cfg
    );
    assert(guard_actual == guard_expected);
    assert(formatter::format_source(guard_actual, before_cfg) == guard_actual);
    assert(count_rule(guard_actual, 1, two_space) == 0);

    let short_line = "fn ok(a: bool, b: bool) -> bool {\n  return a && b;\n}\n";
    assert(formatter::format_source(short_line, before_cfg) == short_line);

    let nested_group = "fn check() -> bool {\n  return first_long_condition(alpha)\n    && (second_cond(beta) || third_cond(gamma))\n    && fourth_long_condition(delta);\n}\n";
    let nested_actual = formatter::format_source(
        "fn check() -> bool {\n  return first_long_condition(alpha) && (second_cond(beta) || third_cond(gamma)) && fourth_long_condition(delta);\n}\n",
        before_cfg
    );
    assert(nested_actual == nested_group);
    assert(formatter::format_source(nested_actual, before_cfg) == nested_actual);

    let after_cfg = formatter::FormatConfig {
        indent_width: 4,
        final_newline: true,
        max_line_length: 60,
        break_boolean_operators: formatter::BOOL_BREAK_AFTER,
    };
    let after_expected = "fn f() -> bool {\n    return first_very_long_check(a) &&\n        second_very_long_check(b) ||\n        third_very_long_check(c);\n}\n";
    let after_actual = formatter::format_source(
        "fn f() -> bool {\n    return first_very_long_check(a) && second_very_long_check(b) || third_very_long_check(c);\n}\n",
        after_cfg
    );
    assert(after_actual == after_expected);
    assert(formatter::format_source(after_actual, after_cfg) == after_actual);
    expect_rule(after_actual, 1, 0);

    var options = config::defaults();
    assert(options.break_boolean_operators == config::BOOL_BREAK_PRESERVE);
    assert(config::set_boolean_break_mode(options, "format", "break_boolean_operators", "\"before\"") == "");
    assert(options.break_boolean_operators == config::BOOL_BREAK_BEFORE);
    assert(config::set_boolean_break_mode(options, "format", "break_boolean_operators", "after") == "");
    assert(options.break_boolean_operators == config::BOOL_BREAK_AFTER);
    assert(config::set_boolean(options, "format", "break_boolean_operators", "true") == "");
    assert(options.break_boolean_operators == config::BOOL_BREAK_BEFORE);
    assert(config::set_boolean(options, "format", "break_boolean_operators", "false") == "");
    assert(options.break_boolean_operators == config::BOOL_BREAK_PRESERVE);
    assert(config::set_boolean_break_mode(options, "format", "break_boolean_operators", "\"bogus\"").len > 0);
}

fn test_match_arm_blank_lines() {
    let source = "fn f(op: i32) {\n    match op {\n\n        1 => {\n            step1();\n\n            step2();\n        },\n\n        2 => {\n            step3();\n        },\n\n        _ => {\n            step4();\n        },\n\n    }\n}\n";
    let compact = "fn f(op: i32) {\n    match op {\n        1 => {\n            step1();\n\n            step2();\n        },\n        2 => {\n            step3();\n        },\n        _ => {\n            step4();\n        },\n    }\n}\n";
    expect_format(source, compact);

    let one_cfg = formatter::FormatConfig {
        indent_width: 4,
        final_newline: true,
        match_arm_blank_lines: 1,
    };
    let spaced = "fn f(op: i32) {\n    match op {\n        1 => {\n            step1();\n\n            step2();\n        },\n\n        2 => {\n            step3();\n        },\n\n        _ => {\n            step4();\n        },\n    }\n}\n";
    let actual_one = formatter::format_source(compact, one_cfg);
    assert(actual_one == spaced);
    assert(formatter::format_source(actual_one, one_cfg) == spaced);

    let comment_source = "fn f(x: i32) -> i32 {\n    match x {\n        0, 1 => 10, // first\n        _ => 20,\n    }\n}\n";
    let comment_spaced = "fn f(x: i32) -> i32 {\n    match x {\n        0, 1 => 10, // first\n\n        _ => 20,\n    }\n}\n";
    assert(formatter::format_source(comment_source, one_cfg) == comment_spaced);

    let preserve_cfg = formatter::FormatConfig {
        indent_width: 4,
        final_newline: true,
        match_arm_blank_lines: config::MATCH_ARM_BLANK_LINES_PRESERVE,
    };
    let preserved = "fn f(x: i32) -> i32 {\n    match x {\n        1 => 10,\n\n        2 => 20,\n        _ => 30,\n    }\n}\n";
    assert(formatter::format_source(preserved, preserve_cfg) == preserved);

    var options = config::defaults();
    assert(options.match_arm_blank_lines == 0);
    assert(config::set_match_arm_blank_lines(options, "format", "match_arm_blank_lines", "1") == "");
    assert(options.match_arm_blank_lines == 1);
    assert(config::set_match_arm_blank_lines(options, "format", "match_arm_blank_lines", "\"preserve\"") == "");
    assert(options.match_arm_blank_lines == config::MATCH_ARM_BLANK_LINES_PRESERVE);
    assert(config::set_match_arm_blank_lines(options, "format", "match_arm_blank_lines", "0") == "");
    assert(options.match_arm_blank_lines == 0);
    assert(config::set_match_arm_blank_lines(options, "format", "match_arm_blank_lines", "-1").len > 0);
}

fn test_consistent_if_branch_layout() {
    let cfg = formatter::FormatConfig {
        indent_width: 2,
        final_newline: true,
        compact_empty_blocks: true,
        preserve_single_item_blocks: true,
        consistent_if_branch_layout: true,
    };
    let mixed_else = "fn f() {\n  if next {\n    node_link(next, lane).prev = range.last;\n  } else { list.last = range.last; }\n}\n";
    let expanded_else = "fn f() {\n  if next {\n    node_link(next, lane).prev = range.last;\n  } else {\n    list.last = range.last;\n  }\n}\n";
    let actual_else = formatter::format_source(mixed_else, cfg);
    assert(actual_else == expanded_else);
    assert(formatter::format_source(actual_else, cfg) == expanded_else);

    let mixed_if = "fn f() {\n  if ok { return 1; } else {\n    cleanup();\n    return 0;\n  }\n}\n";
    let expanded_if = "fn f() {\n  if ok {\n    return 1;\n  } else {\n    cleanup();\n    return 0;\n  }\n}\n";
    let actual_if = formatter::format_source(mixed_if, cfg);
    assert(actual_if == expanded_if);
    assert(formatter::format_source(actual_if, cfg) == expanded_if);

    let mixed_chain = "fn f() -> i32 {\n  if a { 1 } else if b {\n    work();\n    2\n  } else { 3 }\n}\n";
    let expanded_chain = "fn f() -> i32 {\n  if a {\n    1\n  } else if b {\n    work();\n    2\n  } else {\n    3\n  }\n}\n";
    let actual_chain = formatter::format_source(mixed_chain, cfg);
    assert(actual_chain == expanded_chain);
    assert(formatter::format_source(actual_chain, cfg) == expanded_chain);

    let all_inline = "fn f(ok: bool) -> i32 {\n  if ok { 0 } else { 1 }\n}\n";
    assert(formatter::format_source(all_inline, cfg) == all_inline);

    let guard_inline = "fn f(ok: bool) -> bool {\n  guard ok else { return false; }\n  return true;\n}\n";
    assert(formatter::format_source(guard_inline, cfg) == guard_inline);

    let nested_single = "fn f() {\n  if outer {\n    if inner { return; }\n    work();\n  } else {\n    other();\n  }\n}\n";
    assert(formatter::format_source(nested_single, cfg) == nested_single);

    var options = config::defaults();
    assert(!options.consistent_if_branch_layout);
    assert(config::set_boolean(options, "format", "consistent_if_branch_layout", "true") == "");
    assert(options.consistent_if_branch_layout);
}

fn test_operator_continuations() {
    let expected = "fn f() -> bool {\n    return a &&\n        b &&\n        (c || d);\n}\n";
    expect_format("fn f()->bool{\nreturn a&&\nb&&\n(c||d);\n}", expected);
    expect_rule(expected, 1, 0);
    expect_rule("fn f() -> bool {\n    return a &&\n    b;\n}\n", 1, 1);
    expect_fragment("fn f(){\nreturn first || // keep\nsecond;\n}", "first || // keep\n        second;");
    expect_fragment("fn f(){\nreturn a +\nb;\n}", "a +\n        b;");

    let chain = "fn f() {\n    it.uint(\"family\", device.family)\n        .int(\"format\", config.format)\n        .uint(\"width\", config.width)\n        .uint(\"height\", config.height)\n        .uint(\"images\", count);\n}\n";
    expect_format("fn f(){\nit.uint(\"family\",device.family)\n.int(\"format\",config.format)\n.uint(\"width\",config.width)\n.uint(\"height\",config.height)\n.uint(\"images\",count);\n}", chain);
    expect_rule(chain, 1, 0);
    expect_rule("fn f() {\n    it.uint(\"family\", device.family)\n    .int(\"format\", config.format);\n}\n", 1, 1);

    let trailing_dot = "fn f() {\n    let x = value.\n        field.\n        method();\n}\n";
    expect_format("fn f(){\nlet x=value.\nfield.\nmethod();\n}", trailing_dot);
    expect_rule(trailing_dot, 1, 0);
    expect_fragment("fn f(){\nitems[0]\n.method();\n}", "items[0]\n        .method();");

    let nested_cond = "fn f() {\n    if size.width > 0\n        && (anchor.x < 0\n            || anchor.y < 0\n            || (anchor.x as i64) + anchor.width > size.width\n            || (anchor.y as i64) + anchor.height > size.height) {\n                return false;\n    }\n}\n";
    expect_format("fn f(){\nif size.width>0\n&& (anchor.x<0\n|| anchor.y<0\n|| (anchor.x as i64)+anchor.width>size.width\n|| (anchor.y as i64)+anchor.height>size.height){\nreturn false;\n}\n}", nested_cond);
    expect_rule(nested_cond, 1, 0);
    expect_rule("fn f() -> bool {\n    return a\n        && (b\n        || c);\n}\n", 1, 1);

    let grouped = "fn f() -> bool {\n    return a\n        && (b\n            || c)\n        && d;\n}\n";
    expect_format("fn f()->bool{\nreturn a\n&& (b\n|| c)\n&& d;\n}", grouped);
    expect_rule(grouped, 1, 0);

    let closing_paren_block = "fn f() {\n    if size.width > 0\n        && (anchor.x < 0\n            || anchor.y < 0\n        ) {\n            return false;\n    }\n}\n";
    expect_format("fn f(){\nif size.width>0\n&& (anchor.x<0\n|| anchor.y<0\n){\nreturn false;\n}\n}", closing_paren_block);
    expect_rule(closing_paren_block, 1, 0);

    let nested_brackets = "fn f() {\n    let grid = [\n        [\n            1,\n            2\n        ]\n    ];\n}\n";
    expect_format("fn f(){\nlet grid=[\n[\n1,\n2\n]\n];\n}", nested_brackets);
    expect_rule(nested_brackets, 1, 0);
}

fn test_references_and_angles() {
    expect_fragment("fn f(){for & x in xs {use(& d.slots[i].val);}}", "for &x in xs {");
    expect_fragment("fn f(){use(& d.slots[i].val);}", "use(&d.slots[i].val);");
    expect_fragment("fn f(){match x {Rect & r=>{use(r);}}}", "Rect &r => {");
    expect_fragment("fn f(){use(a+&b,!&x,xs[^ 2..],xs[..^ 1]);}", "use(a + &b, !&x, xs[^2..], xs[..^1]);");
    expect_fragment("fn f(){let n:Node&<u32 in pool>?=nil;}", "Node&<u32 in pool>?");
    expect_fragment("fn f(){const for <N,A> in fields<T>{use(N,A);}}", "const for <N, A> in fields<T>");
    expect_format("type Int2=Vec2<i32>;", "type Int2 = Vec2<i32>;\n");
    expect_format("type Int2 = Vec2 < i32 >;", "type Int2 = Vec2<i32>;\n");
    expect_fragment("struct Box{v:Vec2<f32>}", "v: Vec2<f32>\n");
    expect_format("struct Index{objects:Map<u64,ObjectEntry>,nested:Box<Map<u64,ObjectEntry>>,count:i64}",
        "struct Index {\n    objects: Map<u64, ObjectEntry>,\n    nested: Box<Map<u64, ObjectEntry>>,\n    count: i64\n}\n");
    expect_fragment("struct Index{objects:Map<u64,\nObjectEntry>}", "u64,\n    ObjectEntry>");
    expect_fragment("struct Index{objects:Map<u64, // key type\nObjectEntry>}", "u64, // key type\n");
    expect_fragment("fn f(){match n {A => a < b, B => x >> 2,}}", "A => a < b,\n        B => x >> 2,");
    expect_fragment("fn f(a:Vec<i32>[:],b:const u8[:][>..]){}", "a: Vec<i32>[:], b: const u8[:][>..]");
    expect_rule("fn f() {\n    for &x in xs {\n        use(&x, xs[^2..]);\n    }\n}\n", 2, 0);
    expect_rule("type Ref = Node&<u32 in pool>?;\n", 2, 0);
}

fn test_modifiers() {
    expect_rule("fn f(_ : i32){let value, _ = parse_int(s);}\n", 11, 0);
    expect_fragment("fn a(){} /* comment */ fn b(){}", "/* comment */\n\nfn b()");
    expect_fragment("fn outer(){fn a(){}fn b(){}}", "    }\n\n    fn b()");
    expect_fragment("fn a(){}export extern \"C\" fn b();", "}\n\nexport extern \"C\" fn b();");
    expect_fragment("export fn a(){}checkfree inline fn b(){}simd fn c(){}thread_fn fn d(){}",
        "}\n\ncheckfree inline fn b()");
    expect_format("reusable[] var slots:u8[>..]=[];", "reusable[] var slots: u8[>..] = [];\n");
    expect_rule("export checkfree inline fn badName() {}\n", 11, 1);
    expect_rule("reusable[] var badName: u8[>..] = [];\n", 11, 1);
    expect_rule("thread_fn fn f(a:i32,b:i32,c:i32,d:i32,e:i32,f:i32,g:i32){}\n", 8, 1);
    expect_rule("inline fn f(a:i32,b:i32,c:i32,d:i32,e:i32,f:i32,){}\n", 8, 0);
    expect_rule("checkfree fn f() -> i32, i32, i32, i32 {}\n", 9, 1);
    expect_rule("export fn f\n(a:i32,b:i32,c:i32,d:i32,e:i32,f:i32,g:i32){}\n", 8, 1);
}

fn test_imports() {
    expect_format("namespace demo; import std; import os; fn f(){return 1,2;}",
        "namespace demo;\n\nimport os;\nimport std;\n\nfn f() {\n    return 1, 2;\n}\n");
    expect_format("namespace demo;\nimport z;\nimport std;\nimport lib\nfrom \"url\";\n",
        "namespace demo;\n\nimport lib from \"url\";\n\nimport std;\n\nimport z;\n");
    expect_format("// header\nnamespace demo; // ns\n\n// local\nimport z; // z\n// standard\nimport std; // std\n",
        "// header\nnamespace demo; // ns\n\n// standard\nimport std; // std\n\n// local\nimport z; // z\n");
    expect_format("fn f(){}\nimport z;\nimport binary;\n", "import binary;\n\nimport z;\n\nfn f() {\n}\n");
    expect_format("import .net.codec;\nimport.client;\nimport a.b;\nimport std;\n",
        "import std;\n\nimport .client;\nimport .net.codec;\nimport a.b;\n");
    expect_rule("namespace demo;\n\nimport binary;\nimport std;\n\nimport a.b;\nimport a.c;\n", 12, 0);
    expect_rule("import std;\nimport os;\n", 12, 1);
    expect_rule("import std;\nimport std;\n", 12, 1);
    expect_rule("fn f(){}\nimport std;\n", 12, 1);
    expect_rule("import std;\nnamespace demo;\n", 12, 1);
    expect_rule("import std;\nimport project;\n", 12, 1);
    expect_rule("import a.b;\nimport a.c;\n", 12, 0);
    expect_rule("import a from \"one\";\nimport a from \"two\";\n", 12, 0);
}

fn test_parens_and_constants() {
    expect_format("fn f(b:u8)->bool{guard(b & 0xC0)==0x80 else{return false;}\ntrue}",
        "fn f(b: u8) -> bool {\n    guard (b & 0xC0) == 0x80 else {\n        return false;\n    }\n    true\n}\n");
    expect_format("fn f(extra:i64){for i in(extra / 4) as i64{use(i);}}",
        "fn f(extra: i64) {\n    for i in (extra / 4) as i64 {\n        use(i);\n    }\n}\n");
    expect_format("fn f(){const for <Name> in[A,B]{use(Name);}}",
        "fn f() {\n    const for <Name> in [A, B] {\n        use(Name);\n    }\n}\n");
    expect_format("fn f(){for x in[1,2]{use(x);}}",
        "fn f() {\n    for x in [1, 2] {\n        use(x);\n    }\n}\n");
    expect_rule("fn f(){if(x){}while(x){}for(x in xs){}guard(x)else{}match(x){}return(x);}\n", 13, 6);
    expect_rule("fn f(){if (x) && y {}while ready(x) {}return (x) + y;}\n", 13, 0);
    expect_rule("const bad_name = 1;\nconst GOOD_NAME: i32 = 2;\n", 16, 1);
    expect_rule("const bad_name, OTHER = pair();\n", 16, 1);
    expect_rule("fn f<const n:i32>(){const local=1;}\n", 16, 0);
    expect_rule("extern fn f(data:u8[:],other:const u8[:]);\n", 15, 1);
    expect_rule("extern fn f(callback:fn(data:u8[:])->i32);\n", 15, 0);
    expect_rule("fn f(data:u8[:]){}\n", 15, 0);
}

fn test_reference_bindings() {
    expect_rule("fn f(){let n=pool.push(Node{});n.value=1;}\n", 17, 1);
    expect_rule("fn f(){var n=pool.alloc_ref(Node{});root.next .= n;}\n", 17, 1);
    expect_rule("fn f(){let n=pool.push(Node{});links[i] .= n;}\n", 17, 1);
    expect_rule("fn f(){let n.=pool.push(Node{});n.value=1;}\n", 17, 0);
    expect_rule("fn f(){let n=pool.push(Node{});use(n.value);}\n", 17, 0);
    expect_rule("fn f(){let n=pool.push(Node{});root.value=n.value;}\n", 17, 0);
    expect_rule("fn f(){let n=pool.push(Node{});{let n=other;n.value=1;}}\n", 17, 0);
    expect_rule("fn f(){let n=pool.push(Node{});{let n=other;n.value=1;}n.value=2;}\n", 17, 1);
    expect_rule("fn f(){let n=pool.push(Node{});for n in xs {n.value=1;}}\n", 17, 0);
    expect_rule("fn f(){let n=pool.push(Node{});n=other;n.value=1;}\n", 17, 0);
    expect_rule("fn f(){let n=wrap(pool.push(Node{}));n.value=1;}\n", 17, 0);
    expect_rule("fn f(){let n=pool.push(Node{}).value;n.value=1;}\n", 17, 0);
    expect_rule("fn f(){let n=pool.push(Node{});other.n.value=1;}\n", 17, 0);
    expect_rule("struct Node{data:u8[>..]} fn f(){let n=pool.push(Node{});n.data[0]=1;}\n", 17, 0);
    expect_rule("struct Node{data:u8[..16]} fn f(){let n=pool.push(Node{});n.data[0]=1;}\n", 17, 1);
}

fn test_assertions_and_loops() {
    expect_rule("fn f(){assert(a&&b);assert((a&&b));assert(a&&(b||c));}\n", 18, 3);
    expect_rule("fn f(){assert(valid(a&&b));assert((a&&b)||c);assert(a);}\n", 18, 0);
    expect_rule("fn f(){loop{}while true{}while(true){}}\n", 19, 3);
    expect_rule("fn f(){while true&&ready{}while ready{}loop{if done{break;}}}\n", 19, 0);
    expect_rule("fn f(){loop{for i in 10{break;}}}\n", 19, 1);
    expect_rule("fn f(){loop{for i in 10{return;}}}\n", 19, 0);
    expect_rule("fn f(){loop{fn g(){return;}}}\n", 19, 1);
    expect_rule("fn f(){loop{let abort=false;}}\n", 19, 1);
    expect_rule("fn f(){loop{abort();}}\n", 19, 0);
    expect_rule("fn f(){loop{assert(step<MAX_STEPS);step+=1;}}\n", 19, 0);
    expect_rule("fn f(){loop{step+=1;}}\n", 19, 1);
    expect_rule("fn f(){loop{fn check(){assert(step<MAX);}step+=1;}}\n", 19, 1);
    var strict = config::defaults();
    strict.strict_safety = true;
    assert(count_rule("recursive fn f(){}\n", 19, strict) == 1);
    expect_rule("recursive fn f(){}\n", 19, 0);
}

fn test_consistent_branch_braces() {
    var options = config::defaults();
    assert(!options.lint_consistent_branch_braces);
    let mixed = "fn f(status: Status) -> DispatchResult {\n    match status {\n        NeedFds => DispatchResult.NeedFds,\n        BadPayload => DispatchResult.BadArgs,\n        Ok => {\n            srv.create_shm_pool(tx, state, call, req);\n            DispatchResult.Ok\n        },\n    }\n}\n";
    assert(count_rule(mixed, 21, options) == 0);
    assert(config::set_boolean(options, "lint", "consistent_branch_braces", "true") == "");
    assert(options.lint_consistent_branch_braces);
    let issues = linter::lint(mixed, options);
    assert(count_rule(mixed, 21, options) == 2);
    var first_line: i64 = 0;
    var second_line: i64 = 0;
    for issue in issues {
        if issue.rule == 21 {
            if first_line == 0 {
                first_line = issue.line;
            } else {
                second_line = issue.line;
            }
        }
    }
    assert(first_line == 3);
    assert(second_line == 4);

    let braced_inline = "fn f(status: Status) -> DispatchResult {\n    match status {\n        NeedFds => { DispatchResult.NeedFds },\n        BadPayload => { DispatchResult.BadArgs },\n        Ok => {\n            srv.create_shm_pool(tx, state, call, req);\n            DispatchResult.Ok\n        },\n    }\n}\n";
    assert(count_rule(braced_inline, 21, options) == 0);
    expect_format(braced_inline, braced_inline, true, true);

    let all_expr = "fn f(r: i32) -> Rect {\n    match r {\n        1 => Rect { x: 1, y: 2 },\n        _ => clipped,\n    }\n}\n";
    assert(count_rule(all_expr, 21, options) == 0);

    let all_blocks = "fn f(s: State) -> bool {\n    match s {\n        Submit => {},\n        Closed => { return true; },\n        Failed => {\n            report();\n            return false;\n        },\n    }\n}\n";
    assert(count_rule(all_blocks, 21, options) == 0);

    let nested_ok = "fn f(a: i32, b: i32) -> i32 {\n    match a {\n        0 => {\n            match b {\n                1 => 10,\n                _ => 20,\n            }\n        },\n        _ => { 0 },\n    }\n}\n";
    assert(count_rule(nested_ok, 21, options) == 0);

    let nested_mixed = "fn f(a: i32, b: i32) -> i32 {\n    match a {\n        0 => match b {\n            1 => { 10 },\n            _ => { 20 },\n        },\n        _ => { 0 },\n    }\n}\n";
    assert(count_rule(nested_mixed, 21, options) == 1);

    let auto_cfg = formatter::FormatConfig {
        indent_width: 4,
        final_newline: true,
        compact_empty_blocks: true,
        preserve_single_item_blocks: true,
        consistent_branch_braces: true,
    };
    let auto_actual = formatter::format_source(mixed, auto_cfg);
    assert(auto_actual == braced_inline);
    assert(formatter::format_source(auto_actual, auto_cfg) == auto_actual);
    assert(count_rule(auto_actual, 21, options) == 0);
    expect_rule(auto_actual, 1, 0);

    let all_expr_actual = formatter::format_source(all_expr, auto_cfg);
    assert(all_expr_actual == all_expr);

    let nested_auto = formatter::format_source(nested_mixed, auto_cfg);
    let nested_expected = "fn f(a: i32, b: i32) -> i32 {\n    match a {\n        0 => {\n            match b {\n                1 => { 10 },\n                _ => { 20 },\n            }\n        },\n        _ => { 0 },\n    }\n}\n";
    assert(nested_auto == nested_expected);
    assert(formatter::format_source(nested_auto, auto_cfg) == nested_auto);
    assert(count_rule(nested_auto, 21, options) == 0);

    let with_comment = "fn f(status: Status) -> DispatchResult {\n    match status {\n        NeedFds => DispatchResult.NeedFds, // need fds\n        Ok => {\n            work();\n            DispatchResult.Ok\n        },\n    }\n}\n";
    let comment_expected = "fn f(status: Status) -> DispatchResult {\n    match status {\n        NeedFds => { DispatchResult.NeedFds }, // need fds\n        Ok => {\n            work();\n            DispatchResult.Ok\n        },\n    }\n}\n";
    assert(formatter::format_source(with_comment, auto_cfg) == comment_expected);

    assert(config::set_boolean(options, "format", "consistent_branch_braces", "true") == "");
    assert(options.consistent_branch_braces);
}

fn test_comment_policy() {
    expect_rule("", 20, 0);
    expect_rule("namespace demo;\n", 20, 0);
    expect_rule("// File summary.\nnamespace demo;\n", 20, 0);
    expect_rule("  // File summary.\n", 20, 0);
    expect_rule("// File summary.", 20, 0);
    expect_rule("// File summary.\r\nnamespace demo;\r\n", 20, 0);
    expect_rule("\n// File summary.\n", 20, 1);
    expect_rule("//\n", 20, 1);
    expect_rule("// \t\r\n", 20, 1);
    expect_rule("// File summary.\n// More prose.\n", 20, 1);
    expect_rule("namespace demo; // Trailing comment.\n", 20, 1);
    expect_rule("/* Block summary. */\n", 20, 1);
    expect_rule("/* Outer\n /* nested */\n */\n", 20, 1);
    expect_rule("/* Block */ // Line comment.\n", 20, 2);
    expect_rule("// File summary.\nfn f() {\n    // Explanation.\n    use(); /* Inline. */\n}\n", 20, 2);
    expect_rule("namespace demo;\n// SPDX-License-Identifier: MIT\n// tool:ignore\n", 20, 2);
    expect_rule("let URL = \"https://example.com/*path*/\";\n", 20, 0);
    expect_rule("let TEXT = \"escaped \\\" // still a string\";\n", 20, 0);
    expect_rule("let TEXT = \"\"\"\n// text\n/* text */\n\"\"\";\n", 20, 0);
    expect_rule("let SLASH = '/';\n", 20, 0);
    var options = config::defaults();
    assert(config::set_boolean(options, "lint", "file_summary_only", "false") == "");
    assert(count_rule("/* Block */\n// Other comment.\n", 20, options) == 0);
    assert(config::set_boolean(options, "lint", "file_summary_only", "true") == "");
    let issues = linter::lint("// File summary.\nnamespace demo; // Trailing comment.\n", options);
    assert(issues.len == 1);
    assert(issues[0].rule == 20);
    assert(issues[0].line == 2);
    assert(issues[0].column == 17);
}

fn test_limits_and_configuration() {
    var source: u8[>..] = [];
    source.append("fn f(){\n");
    for _ in 68 {
        source.append("// line\n");
    }
    let at_limit = str(source, "}\n");
    expect_rule(at_limit, 14, 0);
    source.append("// line\n}\n");
    expect_rule(source, 14, 1);
    var options = config::defaults();
    assert(config::set_integer(options, "lint", "max_function_lines", "71") == "");
    assert(count_rule(source, 14, options) == 0);
    assert(config::set_boolean(options, "lint", "function_length", "false") == "");
    options.max_function_lines = 1;
    assert(count_rule(source, 14, options) == 0);
    assert(config::set_boolean(options, "lint", "split_compound_assert", "false") == "");
    assert(count_rule("fn f(){assert(a&&b);}", 18, options) == 0);
}

fn test_literal_preservation() {
    let source = "fn f(){use(\"a, { b }\",'\\n');/* outer /* nested */ x */let x=1.2e-3;}\n";
    let actual = formatted(source);
    let before = lexer::lex(source);
    let after = lexer::lex(actual);
    var next: i64 = 0;
    for token in before {
        if token.kind == lexer::NEWLINE {
            continue;
        }
        while next < after.len && after[next].kind == lexer::NEWLINE {
            next += 1;
        }
        assert(next < after.len);
        assert(token.text == after[next].text);
        assert(token.kind == after[next].kind);
        next += 1;
    }
}

fn test_2026_5_syntax() {
    expect_format("namespace demo; namespace m=mat; import local; import quat; import mat;",
        "namespace demo;\n\nimport mat;\nimport quat;\n\nimport local;\n\nnamespace m = mat;\n");
    expect_rule("import mat;\nimport quat;\n\nimport local;\n\nnamespace m = mat;\n", 12, 0);
    expect_fragment("fn a(){}deprecated fn old(){}", "}\n\ndeprecated fn old()");
    expect_fragment("fn a(){}deprecated \"use b\" inline fn old(){}", "}\n\ndeprecated \"use b\" inline fn old()");
    expect_fragment("fn f(){for x,i in log {use(log[i..],log[..^1]);}}", "use(log[i..], log[..^1])");
    expect_fragment("fn f(){use(1_000,3.141_592e1_0,0xF_F.A_Bp+1_0);}", "1_000, 3.141_592e1_0, 0xF_F.A_Bp+1_0");
    expect_fragment("fn f(){return 0xF_F .abs()+0x10.len();}", "0xF_F .abs()");
    expect_fragment("fn f(){return - -x as! i64;}", "return - -x as! i64;");
    expect_fragment("fn f(){&s.a.==b||a.!=b}", "&s.a .== b || a .!= b");
    expect_rule("fn f() {\n    a.==b\n}\n", 2, 1);
}

fn test_2026_6_syntax() {
    expect_format("trusted fn a(){}coro fn b(){}fn c(){}",
        "trusted fn a() {\n}\n\ncoro fn b() {\n}\n\nfn c() {\n}\n");
    expect_format("deprecated \"use new\" trusted fn old(){}deprecated \"use c\" coro fn oc(){}",
        "deprecated \"use new\" trusted fn old() {\n}\n\ndeprecated \"use c\" coro fn oc() {\n}\n");
    expect_format("coro fn f(n: i64) -> i64 yield i64 resume i64 {let s = yield n;return s;}",
        "coro fn f(n: i64) -> i64 yield i64 resume i64 {\n    let s = yield n;\n    return s;\n}\n");
    expect_format("coro fn g(n: i64)yield i64 {yield n * n;}", "coro fn g(n: i64) yield i64 {\n    yield n * n;\n}\n");
    expect_fragment("fn f(){let ev=yield (Wait.Writable{fd:1}) as (Ready, Hangup);}",
        "yield (Wait.Writable {\n        fd: 1\n    }) as (Ready, Hangup)");
    expect_fragment("fn f(){let n=(x + 1) as i64;}", "(x + 1) as i64");
    expect_fragment("fn f(){let q=x as(u32 in nodes);}", "x as (u32 in nodes)");
    expect_format("fn f(){assert !x;assert(!x);}", "fn f() {\n    assert !x;\n    assert(!x);\n}\n");
    expect_format("const assert !holds_linear<T>, \"msg\";", "const assert !holds_linear<T>, \"msg\";\n");
    expect_fragment("fn f(){let f=serve(x);let w,more=resume(f,sense(w,g));return more;}",
        "let w, more = resume(f, sense(w, g));");
    expect_fragment("struct Node{next:linear Node&<u32>?}",
        "struct Node {\n    next: linear Node&<u32>?\n}");
    expect_fragment("fn f(h: linear Node&, d: linear u8[:]) -> linear Node& {return take(h);}",
        "fn f(h: linear Node&, d: linear u8[:]) -> linear Node& {");
    expect_rule("trusted fn f(h: linear Node&, data: linear u8[:]) -> linear Node& {return h;}\n", 11, 0);
    expect_rule("coro fn f(n: i64) yield i64 {yield n;}\n", 11, 0);
    expect_rule("struct Node{next: linear Node&<u32>?}\n", 11, 0);
    expect_rule("const assert !holds_linear<T>, \"msg\";\n", 16, 0);
    expect_rule("coro fn many(a:i32,b:i32,c:i32,d:i32,e:i32,f:i32,g:i32)yield i64{}\n", 8, 1);
    expect_rule("coro fn four() -> i32,i32,i32,i32 resume i64{}\n", 9, 1);
    expect_rule("fn f() {\n    let n = take(x.field);\n    let m = replace(a.b, v);\n}\n", 17, 0);
}

fn expect_format_config(source: const u8[:], expected: const u8[:], cfg: formatter::FormatConfig) {
    let actual = formatter::format_source(source, cfg);
    if actual != expected {
        print("Unexpected format:\n", actual, "Expected:\n", expected);
    }
    assert(actual == expected);
    let second = formatter::format_source(actual, cfg);
    assert(second == actual);
    assert_tokens_preserved(source, actual);
}

fn test_parameter_and_argument_packing() {
    let cfg = formatter::FormatConfig {
        indent_width: 4,
        final_newline: true,
        max_line_length: 60,
    };
    expect_format_config(
        "fn add5(\n    a: i32,\n    b: i32,\n    c: i32,\n    d: i32,\n    e: i32\n) -> i32 {\n    return a;\n}\n",
        "fn add5(a: i32, b: i32, c: i32, d: i32, e: i32) -> i32 {\n    return a;\n}\n",
        cfg
    );
    let bin_packed_params = "fn configure_pipeline(\n    device: const Device&, renderer: Renderer&,\n    cfg: const BackendConfig&\n) -> bool {\n    return true;\n}\n";
    expect_format_config(
        "fn configure_pipeline(device: const Device&, renderer: Renderer&, cfg: const BackendConfig&) -> bool {\n    return true;\n}\n",
        bin_packed_params,
        cfg
    );
    expect_rule(bin_packed_params, 1, 0);

    let per_line_params = "fn open_output(\n    device: const Device&,\n    renderer: Renderer&,\n    state: WaylandState&,\n    cfg: const BackendConfig&\n) -> bool {\n    return true;\n}\n";
    expect_format_config(
        "fn open_output(device: const Device&, renderer: Renderer&, state: WaylandState&, cfg: const BackendConfig&) -> bool {\n    return true;\n}\n",
        per_line_params,
        cfg
    );
    expect_rule(per_line_params, 1, 0);

    let bin_packed_args = "fn f() {\n    apply_config(\n        first_long_argument, second_long_argument,\n        third_long_argument\n    );\n}\n";
    expect_format_config(
        "fn f() {\n    apply_config(first_long_argument, second_long_argument, third_long_argument);\n}\n",
        bin_packed_args,
        cfg
    );
    expect_rule(bin_packed_args, 1, 0);

    let per_line_args = "fn f() {\n    dispatch_event(\n        first_argument,\n        second_argument,\n        third_argument,\n        fourth_argument\n    );\n}\n";
    expect_format_config(
        "fn f() {\n    dispatch_event(first_argument, second_argument, third_argument, fourth_argument);\n}\n",
        per_line_args,
        cfg
    );
    expect_rule(per_line_args, 1, 0);

    expect_format_config(
        "fn f() {\n    let ok = short_call(a, b) && very_long_secondary_call(first_arg, second_arg, third_arg, fourth_arg);\n}\n",
        "fn f() {\n    let ok = short_call(a, b) && very_long_secondary_call(\n        first_arg,\n        second_arg,\n        third_arg,\n        fourth_arg\n    );\n}\n",
        cfg
    );
    expect_format_config(
        "fn with_comment(\n    a: i32, // keep\n    b: i32\n) {\n}\n",
        "fn with_comment(\n    a: i32, // keep\n    b: i32\n) {\n}\n",
        cfg
    );
    expect_format_config(
        "fn with_trailing(\n    a: i32, b: i32, c: i32, d: i32,\n) -> i32 {\n    return a;\n}\n",
        "fn with_trailing(\n    a: i32,\n    b: i32,\n    c: i32,\n    d: i32,\n) -> i32 {\n    return a;\n}\n",
        cfg
    );
    let nested_calls = "fn f() {\n    outer(\n        inner(\n            first_very_long_arg, second_very_long_arg,\n            third_very_long_arg\n        ),\n        final_arg\n    );\n}\n";
    expect_format_config(
        "fn f() {\n    outer(inner(first_very_long_arg, second_very_long_arg, third_very_long_arg), final_arg);\n}\n",
        nested_calls,
        cfg
    );
    expect_rule(nested_calls, 1, 0);
}

fn test_packing_configuration() {
    let one_per_line = formatter::FormatConfig {
        indent_width: 4,
        final_newline: true,
        max_line_length: 60,
        bin_pack_parameters: formatter::PACK_ONE_PER_LINE,
        bin_pack_arguments: formatter::PACK_PRESERVE,
    };
    expect_format_config(
        "fn configure_pipeline(device: const Device&, renderer: Renderer&) -> bool {\n    call_something(\n        a, b\n    );\n}\n",
        "fn configure_pipeline(\n    device: const Device&,\n    renderer: Renderer&\n) -> bool {\n    call_something(\n        a, b\n    );\n}\n",
        one_per_line
    );

    let always_one = formatter::FormatConfig {
        indent_width: 4,
        final_newline: true,
        max_line_length: 120,
        bin_pack_parameters: formatter::PACK_ALWAYS_ONE_PER_LINE,
        bin_pack_arguments: formatter::PACK_ALWAYS_ONE_PER_LINE,
    };
    expect_format_config(
        "fn empty() {\n    noop();\n}\n\nfn pair(a: i32, b: i32) {\n    use(a, b);\n}\n",
        "fn empty() {\n    noop();\n}\n\nfn pair(\n    a: i32,\n    b: i32\n) {\n    use(\n        a,\n        b\n    );\n}\n",
        always_one
    );

    let unlimited = formatter::FormatConfig {
        indent_width: 4,
        final_newline: true,
        max_line_length: 55,
        bin_pack_parameters: formatter::PACK_BIN_PACK,
        bin_pack_parameters_max: 0,
    };
    expect_format_config(
        "fn open_output(a: Device&, b: Renderer&, c: State&, d: Config&) -> bool {\n    return true;\n}\n",
        "fn open_output(\n    a: Device&, b: Renderer&, c: State&, d: Config&\n) -> bool {\n    return true;\n}\n",
        unlimited
    );

    let threshold_three = formatter::FormatConfig {
        indent_width: 4,
        final_newline: true,
        max_line_length: 55,
        bin_pack_parameters: formatter::PACK_BIN_PACK,
        bin_pack_parameters_max: 3,
    };
    expect_format_config(
        "fn three_params(first_item: Device&, second_item: Renderer&, third_item: State&) -> bool {\n    return true;\n}\n",
        "fn three_params(\n    first_item: Device&,\n    second_item: Renderer&,\n    third_item: State&\n) -> bool {\n    return true;\n}\n",
        threshold_three
    );

    var options = config::defaults();
    assert(options.bin_pack_parameters == config::PACK_BIN_PACK);
    assert(options.bin_pack_parameters_max == 4);
    assert(options.bin_pack_arguments == config::PACK_BIN_PACK);
    assert(options.bin_pack_arguments_max == 4);
    assert(config::set_pack_mode(options, "format", "bin_pack_parameters", "\"one_per_line\"") == "");
    assert(options.bin_pack_parameters == config::PACK_ONE_PER_LINE);
    assert(config::set_pack_mode(options, "format", "bin_pack_parameters", "AlwaysOnePerLine") == "");
    assert(options.bin_pack_parameters == config::PACK_ALWAYS_ONE_PER_LINE);
    assert(config::set_boolean(options, "format", "bin_pack_arguments", "false") == "");
    assert(options.bin_pack_arguments == config::PACK_ONE_PER_LINE);
    assert(config::set_boolean(options, "format", "bin_pack_arguments", "true") == "");
    assert(options.bin_pack_arguments == config::PACK_BIN_PACK);
    assert(config::set_pack_mode(options, "format", "bin_pack_arguments", "\"preserve\"") == "");
    assert(options.bin_pack_arguments == config::PACK_PRESERVE);
    assert(config::set_pack_mode(options, "format", "bin_pack_arguments", "\"bogus\"").len > 0);
    assert(config::set_integer(options, "format", "bin_pack_parameters_max", "0") == "");
    assert(options.bin_pack_parameters_max == 0);
    assert(config::set_integer(options, "format", "bin_pack_arguments_max", "3") == "");
    assert(options.bin_pack_arguments_max == 3);
    assert(config::set_integer(options, "format", "bin_pack_parameters_max", "-1").len > 0);
}

fn test_corpus_file(path: const u8[:]) {
    var source: u8[>..] = [];
    assert(read_file(path, source));
    let actual = formatted(source);
    let second = formatted(actual);
    if second != actual {
        print("Unstable formatting: ", path, "\n");
    }
    assert(second == actual);
    assert_tokens_preserved(source, actual);
}

fn main() {
    test_statement_blocks();
    test_loop_bindings();
    test_braces_in_arguments();
    test_continued_block_headers();
    test_block_styles();
    test_inline_struct_literals();
    test_boolean_operator_wrapping();
    test_match_arm_blank_lines();
    test_consistent_if_branch_layout();
    test_operator_continuations();
    test_references_and_angles();
    test_modifiers();
    test_imports();
    test_parens_and_constants();
    test_reference_bindings();
    test_assertions_and_loops();
    test_consistent_branch_braces();
    test_comment_policy();
    test_limits_and_configuration();
    test_literal_preservation();
    test_2026_5_syntax();
    test_2026_6_syntax();
    test_parameter_and_argument_packing();
    test_packing_configuration();
    let argv = args();
    for i in 1..argv.len {
        test_corpus_file(argv[i]);
    }
    print("goosefmt regression tests passed\n");
}
