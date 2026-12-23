// Goose source formatter.
namespace formatter;

import formatter_booleans;
import formatter_braces;
import formatter_imports;
import formatter_lists;
import formatter_rules;
import formatter_structs;
import lexer;

struct FormatConfig {
    indent_width: i64,
    final_newline: bool,
    compact_empty_blocks: bool = false,
    preserve_single_item_blocks: bool = false,
    inline_struct_literals: bool = false,
    consistent_branch_braces: bool = false,
    consistent_if_branch_layout: bool = false,
    match_arm_blank_lines: i64 = 0,
    max_line_length: i64 = 120,
    break_boolean_operators: i32 = BOOL_BREAK_PRESERVE,
    bin_pack_parameters: i32 = PACK_BIN_PACK,
    bin_pack_parameters_max: i64 = 4,
    bin_pack_arguments: i32 = PACK_BIN_PACK,
    bin_pack_arguments_max: i64 = 4,
}

struct RangeSpan {
    start: i64,
    end: i64,
    enclosing_stop: i64,
}

struct Writer {
    line_indent: i64,
    nesting: Indentation,
    indent_width: i64,
    max_line_length: i64,
    compact_empty_blocks: bool,
    preserve_single_item_blocks: bool,
    inline_struct_literals: bool,
    inline_struct_depth: i64,
    consistent_if_branch_layout: bool,
    match_arm_blank_lines: i64,
    break_boolean_operators: i32,
    bin_pack_parameters: i32,
    bin_pack_parameters_max: i64,
    bin_pack_arguments: i32,
    bin_pack_arguments_max: i64,
    previous_index: i64,
    source_newlines: i64,
    square_depth: i64,
    generic_end: i64,
    generic_delimiter_count: i64,
    loop_binding_comma: i64,
    block_contexts: i32[256],
    block_is_match: bool[256],
    match_arm_seen_arrow: bool[256],
    match_arm_pending_gap: bool[256],
    line_start: bool,
    pending_space: bool,
    extra_indent: bool,
    continued_line: bool,
    force_flat: bool,
    output: u8[>..],
}

fn writer(config: FormatConfig) -> Writer {
    return Writer {
        line_indent: 0,
        nesting: Indentation {},
        indent_width: config.indent_width,
        max_line_length: config.max_line_length,
        compact_empty_blocks: config.compact_empty_blocks,
        preserve_single_item_blocks: config.preserve_single_item_blocks,
        inline_struct_literals: config.inline_struct_literals,
        inline_struct_depth: 0,
        consistent_if_branch_layout: config.consistent_if_branch_layout,
        match_arm_blank_lines: config.match_arm_blank_lines,
        break_boolean_operators: config.break_boolean_operators,
        bin_pack_parameters: config.bin_pack_parameters,
        bin_pack_parameters_max: config.bin_pack_parameters_max,
        bin_pack_arguments: config.bin_pack_arguments,
        bin_pack_arguments_max: config.bin_pack_arguments_max,
        previous_index: -1,
        source_newlines: 0,
        square_depth: 0,
        generic_end: -1,
        generic_delimiter_count: 0,
        loop_binding_comma: -1,
        block_contexts: [0; 256],
        block_is_match: [false; 256],
        match_arm_seen_arrow: [false; 256],
        match_arm_pending_gap: [false; 256],
        line_start: true,
        pending_space: false,
        extra_indent: false,
        continued_line: false,
        force_flat: false,
        output: [],
    };
}

fn spaces(w: Writer&, count: i64) {
    for _ in count {
        w.output.push(' ');
    }
}

fn ensure_indent(w: Writer&, first: u8) {
    if !w.line_start {
        return;
    }
    w.line_indent = indent_level(w.nesting, first, w.extra_indent);
    w.continued_line = w.extra_indent;
    spaces(w, w.line_indent * w.indent_width);
    w.line_start = false;
    w.extra_indent = false;
}

