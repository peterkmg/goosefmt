// Overflowing boolean-expression splitting for Goose formatting.
namespace formatter;

import formatter_rules;
import lexer;

let BOOL_BREAK_PRESERVE: i32 = 0;
let BOOL_BREAK_BEFORE: i32 = 1;
let BOOL_BREAK_AFTER: i32 = 2;

struct BoolChain {
    end: i64,
    op_count: i64,
    ops: i64[64],
    valid: bool,
}

struct BoolMeasure {
    length: i64,
    previous_index: i64,
    square_depth: i64,
    delims: u8[64],
    delim_count: i64,
    pending_space: bool,
    started: bool,
}

fn is_bool_statement_keyword(text: const u8[:]) -> bool {
    return text == "return" || text == "if" || text == "else" || text == "while"
        || text == "for" || text == "guard" || text == "match" || text == "let"
        || text == "var" || text == "const" || text == "fn" || text == "struct"
        || text == "enum" || text == "type" || text == "namespace" || text == "import"
        || text == "loop" || text == "block" || text == "break" || text == "continue"
        || text == "yield" || text == "reusable" || is_function_modifier(text);
}

fn is_assignment_operator(text: const u8[:]) -> bool {
    return text == "=" || text == ".=" || text == "+=" || text == "-=" || text == "*="
        || text == "/=" || text == "%=" || text == "&=" || text == "|=" || text == "^="
        || text == "<<=" || text == ">>=";
}

fn can_start_boolean_chain(w: Writer&, tokens: lexer::Token[:], i: i64) -> bool {
    if w.break_boolean_operators == BOOL_BREAK_PRESERVE || in_inline_block(w) {
        return false;
    }
    let token = tokens[i];
    if token.kind == lexer::NEWLINE || token.kind == lexer::COMMENT {
        return false;
    }
    if token.kind == lexer::IDENT && is_bool_statement_keyword(token.text) {
        return false;
    }
    if token.kind == lexer::OPERATOR && (token.text == "&&" || token.text == "||") {
        return false;
    }
    if token.kind == lexer::PUNCTUATION
        && (token.text == ")" || token.text == "]" || token.text == "}"
        || token.text == ";" || token.text == "," || token.text == "{" || token.text == ".") {
            return false;
    }
    if w.line_start || w.previous_index < 0 {
        return true;
    }
    let prev = tokens[w.previous_index].text;
    return prev == "return" || prev == "if" || prev == "while" || prev == "guard"
        || prev == "=" || prev == ".=" || prev == "=>" || prev == "("
        || prev == "[" || prev == "," || prev == ":" || prev == ";"
        || prev == "{" || prev == "}";
}

fn empty_bool_chain() -> BoolChain {
    return BoolChain {
        end: -1,
        op_count: 0,
        ops: [0; 64],
        valid: false,
    };
}

fn scan_boolean_chain(tokens: lexer::Token[:], start: i64, limit: i64, marks: bool[:]) -> BoolChain {
    var chain = empty_bool_chain();
    var parens: i64 = 0;
    var squares: i64 = 0;
    var braces: i64 = 0;
    var angles: i64 = 0;
    var i = start;
    while i < limit {
        let token = tokens[i];
        if token.kind == lexer::NEWLINE {
            i += 1;
            continue;
        }
        if token.kind == lexer::COMMENT || token.end_line > token.line {
            return empty_bool_chain();
        }
        let text = token.text;
        let at_top = parens == 0 && squares == 0 && braces == 0 && angles == 0;
        if at_top {
            if text == ";" || text == "{" || text == "}" || text == "," || text == ")"
                || text == "]" || text == "else" || text == "=>"
                || (token.kind == lexer::OPERATOR && is_assignment_operator(text)) {
                    break;
            }
            if token.kind == lexer::OPERATOR && (text == "&&" || text == "||") {
                if chain.op_count >= chain.ops.len {
                    return empty_bool_chain();
                }
                chain.ops[chain.op_count] = i;
                chain.op_count += 1;
                i += 1;
                continue;
            }
        }
        if token.kind == lexer::PUNCTUATION {
            if text == "(" {
                parens += 1;
            } else if text == ")" && parens > 0 {
                parens -= 1;
            } else if text == "[" {
                squares += 1;
            } else if text == "]" && squares > 0 {
                squares -= 1;
            } else if text == "{" {
                return empty_bool_chain();
            } else if text == "}" && braces > 0 {
                braces -= 1;
            }
        } else if marks[i] && text == "<" {
            angles += 1;
        } else if marks[i] && (text == ">" || text == ">>") && angles > 0 {
            angles -= if text == ">>" {
                2
            } else {
                1
            };
        }
        i += 1;
    }
    if chain.op_count == 0 {
        return empty_bool_chain();
    }
    chain.end = i;
    chain.valid = true;
    return chain;
}

