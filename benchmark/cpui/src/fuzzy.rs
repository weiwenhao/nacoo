//! How well something typed answers for a name, as in short lists and among the emoji. All texts
//! here are folded.

/// How a query lies in a text.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Fit {
    Exact,
    Begins,
    /// Where a word begins.
    Word,
    Inside,
    /// Only its letters are there, in their order: the more of them side by side and at the start
    /// of words, the more points.
    Loose(i32),
}

impl Fit {
    pub fn of(query: &str, text: &str) -> Option<Fit> {
        if query.is_empty() || query == text {
            return Some(Fit::Exact);
        }
        match text.find(query) {
            Some(0) => Some(Fit::Begins),
            Some(at) if in_word(text, at) => Some(Fit::Inside),
            Some(_) => Some(Fit::Word),
            None => loose(query, text).map(Fit::Loose),
        }
    }

    /// Of two texts that fit alike, the shorter one comes first.
    pub fn score(self, text: &str) -> i32 {
        let length = || text.chars().count() as i32;
        match self {
            Fit::Exact => 100_000,
            Fit::Begins => 90_000 - length(),
            Fit::Word => 80_000 - length(),
            Fit::Inside => 70_000 - length(),
            Fit::Loose(points) => points,
        }
    }
}

/// Whether the letter before `at` belongs to the same word.
fn in_word(text: &str, at: usize) -> bool {
    text[..at].ends_with(char::is_alphanumeric)
}

/// Whether a word in `text` begins with `term`.
pub fn begins_word(term: &str, text: &str) -> bool {
    text.match_indices(term).any(|(at, _)| !in_word(text, at))
}

/// Whether the letters of `query` are in `text` in their order.
pub fn in_order(query: &str, text: &str) -> bool {
    let mut rest = text.chars();
    query.chars().all(|c| rest.any(|d| d == c))
}

fn loose(query: &str, text: &str) -> Option<i32> {
    let mut wanted = query.chars();
    let mut want = wanted.next()?;
    let (mut score, mut run) = (0, 0);
    let mut before = None;
    let mut last = None;
    for (i, c) in text.chars().enumerate() {
        if c == want {
            score += 1;
            if i > 0 && last == Some(i - 1) {
                run += 1;
                score += run * 3;
            } else {
                run = 0;
            }
            score += match before {
                None => 12,
                Some(b) if !char::is_alphanumeric(b) => 8,
                Some(_) => 0,
            };
            last = Some(i);
            match wanted.next() {
                Some(next) => want = next,
                None => return Some(score),
            }
        }
        before = Some(c);
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_name_is_worth_more_the_nearer_it_is() {
        let score = |text| Fit::of("pin", text).map(|fit| fit.score(text));
        assert_eq!(score("pin"), Some(100_000));
        assert_eq!(score("pin entry"), Some(89_991));
        assert_eq!(score("move up in pinned"), Some(79_983));
        assert_eq!(score("spin"), Some(69_996));
        // p at the start, i, then n beside it.
        assert_eq!(score("paste in place"), Some(13 + 1 + 8 + 4));
        assert_eq!(score("nip"), None);
    }

    #[test]
    fn words_begin_after_what_is_no_letter() {
        assert!(begins_word("heart", "red heart"));
        assert!(begins_word("eyes", "smile,eyes"));
        assert!(!begins_word("art", "red heart"));
    }
}