fn write_raw(w: Writer&, text: const u8[:]) {
    if text.len == 0 {
        return;
    }
    if w.pending_space && !w.line_start && text[0] != '\n' && text[0] != '\r' {
        w.output.push(' ');
    }
    w.pending_space = false;
    if text[0] != '\n' && text[0] != '\r' {
        ensure_indent(w, text[0]);
    }
    w.output.append(text);
    let last = text[text.len - 1];
    w.line_start = last == '\n' || last == '\r';
}

fn write_char(w: Writer&, byte: u8) {
    var one: u8[1] = [byte];
    write_raw(w, one);
}

fn space(w: Writer&) {
    if !w.line_start {
        w.pending_space = true;
    }
}

fn newline(w: Writer&) {
    w.pending_space = false;
    w.extra_indent = false;
    if w.output.len > 0 && w.output[w.output.len - 1] != '\n' {
        w.output.push('\n');
    }
    w.line_start = true;
}

fn blank_line(w: Writer&) {
    if w.output.len == 0 {
        return;
    }
    newline(w);
    if w.output[w.output.len - 1] == '\n'
        && (w.output.len < 2 || w.output[w.output.len - 2] != '\n') {
        w.output.push('\n');
    }
    w.line_start = true;
}

fn push_delimiter(w: Writer&, delimiter: u8, context: i32, is_match: bool = false) {
    if w.nesting.count < w.block_contexts.len {
        w.block_contexts[w.nesting.count] = context;
        w.block_is_match[w.nesting.count] = is_match;
        w.match_arm_seen_arrow[w.nesting.count] = false;
        w.match_arm_pending_gap[w.nesting.count] = false;
        let closing = closing_block_indent(w.nesting, context, w.line_indent, w.continued_line);
        advance_indentation(w.nesting, delimiter, w.line_indent, closing);
    }
}

fn in_match_body(w: Writer&) -> bool {
    return w.nesting.count > 0 && w.nesting.delimiters[w.nesting.count - 1] == '{'
        && w.block_is_match[w.nesting.count - 1];
}

fn flush_match_arm_gap(w: Writer&, is_closing_brace: bool) {
    if !in_match_body(w) || !w.line_start {
        return;
    }
    let top = w.nesting.count - 1;
    if !w.match_arm_pending_gap[top] {
        return;
    }
    w.match_arm_pending_gap[top] = false;
    if !is_closing_brace && w.match_arm_blank_lines > 0 && w.output.len > 0 {
        newline(w);
        for _ in w.match_arm_blank_lines {
            w.output.push('\n');
        }
        w.line_start = true;
    }
}

fn is_binary_operator(text: const u8[:]) -> bool {
    return text == "=" || text == ".=" || text == "+" || text == "-" || text == "&"
        || text == ".==" || text == ".!="
        || text == "*" || text == "/" || text == "%" || text == "=="
        || text == "!=" || text == "<" || text == ">" || text == "<="
        || text == ">=" || text == "&&" || text == "||" || text == "|"
        || text == "^" || text == "<<" || text == ">>" || text == "+="
        || text == "-=" || text == "*=" || text == "/=" || text == "%="
        || text == "&=" || text == "|=" || text == "^=" || text == "<<="
        || text == ">>=" || text == "->" || text == "=>";
}

fn is_unary(tokens: lexer::Token[:], index: i64) -> bool {
    return is_unary_context(tokens, index);
}

fn continuation_operator(tokens: lexer::Token[:], index: i64, generic: bool[:], squares: i64) -> bool {
    return index >= 0 && !generic[index] && is_binary_operator(tokens[index].text)
        && !is_unary(tokens, index) && !is_array_bound(tokens, index, squares)
        && !(tokens[index].text == "&" && is_type_reference(tokens, index));
}

fn member_continuation(tokens: lexer::Token[:], index: i64) -> bool {
    if index < 0 || tokens[index].kind != lexer::PUNCTUATION || tokens[index].text != "." {
        return false;
    }
    let before = previous_significant(tokens, index);
    if before < 0 {
        return false;
    }
    let prev = tokens[before];
    return prev.text == ")" || prev.text == "]" || prev.text == "}"
        || prev.kind == lexer::NUMBER || prev.kind == lexer::STRING
        || prev.kind == lexer::CHARACTER
        || (prev.kind == lexer::IDENT && prev.text != "import");
}

