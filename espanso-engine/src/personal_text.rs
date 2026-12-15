// SPDX-License-Identifier: GPL-3.0-or-later
//! Text-level correction and exact user rules; no IO or stored text.
use crate::autocorrect::{correct_completed_token, position_after, Language, SentencePosition};

#[derive(Debug, Clone)]
pub struct Rule {
    pub trigger: String,
    pub replacement: String,
    pub case_sensitive: bool,
}

#[derive(Debug, Clone, Copy)]
pub struct Options {
    pub basic: bool,
    pub final_word_complete: bool,
}

fn language(word: &str) -> Option<Language> {
    let word = word.trim_end_matches(['.', ',', '!', '?']);
    if word.is_empty() {
        return None;
    }
    if word.chars().all(|c| c.is_ascii_alphabetic() || matches!(c, '\'' | '’')) {
        Some(Language::English)
    } else if word.chars().all(|c| matches!(c, 'а'..='я' | 'А'..='Я' | 'ё' | 'Ё')) {
        Some(Language::Russian)
    } else {
        None
    }
}

fn parts(token: &str) -> (&str, &str) {
    match token.char_indices().next_back() {
        Some((i, '.' | ',' | '!' | '?')) => (&token[..i], &token[i..]),
        _ => (token, ""),
    }
}

fn valid_rule_word(word: &str) -> bool {
    !word.is_empty()
        && word.chars().all(|c| c.is_alphanumeric() || matches!(c, '-' | '\'' | '’'))
}

fn valid_rule(rule: &Rule) -> bool {
    !rule.trigger.is_empty()
        && rule.trigger.len() <= 160
        && !rule.replacement.is_empty()
        && rule.replacement.len() <= 160
        && rule.trigger.split_whitespace().all(valid_rule_word)
        && rule.replacement.split_whitespace().all(valid_rule_word)
        && !rule.trigger.contains(['\n', '\r', '\t'])
        && !rule.replacement.contains(['\n', '\r', '\t'])
        && rule.trigger.trim() == rule.trigger
        && rule.replacement.trim() == rule.replacement
}

fn spans(text: &str) -> Vec<(usize, usize)> {
    let mut result = Vec::new();
    let mut start = None;
    for (i, ch) in text.char_indices() {
        if ch.is_whitespace() {
            if let Some(s) = start.take() {
                result.push((s, i));
            }
        } else if start.is_none() {
            start = Some(i);
        }
    }
    if let Some(s) = start {
        result.push((s, text.len()));
    }
    result
}

/// Applies longest whole-word/phrase user rules before built-in rules.
/// Preserves punctuation and all unedited whitespace. A final unfinished
/// token is never edited in automatic mode. Caller verifies field/context.
pub fn correct_text(text: &str, rules: &[Rule], options: Options) -> String {
    if text.len() > 16_384 || rules.len() > 200 {
        return text.to_owned();
    }
    let tokens = spans(text);
    let mut compiled: Vec<_> = rules.iter().filter(|r| valid_rule(r))
        .map(|r| (r, r.trigger.split_whitespace().collect::<Vec<_>>())).collect();
    // Stable sorting preserves user's order for equal-length rules.
    compiled.sort_by_key(|(_, words)| std::cmp::Reverse(words.len()));
    let mut output = String::with_capacity(text.len());
    let mut cursor = 0;
    let mut i = 0;
    let mut position = SentencePosition::Start;
    let mut previous: Option<String> = None;
    while i < tokens.len() {
        let (start, end) = tokens[i];
        output.push_str(&text[cursor..start]);
        let token = &text[start..end];
        let complete = |last: usize| {
            let (_, e) = tokens[last];
            e < text.len() || options.final_word_complete
                || !parts(&text[tokens[last].0..e]).1.is_empty()
        };
        let custom = compiled.iter().find_map(|(rule, words)| {
            let last = i.checked_add(words.len().checked_sub(1)?)?;
            if last >= tokens.len() || !complete(last) {
                return None;
            }
            for (offset, expected) in words.iter().enumerate() {
                let index = i + offset;
                let (s, e) = tokens[index];
                let actual = &text[s..e];
                let actual = if index == last { parts(actual).0 } else { actual };
                if !valid_rule_word(actual)
                    || (offset > 0 && text[tokens[index - 1].1..s].contains(['\n', '\r']))
                {
                    return None;
                }
                let equal = if rule.case_sensitive {
                    actual == *expected
                } else {
                    actual.to_lowercase() == expected.to_lowercase()
                };
                if !equal {
                    return None;
                }
            }
            Some((*rule, last))
        });
        let (rendered, last) = if let Some((rule, last)) = custom {
            let (s, e) = tokens[last];
            (format!("{}{}", rule.replacement, parts(&text[s..e]).1), last)
        } else {
            let rendered = if options.basic && complete(i) {
                language(token).and_then(|lang| {
                    correct_completed_token(token, lang, position, previous.as_deref())
                }).unwrap_or_else(|| token.to_owned())
            } else {
                token.to_owned()
            };
            (rendered, i)
        };
        // Sentence and subject context use the original token, not an
        // intermediate replacement. Never carry a subject across punctuation.
        let (s, e) = tokens[last];
        let last_token = &text[s..e];
        position = language(last_token).map_or(SentencePosition::Unknown,
            |lang| position_after(last_token, lang));
        previous = if language(last_token).is_some() && parts(last_token).1.is_empty() {
            Some(last_token.to_owned())
        } else {
            None
        };
        output.push_str(&rendered);
        cursor = e;
        i = last + 1;
    }
    output.push_str(&text[cursor..]);
    output
}

#[cfg(test)]
mod tests {
    use super::{correct_text, Options, Rule};
    fn run(text: &str, rules: &[Rule], final_word_complete: bool) -> String {
        correct_text(text, rules, Options { basic: true, final_word_complete })
    }
    fn rule(trigger: &str, replacement: &str) -> Rule {
        Rule { trigger: trigger.into(), replacement: replacement.into(), case_sensitive: false }
    }
    #[test]
    fn bilingual_and_whitespace() {
        assert_eq!(run("i couldnt. привет  как дела? ёж ", &[], false),
            "I couldn't. Привет  как дела? Ёж ");
    }
    #[test]
    fn incomplete_and_protected() {
        assert_eq!(run("ive", &[], false), "ive");
        assert_eq!(run("ive", &[], true), "I've");
        assert_eq!(run("i cant ", &[], false), "I can't ");
        assert_eq!(run("https://example.org foo_bar iPhone 3.14 ", &[], false),
            "https://example.org foo_bar iPhone 3.14 ");
    }
    #[test]
    fn exact_rules_and_longest_phrase() {
        let rules = [rule("acme", "ACME"), rule("acme group", "ACME Group"), rule("анна", "Анна")];
        assert_eq!(run("acme group, acme annabelle анна ", &rules, false),
            "ACME Group, ACME annabelle Анна ");
        assert_eq!(run("acme@example.com acme-group ", &rules, false), "acme@example.com acme-group ");
        assert_eq!(run("acme\ngroup ", &rules, false), "ACME\ngroup ");
    }
    #[test]
    fn user_priority_and_case_sensitive() {
        let mut r = rule("acme", "aCME");
        r.case_sensitive = true;
        assert_eq!(run("acme ACME ", &[r], false), "aCME ACME ");
        assert_eq!(run("ive ", &[rule("ive", "IVE")], false), "IVE ");
    }
}
