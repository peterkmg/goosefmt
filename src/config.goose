// .goosefmt.toml loading and defaults.
namespace config;

import os;
import std;

let PACK_PRESERVE: i32 = 0;
let PACK_BIN_PACK: i32 = 1;
let PACK_ONE_PER_LINE: i32 = 2;
let PACK_ALWAYS_ONE_PER_LINE: i32 = 3;

let BOOL_BREAK_PRESERVE: i32 = 0;
let BOOL_BREAK_BEFORE: i32 = 1;
let BOOL_BREAK_AFTER: i32 = 2;

let MATCH_ARM_BLANK_LINES_PRESERVE: i64 = -1;

struct Options {
    indent_width: i64,
    max_line_length: i64,
    max_file_lines: i64,
    max_function_parameters: i64,
    max_function_returns: i64,
    max_function_lines: i64,
    final_newline: bool,
    compact_empty_blocks: bool = false,
    preserve_single_item_blocks: bool = false,
    inline_struct_literals: bool = false,
    consistent_branch_braces: bool = false,
    consistent_if_branch_layout: bool = false,
    match_arm_blank_lines: i64 = 0,
    break_boolean_operators: i32 = BOOL_BREAK_PRESERVE,
    bin_pack_parameters: i32 = PACK_BIN_PACK,
    bin_pack_parameters_max: i64 = 4,
    bin_pack_arguments: i32 = PACK_BIN_PACK,
    bin_pack_arguments_max: i64 = 4,
    lint_indentation: bool,
    lint_spacing: bool,
    lint_statement_lines: bool,
    lint_line_length: bool,
    lint_final_newline: bool,
    lint_naming: bool,
    lint_signatures: bool,
    lint_file_length: bool,
    lint_import_order: bool,
    lint_redundant_condition_parens: bool,
    lint_function_length: bool,
    lint_extern_const_slice: bool,
    lint_const_global_naming: bool,
    lint_reference_bind_push: bool,
    lint_split_compound_assert: bool,
    lint_bounded_control_flow: bool,
    lint_file_summary_only: bool,
    lint_consistent_branch_braces: bool = false,
    strict_safety: bool,
}

fn defaults() -> Options {
    return Options {
        indent_width: 4,
        max_line_length: 120,
        max_file_lines: 500,
        max_function_parameters: 6,
        max_function_returns: 3,
        max_function_lines: 70,
        final_newline: true,
        lint_indentation: true,
        lint_spacing: true,
        lint_statement_lines: true,
        lint_line_length: true,
        lint_final_newline: true,
        lint_naming: true,
        lint_signatures: true,
        lint_file_length: true,
        lint_import_order: true,
        lint_redundant_condition_parens: true,
        lint_function_length: true,
        lint_extern_const_slice: true,
        lint_const_global_naming: true,
        lint_reference_bind_push: true,
        lint_split_compound_assert: true,
        lint_bounded_control_flow: true,
        lint_file_summary_only: true,
        strict_safety: false,
    };
}

fn parse_pack_mode(raw: const u8[:]) -> i32, bool {
    var value = raw;
    if value.len >= 2
        && ((value[0] == '"' && value[value.len - 1] == '"')
            || (value[0] == '\'' && value[value.len - 1] == '\'')) {
        value = value[1..value.len - 1];
    }
    if value == "true" || value == "bin_pack" || value == "BinPack" {
        return PACK_BIN_PACK, true;
    }
    if value == "false" || value == "one_per_line" || value == "OnePerLine" {
        return PACK_ONE_PER_LINE, true;
    }
    if value == "always_one_per_line" || value == "AlwaysOnePerLine" {
        return PACK_ALWAYS_ONE_PER_LINE, true;
    }
    if value == "preserve" || value == "Preserve" {
        return PACK_PRESERVE, true;
    }
    return PACK_PRESERVE, false;
}

fn set_pack_mode(options: Options&, section: const u8[:], key: const u8[:], value: const u8[:]) -> const u8[:] {
    if section != "format" {
        return "unknown setting";
    }
    let mode, ok = parse_pack_mode(value);
    if !ok {
        return "expected bin_pack, one_per_line, always_one_per_line, preserve, true, or false";
    }
    if key == "bin_pack_parameters" {
        options.bin_pack_parameters = mode;
        return "";
    }
    if key == "bin_pack_arguments" {
        options.bin_pack_arguments = mode;
        return "";
    }
    return "unknown setting";
}

