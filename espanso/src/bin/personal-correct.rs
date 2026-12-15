// SPDX-License-Identifier: GPL-3.0-or-later
//! One-shot local helper. JSON travels through stdin/stdout, never argv/logs.
use espanso_engine::personal_text::{correct_text, Options, Rule};
use serde::{Deserialize, Serialize};
use std::io::{self, Read, Write};

#[derive(Deserialize)]
struct Request {
    text: String,
    rules: Vec<WireRule>,
    basic: bool,
    final_word_complete: bool,
}

#[derive(Deserialize)]
struct WireRule {
    trigger: String,
    replacement: String,
    #[serde(default)]
    case_sensitive: bool,
}

#[derive(Serialize)]
struct Response {
    text: String,
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let mut input = Vec::new();
    io::stdin().take(262_145).read_to_end(&mut input)?;
    if input.len() > 262_144 {
        return Err("request too large".into());
    }
    let request: Request = serde_json::from_slice(&input)?;
    if request.text.len() > 16_384 || request.rules.len() > 200 {
        return Err("request outside limits".into());
    }
    let rules: Vec<_> = request.rules.into_iter().map(|r| Rule {
        trigger: r.trigger,
        replacement: r.replacement,
        case_sensitive: r.case_sensitive,
    }).collect();
    let result = correct_text(&request.text, &rules, Options {
        basic: request.basic,
        final_word_complete: request.final_word_complete,
    });
    serde_json::to_writer(io::stdout().lock(), &Response { text: result })?;
    io::stdout().flush()?;
    Ok(())
}

fn main() {
    if run().is_err() {
        // Never print the request, parse error context or user rules.
        std::process::exit(1);
    }
}
