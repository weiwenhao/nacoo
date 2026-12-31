//! The words, numbers and signs of a query.

use std::rc::Rc;

use super::money::{self, Money};
use super::units::{Kind, Unit};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Op {
    Add,
    Subtract,
    Multiply,
    Divide,
    Power,
    Factorial,
    Percent,
    Open,
    Close,
    And,
    Or,
    Not,
    Xor,
    Left,
    Right,
    Equal,
    NotEqual,
    Less,
    Greater,
    LessEqual,
    GreaterEqual,
}

impl Op {
    /// How it is written, and how firmly it holds what is on both sides of it.
    fn about(self) -> (&'static str, Option<u8>) {
        match self {
            Op::Add => ("+", Some(10)),
            Op::Subtract => ("-", Some(10)),
            Op::Multiply => ("*", Some(20)),
            Op::Divide => ("/", Some(20)),
            Op::Power => ("^", Some(30)),
            Op::Factorial => ("!", None),
            Op::Percent => ("%", None),
            Op::Open => ("(", None),
            Op::Close => (")", None),
            Op::And => ("&", Some(7)),
            Op::Or => ("|", Some(5)),
            Op::Not => ("~", None),
            Op::Xor => ("xor", Some(6)),
            Op::Left => ("<<", Some(8)),
            Op::Right => (">>", Some(8)),
            Op::Equal => ("==", Some(2)),
            Op::NotEqual => ("≠", Some(2)),
            Op::Less => ("<", Some(2)),
            Op::Greater => (">", Some(2)),
            Op::LessEqual => ("≤", Some(2)),
            Op::GreaterEqual => ("≥", Some(2)),
        }
    }

    pub fn text(self) -> &'static str {
        self.about().0
    }

    pub fn power(self) -> Option<u8> {
        self.about().1
    }
}

#[derive(Clone, Debug, PartialEq)]
pub enum Token {
    Number(f64),
    /// Written short (`10k`, `1e5`, `2 million`), which answers even alone.
    Short(f64),
    /// `0xff`, `0b1010` or `0o777`, and its base.
    Literal(u64, u32),
    Word(Rc<str>),
    Op(Op),
    Arrow,
    Comma,
}

impl Token {
    pub fn word(text: &str) -> Token {
        Token::Word(text.into())
    }

    pub fn as_word(&self) -> Option<&str> {
        match self {
            Token::Word(word) => Some(word),
            _ => None,
        }
    }

    pub fn is(&self, word: &str) -> bool {
        self.as_word() == Some(word)
    }

    pub fn is_any(&self, words: &[&str]) -> bool {
        self.as_word().is_some_and(|word| words.contains(&word))
    }

    pub fn number(&self) -> Option<f64> {
        match *self {
            Token::Number(n) | Token::Short(n) => Some(n),
            _ => None,
        }
    }

    /// `to`, `in`, `as` or an arrow, before what to convert to.
    pub fn converts(&self) -> bool {
        *self == Token::Arrow || self.is_any(&["to", "in", "as"])
    }

    /// Whether it can end what an operator follows.
    fn ends_operand(&self) -> bool {
        match self {
            Token::Number(_) | Token::Short(_) | Token::Literal(..) => true,
            Token::Op(op) => matches!(op, Op::Close | Op::Factorial | Op::Percent),
            Token::Word(word) => !["to", "in", "of", "mod", "power", "and"].contains(&&**word),
            Token::Arrow | Token::Comma => false,
        }
    }

    /// One part of a pattern: words or signs (`%`, `/`, `^`) of which it may be any.
    fn fits(&self, part: &str) -> bool {
        let text = match self {
            Token::Op(op) => op.text(),
            Token::Word(word) => word,
            _ => return false,
        };
        part.split('|').any(|one| one == text)
    }
}

/// Whether any of them is one of `words`.
pub fn mentions(tokens: &[Token], words: &[&str]) -> bool {
    tokens.iter().any(|token| token.is_any(words))
}

