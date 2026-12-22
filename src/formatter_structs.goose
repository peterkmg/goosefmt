// Inline struct-literal detection and single-line measurement for Goose formatting.
namespace formatter;

import formatter_rules;
import lexer;

struct StructMeasure {
    length: i64,
    previous_index: i64,
    square_depth: i64,
    delims: u8[64],
    delim_count: i64,
    pending_space: bool,
    started: bool,
}

fn is_struct_non_type_keyword(text: const u8[:]) -> bool {
    return text == "if" || text == "else" || text == "while" || text == "for"
        || text == "loop" || text == "guard" || text == "match" || text == "return"
        || text == "break" || text == "continue" || text == "yield" || text == "resume"
        || text == "as" || text == "in" || text == "from" || text == "let"
        || text == "var" || text == "const" || text == "type" || text == "struct"
        || text == "enum" || text == "namespace" || text == "import" || text == "fn"
        || text == "block" || text == "reusable" || is_function_modifier(text);
}

fn struct_matching_angle_open(tokens: lexer::Token[:], close: i64, marks: bool[:]) -> i64 {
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

fn struct_matching_brace_close(tokens: lexer::Token[:], open: i64) -> i64 {
    var depth: i64 = 0;
    for i in open..tokens.len {
        if tokens[i].kind != lexer::PUNCTUATION {
            continue;
        }
        if tokens[i].text == "{" {
            depth += 1;
        } else if tokens[i].text == "}" {
            depth -= 1;
            if depth == 0 {
                return i;
            }
        }
    }
    return -1;
}

fn is_struct_literal_open(tokens: lexer::Token[:], open: i64, marks: bool[:]) -> bool {
    let prev = previous_significant(tokens, open);
    if prev < 0 {
        return false;
    }
    var target = prev;
    if marks[target] && (tokens[target].text == ">" || tokens[target].text == ">>") {
        let angle_open = struct_matching_angle_open(tokens, target, marks);
        if angle_open < 0 {
            return false;
        }
        target = previous_significant(tokens, angle_open);
        if target < 0 {
            return false;
        }
    }
    if tokens[target].kind != lexer::IDENT || is_struct_non_type_keyword(tokens[target].text) {
        return false;
    }

    var nested_braces: i64 = 0;
    var parens: i64 = 0;
    var squares: i64 = 0;
    var i = open - 1;
    while i >= 0 {
        let token = tokens[i];
        if token.kind == lexer::NEWLINE || token.kind == lexer::COMMENT {
            i -= 1;
            continue;
        }
        let text = token.text;
        if text == "}" {
            nested_braces += 1;
        } else if text == "{" {
            if nested_braces == 0 {
                return true;
            }
            nested_braces -= 1;
        } else if text == ")" {
            parens += 1;
        } else if text == "(" {
            if parens == 0 {
                return true;
            }
            parens -= 1;
        } else if text == "]" {
            squares += 1;
        } else if text == "[" {
            if squares == 0 {
                return true;
            }
            squares -= 1;
        } else if nested_braces == 0 && parens == 0 && squares == 0 {
            if text == "=>" || text == ";" || text == "," || text == "=" || text == ".="
                || text == ":" || text == "return" {
                    return true;
            }
            if text == "struct" || text == "enum" || text == "match" || text == "if"
                || text == "else" || text == "while" || text == "for" || text == "loop"
                || text == "guard" || text == "block" || text == "fn"
                || is_function_modifier(text) {
                    return false;
            }
        }
        i -= 1;
    }
    return false;
}

fn struct_brace_is_compact_empty(tokens: lexer::Token[:], open: i64, compact_empty: bool) -> bool {
    if !compact_empty {
        return false;
    }
    var j = open + 1;
    while j < tokens.len && tokens[j].kind == lexer::NEWLINE {
        j += 1;
    }
    return j < tokens.len && tokens[j].kind == lexer::PUNCTUATION && tokens[j].text == "}";
}

recursive fn struct_literal_close(
    tokens: lexer::Token[:],
    open: i64,
    marks: bool[:],
    compact_empty: bool
) -> i64 {
    if !is_struct_literal_open(tokens, open, marks) {
        return -1;
    }
    let close = struct_matching_brace_close(tokens, open);
    if close < 0 {
        return -1;
    }
    let first = next_significant(tokens, open + 1);
    if first >= close {
        return -1;
    }
    let last = previous_significant(tokens, close);
    if last > open && tokens[last].kind == lexer::PUNCTUATION && tokens[last].text == "," {
        return -1;
    }

    var parens: i64 = 0;
    var squares: i64 = 0;
    var i = open + 1;
    while i < close {
        let token = tokens[i];
        if token.kind == lexer::NEWLINE {
            i += 1;
            continue;
        }
        if token.kind == lexer::COMMENT || token.end_line > token.line {
            return -1;
        }
        let text = token.text;
        let punct = token.kind == lexer::PUNCTUATION;
        if punct && text == "{" {
            if struct_brace_is_compact_empty(tokens, i, compact_empty) {
                i = struct_matching_brace_close(tokens, i) + 1;
                continue;
            }
            let nested_close = struct_literal_close(tokens, i, marks, compact_empty);
            if nested_close < 0 {
                return -1;
            }
            i = nested_close + 1;
            continue;
        }
        if punct && text == "(" {
            parens += 1;
        } else if punct && text == ")" && parens > 0 {
            parens -= 1;
        } else if punct && text == "[" {
            squares += 1;
        } else if punct && text == "]" && squares > 0 {
            squares -= 1;
        } else if parens == 0 && squares == 0 && (text == ";" || text == "=>") {
            return -1;
        }
        i += 1;
    }
    return close;
}

fn struct_measure_init(square_depth: i64, previous_index: i64) -> StructMeasure {
    var m = StructMeasure {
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

fn struct_measure_add(m: StructMeasure&, text: const u8[:]) {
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

fn struct_measure_space(m: StructMeasure&) {
    if m.started {
        m.pending_space = true;
    }
}

fn struct_measure_punct(
    m: StructMeasure&,
    tokens: lexer::Token[:],
    i: i64,
    marks: bool[:],
    compact_empty: bool
) -> bool {
    let text = tokens[i].text;
    if text == "{" && tokens[i].kind == lexer::PUNCTUATION {
        struct_measure_space(m);
        struct_measure_add(m, text);
        if !struct_brace_is_compact_empty(tokens, i, compact_empty) {
            struct_measure_space(m);
        }
        return true;
    }
    if text == "}" && tokens[i].kind == lexer::PUNCTUATION {
        if !(compact_empty && m.previous_index >= 0 && tokens[m.previous_index].text == "{") {
            struct_measure_space(m);
        }
        struct_measure_add(m, text);
        return true;
    }
    if text == "(" || text == "[" {
        if needs_space(tokens, m.previous_index, i, marks) {
            struct_measure_space(m);
        }
        struct_measure_add(m, text);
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
        struct_measure_add(m, text);
        if m.delim_count > 0 && opening_delimiter(text[0]) == m.delims[m.delim_count - 1] {
            m.delim_count -= 1;
        }
        if text == "]" && m.square_depth > 0 {
            m.square_depth -= 1;
        }
        return true;
    }
    if text == ";" || text == "," {
        struct_measure_add(m, text);
        struct_measure_space(m);
        return true;
    }
    if text == ":" {
        struct_measure_add(m, text);
        if m.delim_count == 0 || m.delims[m.delim_count - 1] != '[' {
            struct_measure_space(m);
        }
        return true;
    }
    if text == "." || text == "::" {
        struct_measure_add(m, text);
        return true;
    }
    return false;
}

fn struct_measure_token(
    m: StructMeasure&,
    tokens: lexer::Token[:],
    i: i64,
    marks: bool[:],
    compact_empty: bool
) {
    let token = tokens[i];
    if token.kind == lexer::NEWLINE || token.kind == lexer::COMMENT {
        return;
    }
    if m.started && m.previous_index >= 0 && requires_token_gap(tokens, m.previous_index, i) {
        struct_measure_space(m);
    }
    if struct_measure_punct(m, tokens, i, marks, compact_empty) {
        m.previous_index = i;
        return;
    }
    if marks[i] {
        if needs_space(tokens, m.previous_index, i, marks) {
            struct_measure_space(m);
        }
        struct_measure_add(m, token.text);
        m.previous_index = i;
        return;
    }
    if token.kind == lexer::OPERATOR {
        if token.text == "?" || token.text == "++" || token.text == "--"
            || (token.text == "&" && is_type_reference(tokens, i))
            || is_array_bound(tokens, i, m.square_depth) {
                struct_measure_add(m, token.text);
        } else if token.text == "!" || token.text == "~" || is_unary(tokens, i) {
            if needs_space(tokens, m.previous_index, i, marks) {
                struct_measure_space(m);
            }
            struct_measure_add(m, token.text);
        } else {
            struct_measure_space(m);
            struct_measure_add(m, token.text);
            struct_measure_space(m);
        }
        m.previous_index = i;
        return;
    }
    if needs_space(tokens, m.previous_index, i, marks) {
        struct_measure_space(m);
    }
    struct_measure_add(m, token.text);
    m.previous_index = i;
}

fn struct_current_line_width(w: Writer&) -> i64 {
    if w.line_start {
        return 0;
    }
    var i = w.output.len - 1;
    while i >= 0 && w.output[i] != '\n' {
        i -= 1;
    }
    return w.output.len - 1 - i;
}

fn struct_suffix_width(w: Writer&, tokens: lexer::Token[:], close: i64, marks: bool[:]) -> i64 {
    var m = struct_measure_init(w.square_depth, -1);
    let top = w.nesting.count - 1;
    let in_layout = top >= 0 && w.nesting.delimiters[top] == '{'
        && w.block_contexts[top] == BLOCK_LAYOUT;
    struct_measure_token(m, tokens, close, marks, w.compact_empty_blocks);
    var paren_depth: i64 = 0;
    var square_depth: i64 = 0;
    var i = close + 1;
    while i < tokens.len {
        let token = tokens[i];
        if token.kind == lexer::NEWLINE || token.kind == lexer::COMMENT {
            break;
        }
        if paren_depth == 0 && square_depth == 0 {
            if token.text == "}" {
                break;
            }
            if token.text == ";" || token.text == "{" || (in_layout && token.text == ",") {
                struct_measure_token(m, tokens, i, marks, w.compact_empty_blocks);
                break;
            }
        }
        if token.kind == lexer::PUNCTUATION && token.text == "(" {
            paren_depth += 1;
        } else if token.kind == lexer::PUNCTUATION && token.text == ")" && paren_depth > 0 {
            paren_depth -= 1;
        } else if token.kind == lexer::PUNCTUATION && token.text == "[" {
            square_depth += 1;
        } else if token.kind == lexer::PUNCTUATION && token.text == "]" && square_depth > 0 {
            square_depth -= 1;
        }
        struct_measure_token(m, tokens, i, marks, w.compact_empty_blocks);
        i += 1;
    }
    return m.length - 1;
}

fn inline_struct_literal_fits(w: Writer&, tokens: lexer::Token[:], open: i64, marks: bool[:]) -> bool {
    if !w.inline_struct_literals {
        return false;
    }
    if w.inline_struct_depth > 0 {
        return true;
    }
    let close = struct_literal_close(tokens, open, marks, w.compact_empty_blocks);
    if close < 0 {
        return false;
    }
    let col_after_open = struct_current_line_width(w);
    var body = struct_measure_init(w.square_depth, open);
    let start = open + 1;
    for i in start..close {
        struct_measure_token(body, tokens, i, marks, w.compact_empty_blocks);
    }
    let suffix = struct_suffix_width(w, tokens, close, marks);
    return col_after_open + 1 + body.length + 2 + suffix <= w.max_line_length;
}