fn parse_boolean_break_mode(raw: const u8[:]) -> i32, bool {
    var value = raw;
    if value.len >= 2
        && ((value[0] == '"' && value[value.len - 1] == '"')
            || (value[0] == '\'' && value[value.len - 1] == '\'')) {
        value = value[1..value.len - 1];
    }
    if value == "false" || value == "preserve" || value == "Preserve" {
        return BOOL_BREAK_PRESERVE, true;
    }
    if value == "true" || value == "before" || value == "Before" {
        return BOOL_BREAK_BEFORE, true;
    }
    if value == "after" || value == "After" {
        return BOOL_BREAK_AFTER, true;
    }
    return BOOL_BREAK_PRESERVE, false;
}

fn set_boolean_break_mode(
    options: Options&,
    section: const u8[:],
    key: const u8[:],
    value: const u8[:]
) -> const u8[:] {
    if section != "format" || key != "break_boolean_operators" {
        return "unknown setting";
    }
    let mode, ok = parse_boolean_break_mode(value);
    if !ok {
        return "expected preserve, before, after, true, or false";
    }
    options.break_boolean_operators = mode;
    return "";
}

fn set_match_arm_blank_lines(
    options: Options&,
    section: const u8[:],
    key: const u8[:],
    raw: const u8[:]
) -> const u8[:] {
    if section != "format" || key != "match_arm_blank_lines" {
        return "unknown setting";
    }
    var value = raw;
    if value.len >= 2
        && ((value[0] == '"' && value[value.len - 1] == '"')
            || (value[0] == '\'' && value[value.len - 1] == '\'')) {
        value = value[1..value.len - 1];
    }
    if value == "preserve" || value == "Preserve" {
        options.match_arm_blank_lines = MATCH_ARM_BLANK_LINES_PRESERVE;
        return "";
    }
    let parsed, ok = parse_int(value);
    if !ok || parsed < 0 || parsed > 8 {
        return "expected preserve or an integer between 0 and 8";
    }
    options.match_arm_blank_lines = parsed;
    return "";
}

fn set_integer(options: Options&, section: const u8[:], key: const u8[:], value: const u8[:]) -> const u8[:] {
    if section == "format" && key == "match_arm_blank_lines" {
        return set_match_arm_blank_lines(options, section, key, value);
    }
    let parsed,
    ok = parse_int(value);
    if section == "format" && (key == "bin_pack_parameters_max" || key == "bin_pack_arguments_max") {
        if !ok || parsed < 0 {
            return "expected a non-negative integer";
        }
        if key == "bin_pack_parameters_max" {
            options.bin_pack_parameters_max = parsed;
            return "";
        }
        options.bin_pack_arguments_max = parsed;
        return "";
    }
    if !ok || parsed < 1 {
        return "expected a positive integer";
    }
    if section == "format" && key == "indent_width" {
        if parsed > 16 {
            return "format.indent_width must be at most 16";
        }
        options.indent_width = parsed;
        return "";
    }
    if section == "format" && key == "max_line_length" {
        options.max_line_length = parsed;
        return "";
    }
    if section == "lint" && key == "max_line_length" {
        options.max_line_length = parsed;
        return "";
    }
    if section == "lint" && key == "max_file_lines" {
        options.max_file_lines = parsed;
        return "";
    }
    if section == "lint" && key == "max_function_parameters" {
        options.max_function_parameters = parsed;
        return "";
    }
    if section == "lint" && key == "max_function_returns" {
        options.max_function_returns = parsed;
        return "";
    }
    if section == "lint" && key == "max_function_lines" {
        options.max_function_lines = parsed;
        return "";
    }
    return "unknown setting";
}