/// What a query has where `pattern` has `_`, which stands for one token or more, up to the first
/// that fits the next part; `None` when the whole query is not like it.
pub fn operands<'t>(tokens: &'t [Token], pattern: &str) -> Option<Vec<&'t [Token]>> {
    let mut found = Vec::new();
    let mut rest = tokens;
    let mut parts = pattern.split(' ').peekable();
    while let Some(part) = parts.next() {
        let first = rest.first()?;
        if part != "_" {
            if !first.fits(part) {
                return None;
            }
            rest = &rest[1..];
            continue;
        }
        let end = match parts.peek() {
            Some(next) => 1 + rest[1..].iter().position(|token| token.fits(next))?,
            None => rest.len(),
        };
        found.push(&rest[..end]);
        rest = &rest[end..];
    }
    rest.is_empty().then_some(found)
}

/// `(a) op (b)`.
pub fn joined(a: &[Token], op: Op, b: &[Token]) -> Vec<Token> {
    let sign = |op| [Token::Op(op)];
    [&sign(Op::Open), a, &sign(Op::Close), &sign(op), &sign(Op::Open), b, &sign(Op::Close)].concat()
}

/// Reads a query; `None` when something in it is in no calculation.
pub fn tokens(text: &str) -> Option<Vec<Token>> {
    let chars: Vec<char> = text.chars().collect();
    let mut reader = Reader {
        chars: &chars,
        at: 0,
        depth: 0,
        call: None,
        out: Vec::with_capacity(chars.len() / 2 + 1),
    };
    while reader.at < chars.len() {
        if chars[reader.at].is_whitespace() {
            reader.at += 1;
        } else {
            reader.next()?;
        }
    }
    Some(reader.out)
}

/// Marks that go over or under the letter before.
fn mark(c: char) -> bool {
    matches!(c, '\u{300}'..='\u{36f}' | '\u{483}'..='\u{489}' | '\u{1ab0}'..='\u{1aff}'
        | '\u{1dc0}'..='\u{1dff}' | '\u{20d0}'..='\u{20ff}' | '\u{3099}'..='\u{309a}'
        | '\u{fe00}'..='\u{fe0f}' | '\u{fe20}'..='\u{fe2f}')
}

fn letter(c: char) -> bool {
    if c.is_ascii() { c.is_ascii_alphabetic() } else { c.is_alphabetic() || mark(c) }
}

fn digit(c: char) -> bool {
    c.is_ascii_digit()
}

/// `5'` and `3"`.
fn length_mark(c: char) -> Option<&'static str> {
    match c {
        '"' | '″' | '”' => Some("inch"),
        '\'' | '′' | '’' => Some("ft"),
        _ => None,
    }
}

struct Reader<'a> {
    chars: &'a [char],
    at: usize,
    /// How many brackets are open, and how many were when the outermost function's opened: in one a
    /// comma is between its arguments.
    depth: i32,
    call: Option<i32>,
    out: Vec<Token>,
}

