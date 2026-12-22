// Flat width and line-suffix measurement for Goose list formatting.
namespace formatter;

import formatter_rules;
import lexer;

struct FlatMeasure {
    length: i64,
    previous_index: i64,
    square_depth: i64,
    delims: u8[64],
    delim_count: i64,
    pending_space: bool,
    started: bool,
}

fn flat_measure(square_depth: i64, previous_index: i64) -> FlatMeasure {
    var m = FlatMeasure {
        length: 0,
        previous_index: previous_index,
        square_depth: square_depth,
        delims: [0; 64],
        delim_count: 0,
        pending_space: false,
        started: false,
    };
    if square_depth > 0 {
        m.delims[0] = '[';
        m.delim_count = 1;
    }
    return m;
}

fn flat_add_text(m: FlatMeasure&, text: const u8[:]) {
    if text.len == 0 {
        return;
    }
    if m.pending_space && m.started {
        m.length += 1;
    }
    m.pending_space = false;
    m.length += text.len;
    m.started = true;
}

fn flat_space(m: FlatMeasure&) {
    if m.started {
        m.pending_space = true;
    }
}

fn flat_measure_punct(m: FlatMeasure&, tokens: lexer::Token[:], i: i64, marks: bool[:], compact_empty: bool) -> bool {
    let text = tokens[i].text;
    if text == "{" && tokens[i].kind == lexer::PUNCTUATION {
        flat_space(m);
        flat_add_text(m, text);
        return true;
    }
    if text == "}" && tokens[i].kind == lexer::PUNCTUATION {
        if !(compact_empty && m.previous_index >= 0 && tokens[m.previous_index].text == "{") {
            flat_space(m);
        }
        flat_add_text(m, text);
        return true;
    }
    if text == "(" || text == "[" {
        if needs_space(tokens, m.previous_index, i, marks) {
            flat_space(m);
        }
        flat_add_text(m, text);
        if text == "[" {
            m.square_depth += 1;
        }
        if m.delim_count < m.delims.len {
            m.delims[m.delim_count] = text[0];
            m.delim_count += 1;
        }
        return true;
    }
    if text == ")" || text == "]" {
        flat_add_text(m, text);
        if m.delim_count > 0 && opening_delimiter(text[0]) == m.delims[m.delim_count - 1] {
            m.delim_count -= 1;
        }
        if text == "]" && m.square_depth > 0 {
            m.square_depth -= 1;
        }
        return true;
    }
    if text == ";" || text == "," {
        flat_add_text(m, text);
        flat_space(m);
        return true;
    }
    if text == ":" {
        flat_add_text(m, text);
        if m.delim_count == 0 || m.delims[m.delim_count - 1] != '[' {
            flat_space(m);
        }
        return true;
    }
    if text == "." || text == "::" {
        flat_add_text(m, text);
        return true;
    }
    return false;
}

fn flat_measure_token(m: FlatMeasure&, tokens: lexer::Token[:], i: i64, marks: bool[:], compact_empty: bool) {
    let token = tokens[i];
    if token.kind == lexer::NEWLINE || token.kind == lexer::COMMENT {
        return;
    }
    if m.started && m.previous_index >= 0 && requires_token_gap(tokens, m.previous_index, i) {
        flat_space(m);
    }
    if flat_measure_punct(m, tokens, i, marks, compact_empty) {
        m.previous_index = i;
        return;
    }
    if marks[i] {
        if needs_space(tokens, m.previous_index, i, marks) {
            flat_space(m);
        }
        flat_add_text(m, token.text);
        m.previous_index = i;
        return;
    }
    if token.kind == lexer::OPERATOR {
        if token.text == "?" || token.text == "++" || token.text == "--"
            || (token.text == "&" && is_type_reference(tokens, i))
            || is_array_bound(tokens, i, m.square_depth) {
                flat_add_text(m, token.text);
        } else if token.text == "!" || token.text == "~" || is_unary(tokens, i) {
            if needs_space(tokens, m.previous_index, i, marks) {
                flat_space(m);
            }
            flat_add_text(m, token.text);
        } else {
            flat_space(m);
            flat_add_text(m, token.text);
            flat_space(m);
        }
        m.previous_index = i;
        return;
    }
    if needs_space(tokens, m.previous_index, i, marks) {
        flat_space(m);
    }
    flat_add_text(m, token.text);
    m.previous_index = i;
}