fn operator_continuation(tokens: lexer::Token[:], first: i64, generic: bool[:], squares: i64) -> bool {
    if first >= tokens.len || tokens[first].kind == lexer::NEWLINE {
        return false;
    }
    let previous = previous_significant(tokens, first);
    return continuation_operator(tokens, first, generic, squares)
        || continuation_operator(tokens, previous, generic, squares)
        || member_continuation(tokens, first)
        || member_continuation(tokens, previous);
}

fn function_declaration_breaks(tokens: lexer::Token[:]) -> bool[>..] {
    return function_declaration_breaks_all(tokens);
}

fn in_generic_arguments(w: Writer&, index: i64) -> bool {
    return index < w.generic_end && w.nesting.count == w.generic_delimiter_count;
}

fn in_inline_block(w: Writer&) -> bool {
    return w.nesting.count > 0
        && (w.block_contexts[w.nesting.count - 1] == BLOCK_INLINE
            || w.block_contexts[w.nesting.count - 1] == BLOCK_INLINE_STRUCT);
}

fn continues_after_brace(text: const u8[:]) -> bool {
    return text == "else" || text == ";" || text == "," || text == ")" || text == "]"
        || text == "." || text == "::" || is_binary_operator(text);
}

recursive fn inline_block_end(tokens: lexer::Token[:], open: i64, compact_empty: bool) -> i64 {
    let line = tokens[open].line;
    let first = next_significant(tokens, open + 1);
    var i = first;
    var squares: i64 = 0;
    while i < tokens.len && tokens[i].end_line == line {
        let text = tokens[i].text;
        if text == "}" {
            if i == first && (!compact_empty || i != open + 1) {
                return -1;
            }
            return i;
        }
        if text == "{" {
            let close = inline_block_end(tokens, i, compact_empty);
            if close < 0 || (close > i + 1 && block_context(tokens, i) != BLOCK_STATEMENT) {
                return -1;
            }
            i = close;
            let next = next_significant(tokens, i + 1);
            if next >= tokens.len || (tokens[next].text != "}" && !continues_after_brace(tokens[next].text)) {
                return -1;
            }
        } else if text == "[" {
            squares += 1;
        } else if text == "]" {
            squares -= 1;
        } else if text == ";" && squares == 0 {
            let next = next_significant(tokens, i + 1);
            if next >= tokens.len || tokens[next].text != "}" {
                return -1;
            }
        }
        i = next_significant(tokens, i + 1);
    }
    return -1;
}

fn write_source_newline(w: Writer&, tokens: lexer::Token[:], i: i64, generic: bool[:]) {
    let token = tokens[i];
    if token.kind == lexer::NEWLINE {
        w.source_newlines += 1;
        if !w.line_start {
            let next = next_significant(tokens, i + 1);
            if next >= tokens.len || tokens[next].text != "else" {
                newline(w);
            }
        } else if w.source_newlines >= 2 {
            if !(w.match_arm_blank_lines >= 0 && in_match_body(w)) {
                blank_line(w);
            }
        }
        w.extra_indent = operator_continuation(tokens, i + 1, generic, w.square_depth);
    }
}

fn if_chain_has_multiline_branch(
    tokens: lexer::Token[:],
    open_index: i64,
    compact_empty: bool
) -> bool {
    var cur = if_chain_first_brace(tokens, open_index);
    if cur < 0 {
        return false;
    }
    while cur >= 0 {
        let close = matching_brace_forward(tokens, cur);
        if close < 0 {
            return false;
        }
        var first_non_nl = cur + 1;
        while first_non_nl < close && tokens[first_non_nl].kind == lexer::NEWLINE {
            first_non_nl += 1;
        }
        let is_compact_empty = compact_empty && first_non_nl == close;
        let is_inline = is_compact_empty || inline_block_end(tokens, cur, compact_empty) == close;
        if !is_inline {
            return true;
        }
        cur = if_chain_next_brace(tokens, close);
    }
    return false;
}

