// Parameter and argument list classification, scanning, and wrapping.
namespace formatter;

import formatter_measure;
import formatter_rules;
import lexer;

let PACK_PRESERVE: i32 = 0;
let PACK_BIN_PACK: i32 = 1;
let PACK_ONE_PER_LINE: i32 = 2;
let PACK_ALWAYS_ONE_PER_LINE: i32 = 3;

let LIST_NONE: i32 = 0;
let LIST_PARAMETERS: i32 = 1;
let LIST_ARGUMENTS: i32 = 2;

struct ListItem {
    start: i64 = 0,
    end: i64 = 0,
    comma_index: i64 = -1,
    forces_multiline: bool = false,
}

struct ListStack {
    items: ListItem[512] = [ListItem {
    }; 512],
    count: i64 = 0,
}

struct ListScan {
    close: i64,
    kind: i32,
    valid: bool,
    has_trailing_comma: bool,
    forces_multiline: bool,
    item_base: i64,
    item_count: i64,
}

fn is_non_call_keyword(text: const u8[:]) -> bool {
    return text == "if" || text == "else" || text == "while" || text == "for"
        || text == "loop" || text == "guard" || text == "match" || text == "return"
        || text == "break" || text == "continue" || text == "yield" || text == "as"
        || text == "in" || text == "from" || text == "let" || text == "var"
        || text == "const" || text == "type" || text == "struct" || text == "enum"
        || text == "namespace" || text == "import" || text == "fn" || text == "block"
        || text == "reusable" || is_function_modifier(text);
}

fn matching_angle_open(tokens: lexer::Token[:], close: i64, marks: bool[:]) -> i64 {
    var depth: i64 = 0;
    var i = close;
    while i >= 0 {
        if marks[i] {
            if tokens[i].text == ">>" {
                depth += 2;
            } else if tokens[i].text == ">" {
                depth += 1;
            } else if tokens[i].text == "<" {
                depth -= 1;
                if depth <= 0 {
                    return i;
                }
            }
        }
        i -= 1;
    }
    return -1;
}

fn matching_paren_close(tokens: lexer::Token[:], open: i64) -> i64 {
    var depth: i64 = 0;
    for i in open..tokens.len {
        if tokens[i].kind != lexer::PUNCTUATION {
            continue;
        }
        if tokens[i].text == "(" {
            depth += 1;
        } else if tokens[i].text == ")" {
            depth -= 1;
            if depth == 0 {
                return i;
            }
        }
    }
    return -1;
}

fn classify_paren_list(tokens: lexer::Token[:], open: i64, marks: bool[:]) -> i32 {
    let prev = previous_significant(tokens, open);
    if prev < 0 {
        return LIST_NONE;
    }
    var target = prev;
    var had_generic = false;
    if marks[target] && (tokens[target].text == ">" || tokens[target].text == ">>") {
        let angle_open = matching_angle_open(tokens, target, marks);
        if angle_open < 0 {
            return LIST_NONE;
        }
        target = previous_significant(tokens, angle_open);
        if target < 0 {
            return LIST_NONE;
        }
        had_generic = true;
    }
    let token = tokens[target];
    if !had_generic && token.kind == lexer::IDENT && token.text == "fn" {
        return LIST_PARAMETERS;
    }
    if token.kind == lexer::IDENT {
        let before = previous_significant(tokens, target);
        if before >= 0 && tokens[before].text == "::" {
            let before_scope = previous_significant(tokens, before);
            if before_scope >= 0 && tokens[before_scope].text == "fn" {
                return LIST_PARAMETERS;
            }
        } else if before >= 0 && tokens[before].text == "fn" {
            return LIST_PARAMETERS;
        }
        if !had_generic && is_non_call_keyword(token.text) {
            return LIST_NONE;
        }
        return LIST_ARGUMENTS;
    }
    if !had_generic && token.kind == lexer::PUNCTUATION
        && (token.text == ")" || token.text == "]") {
            return LIST_ARGUMENTS;
    }
    return LIST_NONE;
}

fn list_pack_settings(w: Writer&, kind: i32) -> i32, i64 {
    if kind == LIST_PARAMETERS {
        return w.bin_pack_parameters, w.bin_pack_parameters_max;
    }
    if kind == LIST_ARGUMENTS {
        return w.bin_pack_arguments, w.bin_pack_arguments_max;
    }
    return PACK_PRESERVE, 0;
}