fn measure_flat_range(
    w: Writer&,
    tokens: lexer::Token[:],
    start: i64,
    end: i64,
    previous_index: i64,
    marks: bool[:]
) -> i64 {
    var m = flat_measure(w.square_depth, previous_index);
    for i in start..end {
        flat_measure_token(m, tokens, i, marks, w.compact_empty_blocks);
    }
    return m.length;
}

fn measure_item_width(w: Writer&, tokens: lexer::Token[:], item: ListItem, marks: bool[:]) -> i64 {
    var m = flat_measure(w.square_depth, -1);
    for i in item.start..(item.end + 1) {
        flat_measure_token(m, tokens, i, marks, w.compact_empty_blocks);
    }
    if item.comma_index >= 0 {
        flat_measure_token(m, tokens, item.comma_index, marks, w.compact_empty_blocks);
    }
    return m.length;
}

fn measure_list_suffix(w: Writer&, tokens: lexer::Token[:], close: i64, marks: bool[:], enclosing_stop: i64) -> i64 {
    var m = flat_measure(w.square_depth, -1);
    let in_layout = w.nesting.count >= 2 && w.nesting.delimiters[w.nesting.count - 2] == '{'
        && w.block_contexts[w.nesting.count - 2] == BLOCK_LAYOUT;
    flat_measure_token(m, tokens, close, marks, w.compact_empty_blocks);
    var paren_depth: i64 = 0;
    var square_depth: i64 = 0;
    var i = close + 1;
    while i < tokens.len {
        if enclosing_stop >= 0 && i > enclosing_stop {
            break;
        }
        let token = tokens[i];
        if token.kind == lexer::NEWLINE || token.kind == lexer::COMMENT {
            break;
        }
        if paren_depth == 0 && square_depth == 0 {
            if token.text == "}" {
                break;
            }
            if token.text == ";" || token.text == "{" || (in_layout && token.text == ",") {
                flat_measure_token(m, tokens, i, marks, w.compact_empty_blocks);
                break;
            }
        }
        if token.kind == lexer::PUNCTUATION && token.text == "(" {
            let next_kind = classify_paren_list(tokens, i, marks);
            if next_kind != LIST_NONE {
                let next_mode, _ = list_pack_settings(w, next_kind);
                if next_mode != PACK_PRESERVE {
                    flat_measure_token(m, tokens, i, marks, w.compact_empty_blocks);
                    break;
                }
            }
            paren_depth += 1;
        } else if token.kind == lexer::PUNCTUATION && token.text == ")" {
            if paren_depth == 0 && enclosing_stop >= 0 {
                break;
            }
            if paren_depth > 0 {
                paren_depth -= 1;
            }
        } else if token.kind == lexer::PUNCTUATION && token.text == "[" {
            square_depth += 1;
        } else if token.kind == lexer::PUNCTUATION && token.text == "]" && square_depth > 0 {
            square_depth -= 1;
        }
        flat_measure_token(m, tokens, i, marks, w.compact_empty_blocks);
        i += 1;
    }
    return m.length;
}

fn current_line_width(w: Writer&) -> i64 {
    if w.line_start {
        return 0;
    }
    var i = w.output.len - 1;
    while i >= 0 && w.output[i] != '\n' {
        i -= 1;
    }
    return w.output.len - 1 - i;
}

fn output_has_newline_since(output: const u8[:], start: i64) -> bool {
    for i in start..output.len {
        if output[i] == '\n' {
            return true;
        }
    }
    return false;
}

fn is_unbreakable_single_literal(w: Writer&, tokens: lexer::Token[:], item: ListItem, item_indent_cols: i64) -> bool {
    return item.start == item.end && tokens[item.start].kind == lexer::STRING
        && item_indent_cols + tokens[item.start].text.len > w.max_line_length;
}