fn write_brace(w: Writer&, tokens: lexer::Token[:], i: i64, marks: bool[:]) -> bool {
    let token = tokens[i];
    if token.text == "{" && token.kind == lexer::PUNCTUATION {
        if !w.line_start {
            space(w);
        }
        write_char(w, '{');
        var context = block_context(tokens, i);
        let match_block = is_match_block(tokens, i);
        if inline_struct_literal_fits(w, tokens, i, marks) {
            context = BLOCK_INLINE_STRUCT;
            w.inline_struct_depth += 1;
        } else if w.preserve_single_item_blocks && context == BLOCK_STATEMENT
            && inline_block_end(tokens, i, w.compact_empty_blocks) > i + 1
            && !(w.consistent_if_branch_layout
                && if_chain_has_multiline_branch(tokens, i, w.compact_empty_blocks)) {
            context = BLOCK_INLINE;
        }
        push_delimiter(w, '{', context, match_block);
        if context == BLOCK_INLINE || context == BLOCK_INLINE_STRUCT {
            space(w);
        } else {
            newline(w);
        }
        return true;
    }

    if token.text == "}" && token.kind == lexer::PUNCTUATION {
        let closing_inline_struct = w.nesting.count > 0
            && w.block_contexts[w.nesting.count - 1] == BLOCK_INLINE_STRUCT;
        let previous = w.previous_index;
        if w.compact_empty_blocks && previous >= 0
            && tokens[previous].kind == lexer::PUNCTUATION && tokens[previous].text == "{" {
            while w.output.len > 0 && w.output[w.output.len - 1] == '\n' {
                w.output.pop();
            }
            w.line_start = false;
        } else if in_inline_block(w) {
            space(w);
        } else if !w.line_start {
            newline(w);
        }
        write_char(w, '}');
        advance_indentation(w.nesting, '}', w.line_indent);
        if closing_inline_struct && w.inline_struct_depth > 0 {
            w.inline_struct_depth -= 1;
        }
        let next = next_significant(tokens, i + 1);
        if in_match_body(w) {
            let parent = w.nesting.count - 1;
            if w.match_arm_seen_arrow[parent] && (next >= tokens.len || tokens[next].text != ",") {
                w.match_arm_seen_arrow[parent] = false;
                if w.match_arm_blank_lines > 0 {
                    w.match_arm_pending_gap[parent] = true;
                }
            }
        }
        let closes_inline_parent = next < tokens.len && tokens[next].text == "}" && in_inline_block(w);
        if !has_trailing_comment(tokens, i) && (next >= tokens.len
            || (!continues_after_brace(tokens[next].text) && !closes_inline_parent)) {
            newline(w);
        }
        return true;
    }
    return false;
}

fn write_delimiter(w: Writer&, tokens: lexer::Token[:], i: i64, marks: bool[:]) -> bool {
    let token = tokens[i];
    if token.text == "(" || token.text == "[" {
        if needs_space(tokens, w.previous_index, i, marks) {
            space(w);
        }
        write_raw(w, token.text);
        if token.text == "[" {
            w.square_depth += 1;
            push_delimiter(w, '[', 0);
        } else {
            push_delimiter(w, '(', 0);
        }
        return true;
    }

    if token.text == ")" || token.text == "]" {
        write_raw(w, token.text);
        advance_indentation(w.nesting, token.text[0], w.line_indent);
        if token.text == "]" && w.square_depth > 0 {
            w.square_depth -= 1;
        }
        return true;
    }
    return false;
}