fn brace_is_compact_empty(w: Writer&, tokens: lexer::Token[:], open: i64) -> bool {
    if !w.compact_empty_blocks {
        return false;
    }
    var j = open + 1;
    while j < tokens.len && tokens[j].kind == lexer::NEWLINE {
        j += 1;
    }
    return j < tokens.len && tokens[j].kind == lexer::PUNCTUATION && tokens[j].text == "}";
}

fn nested_list_forces_multiline(w: Writer&, tokens: lexer::Token[:], open: i64, marks: bool[:]) -> bool {
    let kind = classify_paren_list(tokens, open, marks);
    if kind == LIST_NONE {
        return false;
    }
    let mode, _ = list_pack_settings(w, kind);
    if mode == PACK_PRESERVE {
        return false;
    }
    let close = matching_paren_close(tokens, open);
    if close < 0 {
        return false;
    }
    let first = next_significant(tokens, open + 1);
    if first >= close {
        return false;
    }
    if mode == PACK_ALWAYS_ONE_PER_LINE {
        return true;
    }
    let last = previous_significant(tokens, close);
    return last > open && tokens[last].kind == lexer::PUNCTUATION && tokens[last].text == ",";
}

fn empty_list_scan(close: i64, kind: i32, item_base: i64) -> ListScan {
    return ListScan {
        close: close,
        kind: kind,
        valid: false,
        has_trailing_comma: false,
        forces_multiline: false,
        item_base: item_base,
        item_count: 0,
    };
}

fn push_list_item(stack: ListStack&, scan: ListScan&, item: ListItem) -> bool {
    if stack.count >= stack.items.len {
        stack.count = scan.item_base;
        scan.valid = false;
        return false;
    }
    stack.items[stack.count] = item;
    stack.count += 1;
    scan.item_count += 1;
    if item.forces_multiline {
        scan.forces_multiline = true;
    }
    return true;
}

fn empty_list_item() -> ListItem {
    return ListItem {
        start: -1,
        end: -1,
        comma_index: -1,
        forces_multiline: false
    };
}

fn scan_list_items(w: Writer&, tokens: lexer::Token[:], stack: ListStack&, open: i64, marks: bool[:], scan: ListScan&) {
    var parens: i64 = 0;
    var squares: i64 = 0;
    var braces: i64 = 0;
    var angles: i64 = 0;
    var item = empty_list_item();
    let start = open + 1;

    for i in start..scan.close {
        let token = tokens[i];
        if token.kind == lexer::NEWLINE {
            continue;
        }
        if token.kind == lexer::COMMENT || token.end_line > token.line {
            stack.count = scan.item_base;
            scan.valid = false;
            return;
        }
        let text = token.text;
        let punct = token.kind == lexer::PUNCTUATION;
        if punct && text == "{" {
            if !brace_is_compact_empty(w, tokens, i) {
                stack.count = scan.item_base;
                scan.valid = false;
                return;
            }
            braces += 1;
        } else if punct && text == "}" && braces > 0 {
            braces -= 1;
        } else if punct && text == "," && parens == 0 && squares == 0 && braces == 0 && angles == 0 {
            if item.start >= 0 {
                item.comma_index = i;
                if !push_list_item(stack, scan, item) {
                    return;
                }
                item = empty_list_item();
            }
            continue;
        } else if punct && text == "(" {
            if nested_list_forces_multiline(w, tokens, i, marks) {
                item.forces_multiline = true;
            }
            parens += 1;
        } else if punct && text == ")" && parens > 0 {
            parens -= 1;
        } else if punct && text == "[" {
            squares += 1;
        } else if punct && text == "]" && squares > 0 {
            squares -= 1;
        } else if marks[i] && text == "<" {
            angles += 1;
        } else if marks[i] && (text == ">" || text == ">>") && angles > 0 {
            angles -= if text == ">>" {
                2
            } else {
                1
            };
        }
        if item.start < 0 {
            item.start = i;
        }
        item.end = i;
    }

    if item.start >= 0 {
        push_list_item(stack, scan, item);
    } else if scan.item_count > 0 {
        scan.has_trailing_comma = true;
    }
}