fn bool_measure_init(square_depth: i64, previous_index: i64) -> BoolMeasure {
    var m = BoolMeasure {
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

fn bool_measure_add(m: BoolMeasure&, text: const u8[:]) {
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

fn bool_measure_space(m: BoolMeasure&) {
    if m.started {
        m.pending_space = true;
    }
}

fn bool_measure_punct(
    m: BoolMeasure&,
    tokens: lexer::Token[:],
    i: i64,
    marks: bool[:],
    compact_empty: bool
) -> bool {
    let text = tokens[i].text;
    if text == "{" && tokens[i].kind == lexer::PUNCTUATION {
        bool_measure_space(m);
        bool_measure_add(m, text);
        bool_measure_space(m);
        return true;
    }
    if text == "}" && tokens[i].kind == lexer::PUNCTUATION {
        if !(compact_empty && m.previous_index >= 0 && tokens[m.previous_index].text == "{") {
            bool_measure_space(m);
        }
        bool_measure_add(m, text);
        return true;
    }
    if text == "(" || text == "[" {
        if needs_space(tokens, m.previous_index, i, marks) {
            bool_measure_space(m);
        }
        bool_measure_add(m, text);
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
        bool_measure_add(m, text);
        if m.delim_count > 0 && opening_delimiter(text[0]) == m.delims[m.delim_count - 1] {
            m.delim_count -= 1;
        }
        if text == "]" && m.square_depth > 0 {
            m.square_depth -= 1;
        }
        return true;
    }
    if text == ";" || text == "," {
        bool_measure_add(m, text);
        bool_measure_space(m);
        return true;
    }
    if text == ":" {
        bool_measure_add(m, text);
        if m.delim_count == 0 || m.delims[m.delim_count - 1] != '[' {
            bool_measure_space(m);
        }
        return true;
    }
    if text == "." || text == "::" {
        bool_measure_add(m, text);
        return true;
    }
    return false;
}

fn bool_measure_token(
    m: BoolMeasure&,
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
        bool_measure_space(m);
    }
    if bool_measure_punct(m, tokens, i, marks, compact_empty) {
        m.previous_index = i;
        return;
    }
    if marks[i] {
        if needs_space(tokens, m.previous_index, i, marks) {
            bool_measure_space(m);
        }
        bool_measure_add(m, token.text);
        m.previous_index = i;
        return;
    }
    if token.kind == lexer::OPERATOR {
        if token.text == "?" || token.text == "++" || token.text == "--"
            || (token.text == "&" && is_type_reference(tokens, i))
            || is_array_bound(tokens, i, m.square_depth) {
                bool_measure_add(m, token.text);
        } else if token.text == "!" || token.text == "~" || is_unary(tokens, i) {
            if needs_space(tokens, m.previous_index, i, marks) {
                bool_measure_space(m);
            }
            bool_measure_add(m, token.text);
        } else {
            bool_measure_space(m);
            bool_measure_add(m, token.text);
            bool_measure_space(m);
        }
        m.previous_index = i;
        return;
    }
    if needs_space(tokens, m.previous_index, i, marks) {
        bool_measure_space(m);
    }
    bool_measure_add(m, token.text);
    m.previous_index = i;
}

fn bool_prefix_width(w: Writer&, tokens: lexer::Token[:], start: i64, marks: bool[:]) -> i64 {
    if w.line_start {
        return indent_level(w.nesting, tokens[start].text[0], w.extra_indent) * w.indent_width;
    }
    var i = w.output.len - 1;
    while i >= 0 && w.output[i] != '\n' {
        i -= 1;
    }
    let width = w.output.len - 1 - i;
    let gap = if w.pending_space
        || (w.previous_index >= 0
        && (requires_token_gap(tokens, w.previous_index, start)
        || needs_space(tokens, w.previous_index, start, marks))) {
            1
    } else {
        0
    };
    return width + gap;
}

fn bool_suffix_width(
    w: Writer&,
    tokens: lexer::Token[:],
    chain_end: i64,
    last_token: i64,
    marks: bool[:]
) -> i64 {
    var m = bool_measure_init(w.square_depth, last_token);
    m.started = true;
    var i = chain_end;
    var paren_depth: i64 = 0;
    var square_depth: i64 = 0;
    let top = w.nesting.count - 1;
    let in_layout = top >= 0 && w.nesting.delimiters[top] == '{'
        && w.block_contexts[top] == BLOCK_LAYOUT;
    while i < tokens.len {
        let token = tokens[i];
        if token.kind == lexer::NEWLINE || token.kind == lexer::COMMENT {
            break;
        }
        if paren_depth == 0 && square_depth == 0 {
            if token.text == "}" {
                break;
            }
            if token.text == "{" {
                bool_measure_token(m, tokens, i, marks, w.compact_empty_blocks);
                if w.preserve_single_item_blocks {
                    let close = inline_block_end(tokens, i, w.compact_empty_blocks);
                    if close > i + 1 {
                        let inner_start = i + 1;
                        let inner_end = close + 1;
                        for j in inner_start..inner_end {
                            bool_measure_token(m, tokens, j, marks, w.compact_empty_blocks);
                        }
                    }
                }
                break;
            }
            if token.text == ";" || (in_layout && token.text == ",") {
                bool_measure_token(m, tokens, i, marks, w.compact_empty_blocks);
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
        bool_measure_token(m, tokens, i, marks, w.compact_empty_blocks);
        i += 1;
    }
    return m.length;
}

fn boolean_chain_overflows(
    w: Writer&,
    tokens: lexer::Token[:],
    start: i64,
    chain: BoolChain,
    marks: bool[:]
) -> bool {
    let prefix = bool_prefix_width(w, tokens, start, marks);
    var body = bool_measure_init(w.square_depth, w.previous_index);
    for i in start..chain.end {
        bool_measure_token(body, tokens, i, marks, w.compact_empty_blocks);
    }
    let last_sig = previous_significant(tokens, chain.end);
    let suffix = bool_suffix_width(w, tokens, chain.end, last_sig, marks);
    return prefix + body.length + suffix > w.max_line_length;
}
