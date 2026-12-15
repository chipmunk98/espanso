// SPDX-License-Identifier: GPL-3.0-or-later

//! Conservative, dependency-free correction rules. The caller must verify
//! that the token belongs to an editable natural-language field, that it is
//! complete, and that its context is current. No keyboard or text I/O here.

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Language {
    English,
    Russian,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum SentencePosition {
    Start,
    #[default]
    Unknown,
}

fn russian_letter(c: char) -> bool {
    matches!(c, 'а'..='я' | 'А'..='Я' | 'ё' | 'Ё')
}

fn natural_word(word: &str, language: Language) -> bool {
    if word.is_empty() {
        return false;
    }
    match language {
        Language::Russian => word.chars().all(russian_letter),
        Language::English => {
            let mut letters = 0;
            let mut apostrophe = false;
            for c in word.chars() {
                if c.is_ascii_alphabetic() {
                    letters += 1;
                } else if matches!(c, '\'' | '’') && letters > 0 && !apostrophe {
                    apostrophe = true;
                } else {
                    return false;
                }
            }
            letters > 0 && !word.ends_with(['\'', '’'])
        }
    }
}

fn uppercase_first(word: &str) -> String {
    let mut chars = word.chars();
    let Some(first) = chars.next() else {
        return String::new();
    };
    first.to_uppercase().chain(chars).collect()
}

fn subject_pronoun(previous: Option<&str>) -> bool {
    previous.is_some_and(|p| {
        ["i", "you", "he", "she", "it", "we", "they"]
            .iter()
            .any(|s| p.eq_ignore_ascii_case(s))
    })
}

/// A completed, isolated word with at most one trailing punctuation mark.
/// Returns None when unchanged or when the token is not clearly a word.
/// Mixed-case identifiers, acronyms, links, email addresses, numbers and
/// compounds are deliberately outside this first version.
pub fn correct_completed_token(
    token: &str,
    language: Language,
    position: SentencePosition,
    previous_token: Option<&str>,
) -> Option<String> {
    let (word, suffix) = match token.char_indices().next_back() {
        Some((index, '.' | ',' | '!' | '?')) => (&token[..index], &token[index..]),
        _ => (token, ""),
    };
    if !natural_word(word, language) {
        return None;
    }
    let lower = word.to_lowercase();
    // Preserve existing uppercase and mixed-case words. Initial capital is
    // allowed so "Ive" and "Couldnt" can be repaired without losing case.
    let initial_cap = uppercase_first(&lower);
    if word != lower && word != initial_cap {
        return None;
    }

    let replacement = if language == Language::English {
        match lower.as_str() {
            "i" => "I",
            "im" => "I'm",
            "ive" => "I've",
            "id've" => "I'd've",
            "i'm" => "I'm",
            "i've" => "I've",
            "i'd" => "I'd",
            "i'll" => "I'll",
            "i’m" => "I’m",
            "i’ve" => "I’ve",
            "i’d" => "I’d",
            "i’ll" => "I’ll",
            "couldnt" => "couldn't",
            "wouldnt" => "wouldn't",
            "shouldnt" => "shouldn't",
            "didnt" => "didn't",
            "doesnt" => "doesn't",
            "dont" => "don't",
            "isnt" => "isn't",
            "arent" => "aren't",
            "wasnt" => "wasn't",
            "werent" => "weren't",
            "havent" => "haven't",
            "hasnt" => "hasn't",
            "hadnt" => "hadn't",
            "mustnt" => "mustn't",
            "neednt" => "needn't",
            "youre" => "you're",
            "youve" => "you've",
            "youll" => "you'll",
            "theyre" => "they're",
            "theyve" => "they've",
            "theyll" => "they'll",
            "weve" => "we've",
            "we'll" => "we'll",
            "cant" if subject_pronoun(previous_token) => "can't",
            "wont" if subject_pronoun(previous_token) => "won't",
            _ => word,
        }
    } else {
        word
    };

    let mut result = if position == SentencePosition::Start || word == initial_cap {
        uppercase_first(replacement)
    } else {
        replacement.to_owned()
    };
    result.push_str(suffix);
    (result != token).then_some(result)
}

/// Conservative sentence-boundary hint from the previous completed token.
/// Unknown is the default: callers must never treat an unknown field/cursor
/// position as the start of a sentence. A confirmed empty field can use Start.
pub fn position_after(previous: &str, language: Language) -> SentencePosition {
    let Some((index, punctuation)) = previous.char_indices().next_back() else {
        return SentencePosition::Unknown;
    };
    let word = &previous[..index];
    if !natural_word(word, language) {
        return SentencePosition::Unknown;
    }
    if matches!(punctuation, '!' | '?') {
        return SentencePosition::Start;
    }
    if punctuation != '.' || word.chars().count() < 2 {
        return SentencePosition::Unknown;
    }
    // Skip acronyms, common titles/abbreviations and short Cyrillic
    // abbreviations. This is a hint, not a full linguistic parser.
    if word.chars().all(char::is_uppercase) {
        return SentencePosition::Unknown;
    }
    let lower = word.to_lowercase();
    let abbreviation = match language {
        Language::English => [
            "mr", "mrs", "ms", "dr", "prof", "sr", "jr", "st", "vs", "etc", "approx",
            "inc", "ltd", "co", "no", "fig", "vol", "jan", "feb", "mar", "apr", "jun",
            "jul", "aug", "sep", "sept", "oct", "nov", "dec", "am", "pm", "dept",
        ]
        .contains(&lower.as_str()),
        Language::Russian => word.chars().count() < 4
            || ["проф", "тов", "напр", "руб", "коп", "тыс", "млн", "млрд", "стр", "рис"]
                .contains(&lower.as_str()),
    };
    if abbreviation {
        SentencePosition::Unknown
    } else {
        SentencePosition::Start
    }
}

#[cfg(test)]
mod tests {
    use super::{correct_completed_token, position_after, Language, SentencePosition};
    use Language::{English, Russian};
    use SentencePosition::{Start, Unknown};

    #[test]
    fn english_pronouns_and_contractions() {
        for (input, expected) in [
            ("i", "I"), ("ive", "I've"), ("im", "I'm"), ("i’m", "I’m"),
            ("i'll", "I'll"), ("couldnt", "couldn't"), ("Couldnt", "Couldn't"),
            ("doesnt,", "doesn't,"), ("youre", "you're"), ("theyve", "they've"),
        ] {
            assert_eq!(correct_completed_token(input, English, Unknown, None).as_deref(), Some(expected), "{input}");
        }
    }

    #[test]
    fn contextual_negations() {
        assert_eq!(correct_completed_token("cant", English, Unknown, Some("i")).as_deref(), Some("can't"));
        assert_eq!(correct_completed_token("wont", English, Unknown, Some("They")).as_deref(), Some("won't"));
        for word in ["cant", "wont", "ill", "were", "its", "id", "well", "shell", "hell"] {
            assert_eq!(correct_completed_token(word, English, Unknown, None), None, "{word}");
        }
    }

    #[test]
    fn confirmed_sentence_start() {
        assert_eq!(correct_completed_token("hello", English, Start, None).as_deref(), Some("Hello"));
        assert_eq!(correct_completed_token("привет", Russian, Start, None).as_deref(), Some("Привет"));
        assert_eq!(correct_completed_token("ёж", Russian, Start, None).as_deref(), Some("Ёж"));
        assert_eq!(correct_completed_token("couldnt", English, Start, None).as_deref(), Some("Couldn't"));
        assert_eq!(correct_completed_token("привет", Russian, Unknown, None), None);
    }

    #[test]
    fn protected_tokens_and_case() {
        for token in ["IM", "API", "iPhone", "https://example.org", "a@b.com", "foo_bar",
                      "foo.bar", "3.14", "hello-world", "hello...", "имя123", "iпривет"] {
            assert_eq!(correct_completed_token(token, English, Start, None), None, "{token}");
            assert_eq!(correct_completed_token(token, Russian, Start, None), None, "{token}");
        }
    }

    #[test]
    fn punctuation_is_preserved() {
        assert_eq!(correct_completed_token("i!", English, Unknown, None).as_deref(), Some("I!"));
        assert_eq!(correct_completed_token("привет?", Russian, Start, None).as_deref(), Some("Привет?"));
        assert_eq!(correct_completed_token("can't", English, Unknown, None), None);
    }

    #[test]
    fn sentence_boundary_hints() {
        for token in ["hello.", "done!", "ready?", "finished."] {
            assert_eq!(position_after(token, English), Start, "{token}");
        }
        for token in ["Dr.", "Mr.", "e.g.", "etc.", "U.S.", "A.", "3.14.", "API.", "hello...", "hello", "example.org."] {
            assert_eq!(position_after(token, English), Unknown, "{token}");
        }
        assert_eq!(position_after("готово.", Russian), Start);
        assert_eq!(position_after("да?", Russian), Start);
        assert_eq!(position_after("ул.", Russian), Unknown);
        assert_eq!(position_after("руб.", Russian), Unknown);
    }
}