fn scan_paren_list(w: Writer&, tokens: lexer::Token[:], stack: ListStack&, open: i64, marks: bool[:]) -> ListScan {
    let base = stack.count;
    let kind = classify_paren_list(tokens, open, marks);
    if kind == LIST_NONE {
        return empty_list_scan(-1, LIST_NONE, base);
    }
    let mode, _ = list_pack_settings(w, kind);
    let close = if mode == PACK_PRESERVE {
        -1
    } else {
        matching_paren_close(tokens, open)
    };
    if close < 0 {
        return empty_list_scan(-1, kind, base);
    }
    var scan = empty_list_scan(close, kind, base);
    scan.valid = true;
    scan_list_items(w, tokens, stack, open, marks, scan);
    return scan;
}

recursive fn write_multiline_list(
    w: Writer&,
    tokens: lexer::Token[:],
    marks: bool[:],
    function_breaks: bool[:],
    stack: ListStack&,
    scan: ListScan
) {
    let mode, threshold = list_pack_settings(w, scan.kind);
    let use_bin_pack = mode == PACK_BIN_PACK && (threshold == 0 || scan.item_count < threshold);
    newline(w);
    var prev_multiline = false;
    for k in scan.item_count {
        let item = stack.items[scan.item_base + k];
        if k > 0 {
            if !use_bin_pack || prev_multiline || item.forces_multiline {
                newline(w);
            } else {
                let item_width = measure_item_width(w, tokens, item, marks);
                if current_line_width(w) + 1 + item_width > w.max_line_length {
                    newline(w);
                }
            }
        }
        let item_stop = if item.comma_index >= 0 {
            item.comma_index
        } else {
            item.end
        };
        let before_len = w.output.len;
        let item_span = RangeSpan {
            start: item.start,
            end: item.end + 1,
            enclosing_stop: item_stop
        };
        format_tokens_range(w, tokens, marks, function_breaks, stack, item_span);
        if item.comma_index >= 0 {
            write_token(w, tokens, item.comma_index, marks);
            w.previous_index = item.comma_index;
        }
        prev_multiline = output_has_newline_since(w.output, before_len);
    }
    stack.count = scan.item_base;
    newline(w);
}

recursive fn try_format_paren_list(
    w: Writer&,
    tokens: lexer::Token[:],
    marks: bool[:],
    function_breaks: bool[:],
    stack: ListStack&,
    span: RangeSpan
) -> i64 {
    let open = span.start;
    let enclosing_stop = span.enclosing_stop;
    if in_inline_block(w) {
        return -1;
    }
    let scan = scan_paren_list(w, tokens, stack, open, marks);
    if !scan.valid {
        return -1;
    }
    let mode, _ = list_pack_settings(w, scan.kind);
    write_delimiter(w, tokens, open, marks);
    w.previous_index = open;
    if scan.item_count == 0 {
        stack.count = scan.item_base;
        write_delimiter(w, tokens, scan.close, marks);
        w.previous_index = scan.close;
        return scan.close + 1;
    }

    let col_after_open = current_line_width(w);
    let flat_items = measure_flat_range(w, tokens, open + 1, scan.close, open, marks);
    let suffix = measure_list_suffix(w, tokens, scan.close, marks, enclosing_stop);
    let item_indent_cols = indent_level(w.nesting, 'a', false) * w.indent_width;
    let keep_single_literal = scan.item_count == 1
        && is_unbreakable_single_literal(w, tokens, stack.items[scan.item_base], item_indent_cols);
    let fits_one_line = mode != PACK_ALWAYS_ONE_PER_LINE && !scan.has_trailing_comma
        && !scan.forces_multiline
        && (col_after_open + flat_items + suffix <= w.max_line_length || keep_single_literal);
    if fits_one_line {
        stack.count = scan.item_base;
        let saved_flat = w.force_flat;
        w.force_flat = true;
        let flat_span = RangeSpan {
            start: open + 1,
            end: scan.close,
            enclosing_stop: enclosing_stop
        };
        format_tokens_range(w, tokens, marks, function_breaks, stack, flat_span);
        w.force_flat = saved_flat;
    } else {
        write_multiline_list(w, tokens, marks, function_breaks, stack, scan);
    }
    write_delimiter(w, tokens, scan.close, marks);
    w.previous_index = scan.close;
    return scan.close + 1;
}
