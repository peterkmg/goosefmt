// Consistent match-arm brace insertion pre-pass for Goose formatting.
namespace formatter;

import formatter_rules;
import lexer;

struct BraceEdit {
    offset: i64,
    is_open: bool,
}

struct ArmRange {
    body_start: i64,
    body_end: i64,
}

fn match_brace_open(tokens: lexer::Token[:], match_index: i64, marks: bool[:]) -> i64 {
    var parens: i64 = 0;
    var squares: i64 = 0;
    var angles: i64 = 0;
    var i = next_significant(tokens, match_index + 1);
    while i < tokens.len {
        let token = tokens[i];
        if token.kind == lexer::NEWLINE || token.kind == lexer::COMMENT {
            i += 1;
            continue;
        }
        let text = token.text;
        if parens == 0 && squares == 0 && angles == 0 {
            if text == "{" {
                return i;
            }
            if text == ";" || text == "}" {
                return -1;
            }
        }
        if text == "(" {
            parens += 1;
        } else if text == ")" && parens > 0 {
            parens -= 1;
        } else if text == "[" {
            squares += 1;
        } else if text == "]" && squares > 0 {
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
        i += 1;
    }
    return -1;
}

fn match_brace_close(tokens: lexer::Token[:], open: i64) -> i64 {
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

fn find_arm_end(tokens: lexer::Token[:], body_start: i64, close: i64, marks: bool[:]) -> i64 {
    var parens: i64 = 0;
    var squares: i64 = 0;
    var braces: i64 = 0;
    var angles: i64 = 0;
    for j in body_start..close {
        let token = tokens[j];
        let text = token.text;
        if parens == 0 && squares == 0 && braces == 0 && angles == 0
            && token.kind == lexer::PUNCTUATION && text == "," {
                return j;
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
                braces += 1;
            } else if text == "}" && braces > 0 {
                braces -= 1;
            }
        } else if marks[j] && text == "<" {
            angles += 1;
        } else if marks[j] && (text == ">" || text == ">>") && angles > 0 {
            angles -= if text == ">>" {
                2
            } else {
                1
            };
        }
    }
    return close;
}

fn collect_match_edits(
    tokens: lexer::Token[:],
    open: i64,
    close: i64,
    marks: bool[:],
    edits: BraceEdit[>..]&
) {
    var parens: i64 = 0;
    var squares: i64 = 0;
    var braces: i64 = 0;
    var angles: i64 = 0;
    var has_braced = false;
    var unbraced: ArmRange[>..] = [];
    let start = open + 1;

    for i in start..close {
        let token = tokens[i];
        let text = token.text;
        if parens == 0 && squares == 0 && braces == 0 && angles == 0
            && token.kind == lexer::OPERATOR && text == "=>" {
                let body = next_significant(tokens, i + 1);
                if body < close {
                    if tokens[body].kind == lexer::PUNCTUATION && tokens[body].text == "{" {
                        has_braced = true;
                    } else {
                        let arm_end = find_arm_end(tokens, body, close, marks);
                        let body_end = previous_significant(tokens, arm_end);
                        if body_end >= body {
                            unbraced.push(ArmRange {
                                body_start: body,
                                body_end: body_end,
                            });
                        }
                    }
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
                braces += 1;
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
    }

    if has_braced {
        for arm in unbraced {
            edits.push(BraceEdit {
                offset: tokens[arm.body_start].start,
                is_open: true,
            });
            edits.push(BraceEdit {
                offset: tokens[arm.body_end].end,
                is_open: false,
            });
        }
    }
}

fn sort_brace_edits(edits: BraceEdit[>..]&) {
    var i: i64 = 1;
    while i < edits.len {
        let key = edits[i];
        var j = i - 1;
        while j >= 0 && (edits[j].offset > key.offset
            || (edits[j].offset == key.offset && edits[j].is_open && !key.is_open)) {
                edits[j + 1] = edits[j];
                j -= 1;
        }
        edits[j + 1] = key;
        i += 1;
    }
}

fn format_match_braces(source: const u8[:]) -> u8[>..] {
    let tokens = lexer::lex(source);
    let marks = generic_angles(tokens);
    var edits: BraceEdit[>..] = [];
    for i in tokens.len {
        if tokens[i].kind != lexer::IDENT || tokens[i].text != "match" {
            continue;
        }
        let open = match_brace_open(tokens, i, marks);
        if open < 0 {
            continue;
        }
        let close = match_brace_close(tokens, open);
        if close > open {
            collect_match_edits(tokens, open, close, marks, edits);
        }
    }
    if edits.len == 0 {
        var unchanged: u8[>..] = [];
        unchanged.append(source);
        return unchanged;
    }
    sort_brace_edits(edits);
    var result: u8[>..] = [];
    var cursor: i64 = 0;
    for edit in edits {
        if edit.offset > cursor {
            result.append(source[cursor..edit.offset]);
            cursor = edit.offset;
        }
        if edit.is_open {
            result.append("{ ");
        } else {
            result.append(" }");
        }
    }
    if cursor < source.len {
        result.append(source[cursor..]);
    }
    return result;
}