fn set_boolean(options: Options&, section: const u8[:], key: const u8[:], value: const u8[:]) -> const u8[:] {
    let enabled = value == "true";
    if !enabled && value != "false" {
        return "expected true or false";
    }
    if section == "format" && key == "final_newline" {
        options.final_newline = enabled;
        return "";
    }
    if section == "format" && key == "compact_empty_blocks" {
        options.compact_empty_blocks = enabled;
        return "";
    }
    if section == "format" && key == "preserve_single_item_blocks" {
        options.preserve_single_item_blocks = enabled;
        return "";
    }
    if section == "format" && key == "inline_struct_literals" {
        options.inline_struct_literals = enabled;
        return "";
    }
    if section == "format" && key == "consistent_branch_braces" {
        options.consistent_branch_braces = enabled;
        return "";
    }
    if section == "format" && key == "consistent_if_branch_layout" {
        options.consistent_if_branch_layout = enabled;
        return "";
    }
    if section == "format" && key == "break_boolean_operators" {
        return set_boolean_break_mode(options, section, key, value);
    }
    if section == "format" && (key == "bin_pack_parameters" || key == "bin_pack_arguments") {
        return set_pack_mode(options, section, key, value);
    }
    if section != "lint" {
        return "unknown setting";
    }
    if key == "indentation" {
        options.lint_indentation = enabled;
        return "";
    }
    if key == "spacing" {
        options.lint_spacing = enabled;
        return "";
    }
    if key == "one_statement_per_line" {
        options.lint_statement_lines = enabled;
        return "";
    }
    if key == "line_length" {
        options.lint_line_length = enabled;
        return "";
    }
    if key == "final_newline" {
        options.lint_final_newline = enabled;
        return "";
    }
    if key == "naming" {
        options.lint_naming = enabled;
        return "";
    }
    if key == "signature_size" {
        options.lint_signatures = enabled;
        return "";
    }
    if key == "file_length" {
        options.lint_file_length = enabled;
        return "";
    }
    return set_extended_boolean(options, key, enabled);
}

fn set_extended_boolean(options: Options&, key: const u8[:], enabled: bool) -> const u8[:] {
    if key == "import_order" {
        options.lint_import_order = enabled;
        return "";
    }
    if key == "redundant_condition_parens" {
        options.lint_redundant_condition_parens = enabled;
        return "";
    }
    if key == "function_length" {
        options.lint_function_length = enabled;
        return "";
    }
    if key == "extern_const_slice" {
        options.lint_extern_const_slice = enabled;
        return "";
    }
    if key == "const_global_naming" {
        options.lint_const_global_naming = enabled;
        return "";
    }
    if key == "reference_bind_push" {
        options.lint_reference_bind_push = enabled;
        return "";
    }
    if key == "split_compound_assert" {
        options.lint_split_compound_assert = enabled;
        return "";
    }
    if key == "bounded_control_flow" {
        options.lint_bounded_control_flow = enabled;
        return "";
    }
    if key == "strict_safety" {
        options.strict_safety = enabled;
        return "";
    }
    if key == "file_summary_only" {
        options.lint_file_summary_only = enabled;
        return "";
    }
    if key == "consistent_branch_braces" {
        options.lint_consistent_branch_braces = enabled;
        return "";
    }
    return "unknown setting";
}

fn load(path: const u8[:]) -> Options, const u8[:] {
    var options = defaults();
    if path.len == 0 || !file_exists(path) {
        return options,
        "";
    }

    var contents: u8[>..] = [];
    if !read_file(path, contents) {
        return options,
        "cannot read config file";
    }
    var section: const u8[:] = "";
    var line_number: i64 = 0;
    var start: i64 = 0;
    while start <= contents.len {
        var end = start;
        while end < contents.len && contents[end] != '\n' {
            end += 1;
        }
        line_number += 1;
        let line = trim(contents[start..end]);
        start = end + 1;
        if line.len == 0 || line[0] == '#' {
            continue;
        }
        if line == "[format]" {
            section = "format";
            continue;
        }
        if line == "[lint]" {
            section = "lint";
            continue;
        }

        let equals = find(line, "=");
        if equals < 0 {
            return options,
            "invalid config syntax: expected key = value";
        }
        let key = trim(line[0..equals]);
        let value = trim(line[equals + 1..]);
        var error: const u8[:] = "";
        if section == "format" && (key == "bin_pack_parameters" || key == "bin_pack_arguments") {
            error = set_pack_mode(options, section, key, value);
        } else if section == "format" && key == "break_boolean_operators" {
            error = set_boolean_break_mode(options, section, key, value);
        } else if section == "format" && key == "match_arm_blank_lines" {
            error = set_match_arm_blank_lines(options, section, key, value);
        } else if value == "true" || value == "false" {
            error = set_boolean(options, section, key, value);
        } else {
            error = set_integer(options, section, key, value);
        }
        if error.len > 0 {
            return options,
            "invalid or unknown config setting";
        }
    }
    return options,
    "";
}