impl Reader<'_> {
    /// A zero after the end.
    fn char(&self, at: usize) -> char {
        self.chars.get(at).copied().unwrap_or_default()
    }

    /// Where the run of those that are `like` ends.
    fn run(&self, from: usize, like: impl Fn(char) -> bool) -> usize {
        from + self.chars[from.min(self.chars.len())..].iter().take_while(|&&c| like(c)).count()
    }

    fn after_space(&self, from: usize) -> usize {
        self.run(from, char::is_whitespace)
    }

    fn text(&self, from: usize, to: usize) -> String {
        self.chars[from..to].iter().collect()
    }

    fn lower(&self, from: usize, to: usize) -> String {
        self.text(from, to).to_lowercase()
    }

    fn push(&mut self, token: Token, end: usize) {
        self.out.push(token);
        self.at = end;
    }

    fn next(&mut self) -> Option<()> {
        let (at, c) = (self.at, self.char(self.at));
        if let Some((value, base, end)) = self.literal(at) {
            self.push(Token::Literal(value, base), end);
            return Some(());
        }
        if digit(c)
            && let Some((value, end)) = self.fraction(at)
        {
            self.push(Token::Number(value), end);
            return Some(());
        }
        if digit(c) || c == '.' && digit(self.char(at + 1)) {
            return self.number();
        }
        if matches!(c, 'x' | 'X') && self.multiplies(at) {
            self.push(Token::Op(Op::Multiply), at + 1);
            return Some(());
        }
        if letter(c) || c == '°' {
            self.word();
            return Some(());
        }
        if let Some(code) = money::sign(c) {
            self.push(Token::word(code), at + 1);
            return Some(());
        }
        if let Some(name) = length_mark(c)
            && at > 0
            && digit(self.char(at - 1))
        {
            self.push(Token::word(name), at + 1);
            return Some(());
        }
        self.sign(c)
    }

    fn sign(&mut self, c: char) -> Option<()> {
        let at = self.at;
        let two = match (c, self.char(at + 1)) {
            ('*', '*') => Some(Token::Op(Op::Power)),
            ('<', '<') => Some(Token::Op(Op::Left)),
            ('>', '>') => Some(Token::Op(Op::Right)),
            ('=', '=') => Some(Token::Op(Op::Equal)),
            ('!', '=') => Some(Token::Op(Op::NotEqual)),
            ('<', '=') => Some(Token::Op(Op::LessEqual)),
            ('>', '=') => Some(Token::Op(Op::GreaterEqual)),
            ('-', '>') => Some(Token::Arrow),
            _ => None,
        };
        if let Some(token) = two {
            self.push(token, at + 2);
            return Some(());
        }
        let op = match c {
            '(' => {
                let called = self.out.last().and_then(Token::as_word).is_some_and(super::math::known);
                if self.call.is_none() && called {
                    self.call = Some(self.depth);
                }
                self.depth += 1;
                Op::Open
            }
            ')' => {
                self.depth -= 1;
                if self.call == Some(self.depth) {
                    self.call = None;
                }
                Op::Close
            }
            '%' if self.is_remainder(at) => {
                self.push(Token::word("mod"), at + 1);
                return Some(());
            }
            ',' | '→' => {
                self.push(if c == ',' { Token::Comma } else { Token::Arrow }, at + 1);
                return Some(());
            }
            // `2+2=`.
            '=' if at + 1 == self.chars.len() => {
                self.at += 1;
                return Some(());
            }
            '+' => Op::Add,
            '-' | '−' => Op::Subtract,
            '*' | '×' => Op::Multiply,
            '/' | '÷' => Op::Divide,
            '^' => Op::Power,
            '!' => Op::Factorial,
            '%' => Op::Percent,
            '&' => Op::And,
            '|' => Op::Or,
            '~' => Op::Not,
            '⊻' => Op::Xor,
            '<' => Op::Less,
            '>' => Op::Greater,
            '≤' => Op::LessEqual,
            '≥' => Op::GreaterEqual,
            '≠' => Op::NotEqual,
            _ => return None,
        };
        self.push(Token::Op(op), at + 1);
        Some(())
    }

    // --- numbers ---

    fn literal(&self, at: usize) -> Option<(u64, u32, usize)> {
        let base = match (self.char(at), self.char(at + 1)) {
            ('0', 'x' | 'X') => 16,
            ('0', 'b' | 'B') => 2,
            ('0', 'o' | 'O') => 8,
            _ => return None,
        };
        let end = self.run(at + 2, |c| c.is_ascii_hexdigit());
        Some((u64::from_str_radix(&self.text(at + 2, end), base).ok()?, base, end))
    }

    fn number(&mut self) -> Option<()> {
        let mut text = String::new();
        let mut at = self.at;
        loop {
            match self.char(at) {
                c if digit(c) => text.push(c),
                ',' if self.call.is_none() && digit(self.char(at + 1)) => {}
                '.' if !text.contains('.') => text.push('.'),
                _ => break,
            }
            at += 1;
        }
        // Only one that touches the digits: `2 e` is twice e.
        let mut short = false;
        if matches!(self.char(at), 'e' | 'E') {
            let digits = at + 1 + usize::from(matches!(self.char(at + 1), '+' | '-'));
            let end = self.run(digits, digit);
            if end > digits {
                text += &self.text(at, end);
                (at, short) = (end, true);
            }
        }
        let value: f64 = text.parse().ok()?;
        let scaled = if matches!(self.char(at), 'k' | 'K') && self.is_thousands(at) {
            Some((1e3, at + 1))
        } else {
            self.magnitude(at).or_else(|| self.money_magnitude(at))
        };
        let (scale, end) = scaled.unwrap_or((1.0, at));
        let value = value * scale;
        if !value.is_finite() {
            return None;
        }
        short |= scaled.is_some();
        self.push(if short { Token::Short(value) } else { Token::Number(value) }, end);
        Some(())
    }

    /// `1/2 cup` and `1 1/2 cups`; only before a unit, so that `5/2 - 1/2` still divides.
    fn fraction(&self, at: usize) -> Option<(f64, usize)> {
        let mut top = self.integer(at)?;
        let mut whole = 0.0;
        if self.char(top.1).is_whitespace() {
            whole = top.0;
            top = self.integer(self.after_space(top.1))?;
        }
        if self.char(top.1) != '/' {
            return None;
        }
        let (bottom, end) = self.integer(top.1 + 1)?;
        (bottom != 0.0 && self.names_unit(end)).then_some((whole + top.0 / bottom, end))
    }

    fn integer(&self, at: usize) -> Option<(f64, usize)> {
        let end = self.run(at, digit);
        if end == at || end - at > 15 || self.char(end) == '.' {
            return None;
        }
        Some((self.text(at, end).parse().ok()?, end))
    }

    fn names_unit(&self, at: usize) -> bool {
        if length_mark(self.char(at)).is_some() {
            return true;
        }
        let start = self.after_space(at);
        let letters = self.run(start, letter);
        if letters == start {
            return false;
        }
        let end = self.run(letters, |c| letter(c) || c.is_numeric());
        let name = self.text(start, end);
        Unit::known(&name) || Unit::known(&name.to_lowercase()) || self.compound(end, &name).is_some()
    }

    /// `13 million`. A billion has nine zeros, as in English.
    fn magnitude(&self, at: usize) -> Option<(f64, usize)> {
        let start = self.after_space(at);
        let end = self.run(start, letter);
        if !(7..=11).contains(&(end - start)) || self.char(end).is_numeric() {
            return None;
        }
        let scale = match &*self.lower(start, end) {
            "thousand" => 1e3,
            "million" => 1e6,
            "billion" => 1e9,
            "trillion" => 1e12,
            "quadrillion" => 1e15,
            _ => return None,
        };
        Some((scale, end))
    }

    /// `$5M`, `€2bn`: only after money, where `m` and `b` are not meters and bytes.
    fn money_magnitude(&self, at: usize) -> Option<(f64, usize)> {
        let end = self.run(at, letter);
        if !(1..=2).contains(&(end - at)) || self.char(end).is_numeric() {
            return None;
        }
        self.out.last().and_then(Token::as_word).and_then(Money::named)?;
        let scale = match &*self.text(at, end) {
            "m" | "M" => 1e6,
            "b" | "B" | "bn" => 1e9,
            "t" | "T" | "tn" => 1e12,
            _ => return None,
        };
        Some((scale, end))
    }

    /// Whether the `k` is for thousands and not kelvin or the head of a unit.
    fn is_thousands(&self, at: usize) -> bool {
        let next = at + 1;
        if next >= self.chars.len() {
            return true;
        }
        let rest = self.lower(next, self.chars.len());
        let to_temperature = ["to", "in", "->", "→"].iter().any(|to| {
            let target = rest.trim().strip_prefix(to).and_then(|target| Unit::named(target.trim()));
            target.is_some_and(|unit| unit.kind == Kind::Temperature)
        });
        if to_temperature {
            return false;
        }
        let end = self.run(next, letter);
        end == next || Money::named(&self.lower(next, end)).is_some()
    }

    // --- words ---

    /// Whether the `x` stands between two numbers.
    fn multiplies(&self, at: usize) -> bool {
        if at == 0 || letter(self.char(at - 1)) || !self.out.last().is_some_and(Token::ends_operand) {
            return false;
        }
        let end = self.run(at + 1, letter);
        if end > at + 1 {
            let name = self.lower(at, end);
            if name == "xor" || Money::named(&name).is_some() {
                return false;
            }
        }
        let next = self.after_space(at + 1);
        if next >= self.chars.len() {
            return self.char(at - 1).is_whitespace();
        }
        !matches!(self.char(next), ')' | '!' | '%' | '^' | '/' | ',' | '=' | '*' | '×' | '÷' | '−' | '→')
    }

    fn word(&mut self) {
        let start = self.at;
        let letters = self.run(start, letter);
        if digit(self.char(letters)) {
            let name = self.lower(start, letters);
            if !Unit::known(&name) && Money::named(&name).is_some() {
                return self.push(Token::Word(name.into()), letters);
            }
        }
        let end = self.run(letters, |c| letter(c) || digit(c) || matches!(c, '°' | '²' | '³'));
        let text = self.text(start, end).replace('²', "2").replace('³', "3");
        let lower = text.to_lowercase();
        if self.out.last().is_some_and(Token::ends_operand)
            && let Some((tokens, end)) = self.spoken(&lower, end)
        {
            self.out.extend(tokens.iter().cloned());
            self.at = end;
            return;
        }
        let root = match &*lower {
            "squared" => "square",
            "cubed" => "cube",
            _ => "",
        };
        if !root.is_empty() && self.follow("root", end).is_some() {
            return self.push(Token::word(root), end);
        }
        if let Some((name, end)) = self.compound(end, &text) {
            return self.push(Token::Word(name.into()), end);
        }
        self.push(Token::Word(if Unit::known(&text) { text } else { lower }.into()), end);
    }

    /// An operator in words, and where it ends.
    fn spoken(&self, word: &str, at: usize) -> Option<(Vec<Token>, usize)> {
        if self.char(at).is_numeric() {
            return None;
        }
        let (op, end) = match word {
            "per" => match self.follow("cent", at) {
                Some(end) => (Op::Percent, end),
                None => (Op::Divide, at),
            },
            "percent" | "percentage" => (Op::Percent, at),
            "exponent" => (Op::Power, at),
            "raised" => {
                let end = self.follow("to", at)?;
                (Op::Power, self.follow("the power of", end).unwrap_or(end))
            }
            "plus" => (Op::Add, at),
            "minus" => (Op::Subtract, at),
            "times" => (Op::Multiply, at),
            "squared" | "cubed" => {
                let power = if word == "squared" { 2.0 } else { 3.0 };
                return Some((vec![Token::Op(Op::Power), Token::Number(power)], at));
            }
            "divided" => (Op::Divide, self.follow("by", at)?),
            "multiplied" => (Op::Multiply, self.follow("by", at)?),
            "to" => match self.follow("the power of", at) {
                Some(end) => (Op::Power, end),
                // `3 to the 9`, but not `to the nearest 10`.
                None => {
                    let end = self.follow("the", at)?;
                    let next = self.after_space(end);
                    if next == end || !self.char(next).is_numeric() {
                        return None;
                    }
                    (Op::Power, end)
                }
            },
            _ => return None,
        };
        Some((vec![Token::Op(op)], end))
    }

    /// Where `words` end when they come next.
    fn follow(&self, words: &str, at: usize) -> Option<usize> {
        words.split(' ').try_fold(at, |at, word| {
            let start = self.after_space(at);
            let end = self.run(start, letter);
            (end - start == word.len() && self.lower(start, end) == word).then_some(end)
        })
    }

    /// A unit of two words or with a stroke (`fl oz`, `km/h`), when there is one of that name.
    fn compound(&self, at: usize, head: &str) -> Option<(String, usize)> {
        let between = match self.char(at) {
            '/' => '/',
            c if c.is_whitespace() => ' ',
            _ => return None,
        };
        let start = self.after_space(at + 1);
        let end = self.run(start, |c| letter(c) || c.is_numeric());
        if end == start {
            return None;
        }
        let tail = self.text(start, end);
        let name = format!("{head}{between}{tail}").replace('²', "2").replace('³', "3");
        let name = if Unit::known(&name) { name } else { name.to_lowercase() };
        Unit::known(&name).then_some((name, end))
    }

    /// A percent sign touches its number: `12 % 5` is a remainder, `12% 5` and `12 % 5%` are not.
    fn is_remainder(&self, at: usize) -> bool {
        let after = match self.out.last() {
            Some(Token::Op(op)) => *op == Op::Close,
            Some(token) => token.number().is_some() || matches!(token, Token::Literal(..)),
            None => false,
        };
        let next = self.after_space(at + 1);
        if at == 0 || !self.char(at - 1).is_whitespace() || !after || !digit(self.char(next)) {
            return false;
        }
        let end = self.after_space(self.run(next, |c| digit(c) || c == '.'));
        self.char(end) != '%'
    }
}