fn write_separator(w: Writer&, tokens: lexer::Token[:], i: i64) -> bool {
    let token = tokens[i];
    if token.text == ";" {
        write_char(w, ';');
        if in_inline_block(w) || (w.nesting.count > 0 && w.nesting.delimiters[w.nesting.count - 1] == '[') {
            space(w);
        } else if !has_trailing_comment(tokens, i) {
            newline(w);
        }
        return true;
    }

    if token.text == "," {
        write_char(w, ',');
        let top = w.nesting.count - 1;
        let in_layout_block = top >= 0 && w.nesting.delimiters[top] == '{'
            && w.block_contexts[top] == BLOCK_LAYOUT;
        let is_match_pattern_comma = in_layout_block && w.block_is_match[top]
            && !w.match_arm_seen_arrow[top];
        if in_layout_block && !is_match_pattern_comma && !in_generic_arguments(w, i)
            && i != w.loop_binding_comma {
            if w.block_is_match[top] && w.match_arm_seen_arrow[top] {
                w.match_arm_seen_arrow[top] = false;
                if w.match_arm_blank_lines > 0 {
                    w.match_arm_pending_gap[top] = true;
                }
            }
            if !has_trailing_comment(tokens, i) {
                newline(w);
            }
        } else {
            space(w);
        }
        return true;
    }

    if token.text == ":" {
        write_char(w, ':');
        if w.nesting.count == 0 || w.nesting.delimiters[w.nesting.count - 1] != '[' {
            space(w);
        }
        return true;
    }

    if token.text == "." || token.text == "::" {
        if token.text == "." && w.previous_index >= 0 && tokens[w.previous_index].text == "import" {
            space(w);
        }
        write_raw(w, token.text);
        return true;
    }
    return false;
}

fn write_token(w: Writer&, tokens: lexer::Token[:], i: i64, marks: bool[:]) {
    let token = tokens[i];
    flush_match_arm_gap(w, token.kind == lexer::PUNCTUATION && token.text == "}");
    if token.kind == lexer::COMMENT {
        if !w.line_start {
            space(w);
        }
        write_raw(w, token.text);
        if token.text.starts_with("//") {
            newline(w);
        }
        return;
    }
    if token.text == "for" {
        w.loop_binding_comma = find_loop_binding_comma(tokens, i, marks);
    }
    if !w.line_start && w.previous_index >= 0 && requires_token_gap(tokens, w.previous_index, i) {
        space(w);
    }
    if write_brace(w, tokens, i, marks) || write_delimiter(w, tokens, i, marks)
        || write_separator(w, tokens, i) {
        return;
    }
    if marks[i] {
        if token.text == "<" && i > w.generic_end {
            w.generic_end = generic_close(tokens, i);
            w.generic_delimiter_count = w.nesting.count;
        }
        if needs_space(tokens, w.previous_index, i, marks) {
            space(w);
        }
        write_raw(w, token.text);
        return;
    }

    if token.kind == lexer::OPERATOR {
        if token.text == "?" || token.text == "++" || token.text == "--" {
            write_raw(w, token.text);
        } else if token.text == "&" && is_type_reference(tokens, i) {
            write_raw(w, token.text);
        } else if is_array_bound(tokens, i, w.square_depth) {
            write_raw(w, token.text);
        } else if token.text == "!" || token.text == "~" || is_unary(tokens, i) {
            if needs_space(tokens, w.previous_index, i, marks) {
                space(w);
            }
            write_raw(w, token.text);
        } else {
            if token.text == "=>" && in_match_body(w) {
                w.match_arm_seen_arrow[w.nesting.count - 1] = true;
            }
            if !w.line_start {
                space(w);
            }
            write_raw(w, token.text);
            space(w);
        }
        return;
    }
    if needs_space(tokens, w.previous_index, i, marks) {
        space(w);
    }
    write_raw(w, token.text);
}

fn trim_operand_bounds(tokens: lexer::Token[:], start: i64, end: i64) -> i64, i64 {
    var first = start;
    while first < end && tokens[first].kind == lexer::NEWLINE {
        first += 1;
    }
    var last = end;
    while last > first && tokens[last - 1].kind == lexer::NEWLINE {
        last -= 1;
    }
    return first, last;
}

recursive fn try_format_boolean_chain(
    w: Writer&,
    tokens: lexer::Token[:],
    marks: bool[:],
    function_breaks: bool[:],
    stack: ListStack&,
    span: RangeSpan
) -> i64 {
    let start = span.start;
    if !can_start_boolean_chain(w, tokens, start) {
        return -1;
    }
    let chain = scan_boolean_chain(tokens, start, span.end, marks);
    if !chain.valid || !boolean_chain_overflows(w, tokens, start, chain, marks) {
        return -1;
    }
    var seg_start = start;
    for k in chain.op_count {
        let op_idx = chain.ops[k];
        let first, last = trim_operand_bounds(tokens, seg_start, op_idx);
        let op_stop = if w.break_boolean_operators == BOOL_BREAK_BEFORE {
            last - 1
        } else {
            op_idx
        };
        let seg_span = RangeSpan { start: first, end: last, enclosing_stop: op_stop };
        format_tokens_range(w, tokens, marks, function_breaks, stack, seg_span);
        if w.break_boolean_operators == BOOL_BREAK_BEFORE {
            newline(w);
            w.extra_indent = true;
            write_token(w, tokens, op_idx, marks);
            w.previous_index = op_idx;
        } else {
            write_token(w, tokens, op_idx, marks);
            w.previous_index = op_idx;
            newline(w);
            w.extra_indent = true;
        }
        seg_start = op_idx + 1;
    }
    let first, last = trim_operand_bounds(tokens, seg_start, chain.end);
    let tail_span = RangeSpan { start: first, end: last, enclosing_stop: span.enclosing_stop };
    format_tokens_range(w, tokens, marks, function_breaks, stack, tail_span);
    return chain.end;
}

recursive fn format_tokens_range(
    w: Writer&,
    tokens: lexer::Token[:],
    marks: bool[:],
    function_breaks: bool[:],
    stack: ListStack&,
    span: RangeSpan
) {
    var i = span.start;
    while i < span.end {
        if function_breaks[i] {
            blank_line(w);
        }
        if tokens[i].kind == lexer::NEWLINE {
            if !w.force_flat && w.inline_struct_depth == 0 {
                write_source_newline(w, tokens, i, marks);
            }
            i += 1;
            continue;
        }
        w.source_newlines = 0;
        if !w.force_flat && w.inline_struct_depth == 0 {
            let bool_span = RangeSpan { start: i, end: span.end, enclosing_stop: span.enclosing_stop };
            let bool_next = try_format_boolean_chain(w, tokens, marks, function_breaks, stack, bool_span);
            if bool_next >= 0 {
                i = bool_next;
                continue;
            }
            if tokens[i].kind == lexer::PUNCTUATION && tokens[i].text == "(" {
                let list_span = RangeSpan { start: i, end: span.end, enclosing_stop: span.enclosing_stop };
                let next_i = try_format_paren_list(w, tokens, marks, function_breaks, stack, list_span);
                if next_i >= 0 {
                    i = next_i;
                    continue;
                }
            }
        }
        write_token(w, tokens, i, marks);
        w.previous_index = i;
        i += 1;
    }
}

fn format_source(source: const u8[:], config: FormatConfig) -> u8[>..] {
    let import_source = format_imports(source);
    let braced_source: u8[>..] = if config.consistent_branch_braces {
        format_match_braces(import_source)
    } else {
        []
    };
    let active_source: const u8[:] = if config.consistent_branch_braces {
        braced_source
    } else {
        import_source
    };
    let tokens = lexer::lex(active_source);
    let marks = generic_angles(tokens);
    let function_breaks = function_declaration_breaks(tokens);
    var stack = ListStack {};
    var w = writer(config);
    let full = RangeSpan { start: 0, end: tokens.len, enclosing_stop: -1 };
    format_tokens_range(w, tokens, marks, function_breaks, stack, full);
    if config.final_newline && w.output.len > 0 && w.output[w.output.len - 1] != '\n' {
        w.output.push('\n');
    }
    return copy(w.output);
}
