//! Arithmetic on numbers, amounts of units and money.

use super::math;
use super::money::Money;
use super::quantity::{conversion_prefix, conversion_target};
use super::token::{Op, Token, tokens};
use super::units::{self, Kind, MONEY, PLAIN, Powers, Unit, plus};
use crate::words;

#[derive(Clone, Debug)]
pub enum Of {
    Plain,
    Unit(Unit),
    Money(Money),
}

#[derive(Clone, Debug)]
pub struct Amount {
    pub n: f64,
    pub of: Of,
    pub percent: bool,
    /// The answer to a comparison.
    pub truth: bool,
    /// `24.5 l / 350 km` has the powers of an area; only the division knows it was fuel.
    fuel: bool,
}

impl Amount {
    pub fn new(n: f64, of: Of) -> Amount {
        Amount { n, of, percent: false, truth: false, fuel: false }
    }

    fn plain(n: f64) -> Amount {
        Amount::new(n, Of::Plain)
    }

    pub fn is_plain(&self) -> bool {
        matches!(self.of, Of::Plain)
    }

    /// Of 5% it is 0.05.
    pub fn value(&self) -> f64 {
        if self.percent { self.n / 100.0 } else { self.n }
    }

    pub fn unit(&self) -> Option<&Unit> {
        match &self.of {
            Of::Unit(unit) => Some(unit),
            _ => None,
        }
    }

    /// Money as a unit too.
    fn as_unit(&self) -> Option<Unit> {
        match &self.of {
            Of::Plain => None,
            Of::Unit(unit) => Some(unit.clone()),
            Of::Money(money) => Some(Unit::of_money(*money)),
        }
    }

    fn times(mut self, by: f64) -> Amount {
        self.n = self.value() * by;
        self.percent = false;
        self
    }
}

/// What the tokens come to, with their unit; money stays in its own.
pub fn value(tokens: &[Token]) -> Option<Amount> {
    Parser::new(tokens).parse().filter(|amount| !amount.truth)
}

pub fn number(tokens: &[Token]) -> Option<f64> {
    value(tokens).filter(Amount::is_plain).map(|amount| amount.value())
}

/// How firmly a sign, a conversion and two amounts side by side (`5 ft 3 in`) hold together.
/// `2 * 500 usd in eur` converts the product, `5 ft 3 in in cm` the height.
const SIGN: u8 = 25;
const CONVERSION: u8 = 15;
const BESIDE: u8 = 40;

/// An operator that comes next.
struct Next {
    op: Op,
    power: u8,
    after: u8,
    /// Whether it is written.
    written: bool,
}

pub struct Parser<'a> {
    tokens: &'a [Token],
    at: usize,
    /// How many operations there were, and how many units.
    pub operations: u32,
    pub units: u32,
    pub issue: Option<String>,
}

/// Whether it is a unit or money.
pub fn is_named(name: &str) -> bool {
    Unit::known(name) || Money::named(name).is_some()
}

fn named(name: &str) -> Option<Of> {
    let unit = Unit::named(name).map(Of::Unit);
    unit.or_else(|| Money::named(name).map(Of::Money))
}

/// A product of powers in `unit`, or in the one that is usual for them.
fn derived(n: f64, powers: &Powers, unit: Option<Unit>) -> Option<Amount> {
    if !n.is_finite() {
        return None;
    }
    if *powers == PLAIN {
        return Some(Amount::plain(n));
    }
    let unit = unit.or_else(|| Unit::base(powers))?;
    if let (true, Some(money)) = (*powers == MONEY, unit.money) {
        return Some(Amount::new(n, Of::Money(money)));
    }
    let n = n / unit.factor;
    n.is_finite().then(|| Amount::new(n, Of::Unit(unit)))
}

fn power(value: &Amount, exponent: f64) -> Option<Amount> {
    match &value.of {
        Of::Plain => derived(value.value().powf(exponent), &PLAIN, None),
        Of::Unit(unit) => {
            let powers = unit.powers?.map(|power| power * exponent);
            let to = Unit::base(&powers).or_else(|| unit.power(exponent));
            derived((value.n * unit.factor).powf(exponent), &powers, to)
        }
        Of::Money(_) => None,
    }
}

/// Odd ones keep the sign: the cube root of -8 m³ is -2 m.
fn root(value: &Amount, degree: f64) -> Option<Amount> {
    if degree % 2.0 != 1.0 || value.value() >= 0.0 {
        return power(value, 1.0 / degree);
    }
    let mut size = value.clone();
    size.n = -size.n;
    let mut root = power(&size, 1.0 / degree)?;
    root.n = -root.n;
    Some(root)
}

impl<'a> Parser<'a> {
    pub fn new(tokens: &'a [Token]) -> Parser<'a> {
        Parser { tokens, at: 0, operations: 0, units: 0, issue: None }
    }

    fn peek(&self, by: usize) -> Option<&'a Token> {
        self.tokens.get(self.at + by)
    }

    fn word(&self, by: usize) -> Option<&'a str> {
        self.peek(by)?.as_word()
    }

    fn is_op(&self, by: usize, op: Op) -> bool {
        self.peek(by) == Some(&Token::Op(op))
    }

    fn fail<T>(&mut self, why: &'static str) -> Option<T> {
        self.issue = Some(words::t(why).to_owned());
        None
    }

    fn fail_with<T>(&mut self, why: &str, a: &str, b: &str) -> Option<T> {
        self.issue = Some(words::tf(why, &[a, b]));
        None
    }

    /// What all of the tokens come to.
    pub fn parse(&mut self) -> Option<Amount> {
        let value = self.expression(0)?;
        if self.at != self.tokens.len() || !value.value().is_finite() {
            return None;
        }
        if let Of::Unit(unit) = &value.of
            && unit.kind == Kind::Compound
            && let Some(powers) = &unit.powers
            && (*powers == PLAIN || *powers == MONEY)
            && let Some(simple) = derived(value.value() * unit.factor, powers, Some(unit.clone()))
        {
            self.operations += 1;
            return Some(simple);
        }
        Some(value)
    }

    /// Up to an operator that holds less firmly than `least`.
    fn expression(&mut self, least: u8) -> Option<Amount> {
        let mut left = self.operand().filter(|left| left.value().is_finite())?;
        loop {
            if CONVERSION >= least
                && let Some((target, end)) = self.conversion()
            {
                self.at = end;
                self.operations += 1;
                left = self.converted(&left, &target)?;
                continue;
            }
            let Some(next) = self.operator(&left).filter(|next| next.power >= least) else {
                return Some(left);
            };
            self.at += usize::from(next.written);
            self.operations += 1;
            let right = self.expression(next.after)?;
            left = self.apply(next, left, right).filter(|both| both.value().is_finite())?;
        }
    }

    /// `to` a unit with more after it: at the end of its scope it converts all before.
    fn conversion(&self) -> Option<(String, usize)> {
        self.peek(0).filter(|token| token.converts())?;
        let (target, end) = conversion_prefix(self.tokens, self.at + 1)?;
        match self.tokens.get(end) {
            Some(Token::Op(op)) if op.power().is_some() => Some((target, end)),
            _ => None,
        }
    }

    fn operator(&self, left: &Amount) -> Option<Next> {
        let written = |op, power| {
            let after = if op == Op::Power { power } else { power + 1 };
            Some(Next { op, power, after, written: true })
        };
        let implied = |op, power| Some(Next { op, power, after: power + 1, written: false });
        match self.peek(0)? {
            Token::Op(op) if op.power().is_some() => written(*op, op.power()?),
            Token::Op(Op::Open) => implied(Op::Multiply, 20),
            Token::Word(name) => match &**name {
                "mod" => written(Op::Percent, 20),
                "power" => written(Op::Power, 30),
                "xor" => written(Op::Xor, 6),
                "of" => written(Op::Multiply, 20),
                name if math::constant(name).is_some()
                    || math::known(name)
                    || matches!(name, "square" | "cube") && self.word(1) == Some("root") =>
                {
                    implied(Op::Multiply, 20)
                }
                name if !left.is_plain() && self.is_money_first(name) => implied(Op::Add, BESIDE),
                _ => None,
            },
            Token::Number(_) | Token::Short(_) | Token::Literal(..) if !left.is_plain() => {
                implied(Op::Add, BESIDE)
            }
            _ => None,
        }
    }

    /// `$20`.
    fn is_money_first(&self, name: &str) -> bool {
        self.peek(1).is_some_and(|next| next.number().is_some())
            && !Unit::known(name)
            && Money::named(name).is_some()
    }

    fn apply(&mut self, by: Next, left: Amount, right: Amount) -> Option<Amount> {
        if left.truth || right.truth {
            return None;
        }
        let plain = left.is_plain() && right.is_plain();
        let (a, b) = (left.value(), right.value());
        match by.op {
            Op::Equal | Op::NotEqual | Op::Less | Op::Greater | Op::LessEqual | Op::GreaterEqual => {
                let b = self.comparable(&right, &left).filter(|b| b.is_finite())?;
                let truth = match by.op {
                    Op::Equal => a == b,
                    Op::NotEqual => a != b,
                    Op::Less => a < b,
                    Op::Greater => a > b,
                    Op::LessEqual => a <= b,
                    _ => a >= b,
                };
                Some(Amount { truth: true, ..Amount::plain(f64::from(u8::from(truth))) })
            }
            Op::Percent if plain => Some(Amount::plain(a % b)),
            Op::And | Op::Or | Op::Xor | Op::Left | Op::Right if plain => {
                math::bitwise(by.op, a, b).map(Amount::plain)
            }
            Op::Add => self.add(1.0, left, right, !by.written),
            Op::Subtract => self.add(-1.0, left, right, false),
            Op::Multiply => self.multiply(left, right),
            Op::Divide => self.divide(left, right),
            Op::Power if right.is_plain() => power(&left, b),
            _ => None,
        }
    }

    /// `sign` is -1 to subtract. Two that are `beside` each other come out in the unit of the first,
    /// others in that of the second.
    fn add(&mut self, sign: f64, left: Amount, right: Amount, beside: bool) -> Option<Amount> {
        if right.percent {
            let n = left.value() * (1.0 + sign * right.n / 100.0);
            return Some(Amount::new(n, left.of));
        }
        let (a, b) = (left.value(), right.value());
        let (add, subtract) = ("Cannot add %@ and %@.", "Cannot subtract %@ and %@.");
        let refused = if sign > 0.0 { add } else { subtract };
        match (left.of, right.of) {
            (Of::Plain, Of::Plain) => Some(Amount::plain(a + sign * b)),
            // A number alone takes the unit beside it.
            (of, Of::Plain) | (Of::Plain, of) => (!beside).then(|| Amount::new(a + sign * b, of)),
            (Of::Unit(from), Of::Unit(to)) => {
                if !from.fits(&to) {
                    return self.fail_with(refused, from.kind.name(), to.kind.name());
                }
                if from.kind == Kind::Temperature && from.symbol != to.symbol {
                    return self.fail("Cannot combine temperatures with different units.");
                }
                Some(if beside {
                    Amount::new(left.n + self.measured(right.n, &to, &from)?, Of::Unit(from))
                } else {
                    Amount::new(self.measured(left.n, &from, &to)? + sign * right.n, Of::Unit(to))
                })
            }
            (Of::Money(from), Of::Money(to)) => Some(if beside {
                let n = left.n + to.convert(right.n, from)?;
                Amount::new(n, Of::Money(from))
            } else {
                let n = from.convert(left.n, to)? + sign * right.n;
                Amount::new(n, Of::Money(to))
            }),
            (Of::Unit(unit), Of::Money(_)) => {
                let (add, subtract) = ("Cannot add %@ and Currency.", "Cannot subtract %@ and Currency.");
                self.fail_with(if sign > 0.0 { add } else { subtract }, unit.kind.name(), "")
            }
            (Of::Money(_), Of::Unit(unit)) => {
                let (add, subtract) = ("Cannot add Currency and %@.", "Cannot subtract Currency and %@.");
                self.fail_with(if sign > 0.0 { add } else { subtract }, unit.kind.name(), "")
            }
        }
    }

    fn multiply(&mut self, left: Amount, right: Amount) -> Option<Amount> {
        match (&left.of, &right.of) {
            (Of::Plain, _) => Some(right.times(left.value())),
            (_, Of::Plain) => Some(left.times(right.value())),
            (Of::Money(_), Of::Money(_)) => {
                self.fail("Multiplication of these unit values is not supported.")
            }
            _ => self.combine(&left, &right, false),
        }
    }

    fn divide(&mut self, left: Amount, right: Amount) -> Option<Amount> {
        let (a, b) = (left.value(), right.value());
        if b == 0.0 {
            return None;
        }
        let quotient = |n: f64, of| n.is_finite().then(|| Amount::new(n, of));
        match (&left.of, &right.of) {
            (_, Of::Plain) => quotient(a / b, left.of),
            (Of::Plain, _) => {
                let unit = right.as_unit()?;
                let turned = unit.power(-1.0)?;
                let powers = turned.powers?;
                derived(a / (b * unit.factor), &powers, Unit::base(&powers).or(Some(turned)))
            }
            (Of::Unit(from), Of::Unit(to)) => {
                if !from.fits(to) || from.money.is_some() || to.money.is_some() {
                    let kinds = [from.kind, to.kind];
                    let fuel = kinds.contains(&Kind::Volume) && kinds.contains(&Kind::Length);
                    return Some(Amount { fuel, ..self.combine(&left, &right, true)? });
                }
                if from.kind == Kind::Temperature {
                    return self.fail("Division of temperature values is not supported.");
                }
                quotient(left.n * from.factor / (right.n * to.factor), Of::Plain)
            }
            (Of::Money(from), Of::Money(to)) => {
                quotient(left.n / to.convert(right.n, *from)?, Of::Plain)
            }
            _ => self.combine(&left, &right, true),
        }
    }

    /// The product or the quotient of two with units.
    fn combine(&mut self, left: &Amount, right: &Amount, dividing: bool) -> Option<Amount> {
        let (a, mut b) = (left.as_unit()?, right.as_unit()?);
        let joined = |b: &Unit, n: f64| {
            let (left, right) = (left.value() * a.factor, n * b.factor);
            if dividing { left / right } else { left * n * b.factor }
        };
        let product = |b: &Unit| if dividing { None } else { a.product(b) };
        if a.money.is_none()
            && b.money.is_none()
            && let (Some(x), Some(y)) = (&a.powers, &b.powers)
        {
            let powers = plus(x, y, if dividing { -1.0 } else { 1.0 });
            let unit = product(&b).or_else(|| Unit::base(&powers));
            if powers == PLAIN || unit.is_some() {
                return derived(joined(&b, right.value()), &powers, unit);
            }
        }
        let mut n = right.value();
        if let (Some(from), Some(to)) = (b.money, a.money)
            && from != to
        {
            n *= from.convert(1.0, to)?.powf(b.powers?[6]);
            b.symbol = b.symbol.replace(from.code(), to.code()).into();
            b.money = Some(to);
        }
        let Some(both) = a.combine(&b, dividing) else {
            return self.fail("Multiplication of these unit values is not supported.");
        };
        let powers = both.powers?;
        let unit = product(&b).or_else(|| Unit::base(&powers)).unwrap_or(both);
        derived(joined(&b, n), &powers, Some(unit))
    }

    /// A number with all that is written after it: units, `%` and `!`.
    fn operand(&mut self) -> Option<Amount> {
        let mut value = self.prefix()?;
        loop {
            let bare = value.is_plain() && !value.percent && !value.truth;
            match self.peek(0) {
                Some(Token::Word(name)) if bare => {
                    let Some(of) = named(name) else { return Some(value) };
                    value.of = of;
                    self.units += 1;
                    self.at += 1;
                }
                Some(Token::Op(op @ (Op::Multiply | Op::Divide))) => {
                    let Some((unit, end)) = self.further_unit(&value, *op == Op::Divide) else {
                        return Some(value);
                    };
                    value.of = Of::Unit(unit);
                    self.units += 1;
                    self.at = end;
                }
                Some(Token::Op(Op::Percent)) if bare => {
                    value.percent = true;
                    self.at += 1;
                }
                Some(Token::Op(Op::Factorial)) if bare => {
                    value.n = math::factorial(value.n)?;
                    self.at += 1;
                }
                Some(Token::Op(Op::Percent | Op::Factorial)) => return None,
                _ => return Some(value),
            }
        }
    }

    /// The `/h` of `5 km / h`; in `5 km / h 3` it is a division.
    fn further_unit(&self, value: &Amount, dividing: bool) -> Option<(Unit, usize)> {
        self.word(1)?;
        let unit = value.as_unit()?;
        let (next, end) = units::factor(self.tokens, self.at + 1)?;
        if self.tokens.get(end).is_some_and(|token| token.number().is_some()) {
            return None;
        }
        Some((unit.combine(&next, dividing)?, end))
    }

    fn signed(&mut self) -> Option<Amount> {
        self.at += 1;
        self.expression(SIGN).filter(|value| !value.truth)
    }

    fn prefix(&mut self) -> Option<Amount> {
        match self.peek(0)? {
            Token::Number(n) | Token::Short(n) => {
                self.at += 1;
                Some(Amount::plain(*n))
            }
            Token::Literal(n, _) => {
                self.at += 1;
                Some(Amount::plain(*n as f64))
            }
            Token::Op(Op::Not) => {
                let value = self.signed().filter(Amount::is_plain)?;
                math::bitwise(Op::Not, value.value(), 0.0).map(Amount::plain)
            }
            Token::Op(Op::Subtract) => {
                let value = self.signed()?;
                Some(Amount::new(-value.value(), value.of))
            }
            Token::Op(Op::Add) => self.signed(),
            Token::Op(Op::Open) => {
                let close = self.closing()?;
                self.at += 1;
                let value = self.scope(close)?;
                self.at = close + 1;
                Some(value)
            }
            Token::Word(name) => self.named(name),
            _ => None,
        }
    }

    fn truthless_operand(&mut self) -> Option<Amount> {
        self.operand().filter(|value| !value.truth)
    }

    /// What starts with a word: a root, a constant, a function, money.
    fn named(&mut self, name: &str) -> Option<Amount> {
        if matches!(name, "square" | "cube") && self.word(1) == Some("root") {
            self.at += 2;
            self.at += usize::from(self.word(0) == Some("of"));
            let value = self.truthless_operand()?;
            self.operations += 1;
            return root(&value, if name == "square" { 2.0 } else { 3.0 });
        }
        if name == "root"
            && let Some(degree) = self.peek(1).and_then(Token::number)
            && self.word(2) == Some("of")
        {
            self.at += 3;
            if degree < 2.0 || degree.round() != degree {
                return None;
            }
            let value = self.truthless_operand()?;
            self.operations += 1;
            return root(&value, degree);
        }
        if let Some(constant) = math::constant(name) {
            self.at += 1;
            return Some(Amount::plain(constant));
        }
        if let Some(units) = math::takes_several(name)
            && self.is_op(1, Op::Open)
        {
            return self.call(name, units);
        }
        if let Some(function) = math::function(name) {
            return self.function(name, function);
        }
        // `100 / s` is by one second.
        let divides = self.at > 0 && self.tokens[self.at - 1] == Token::Op(Op::Divide);
        if divides && let Some(unit) = Unit::named(name) {
            self.at += 1;
            self.units += 1;
            return Some(Amount::new(1.0, Of::Unit(unit)));
        }
        if Unit::known(name) {
            return None;
        }
        let money = Money::named(name)?;
        let n = self.peek(1)?.number()?;
        self.at += 2;
        self.units += 1;
        Some(Amount::new(n, Of::Money(money)))
    }

    fn function(&mut self, name: &str, function: fn(f64) -> f64) -> Option<Amount> {
        self.at += 1;
        let value = self.truthless_operand()?;
        self.operations += 1;
        if name == "log" && self.word(0) == Some("base") {
            self.at += 1;
            let base = self.truthless_operand().filter(Amount::is_plain)?;
            let log =
                value.is_plain().then(|| math::evaluate("log", &[value.value(), base.value()]))??;
            return derived(log, &PLAIN, None);
        }
        let turned = matches!(name, "sin" | "cos" | "tan" | "cot" | "sec" | "csc");
        match (&value.of, name) {
            (Of::Plain, _) => derived(function(value.value()), &PLAIN, None),
            (Of::Unit(unit), _) if unit.kind == Kind::Angle && turned => {
                derived(function(value.n * unit.factor), &PLAIN, None)
            }
            (_, "sqrt") => power(&value, 0.5),
            (_, "cbrt") => root(&value, 3.0),
            (_, "abs" | "floor" | "ceil" | "round" | "trunc") => {
                Some(Amount::new(function(value.n), value.of))
            }
            _ => None,
        }
    }

    /// `max(1 km, 900 m)`.
    fn call(&mut self, name: &str, units: bool) -> Option<Amount> {
        self.at += 2;
        let mut values = Vec::new();
        loop {
            let end = self.argument_end()?;
            values.push(self.scope(end).filter(|value| !value.truth)?);
            self.at = end + 1;
            if self.tokens[end] == Token::Op(Op::Close) {
                break;
            }
        }
        self.operations += 1;
        let mut numbers = Vec::with_capacity(values.len());
        for (at, value) in values.iter().enumerate() {
            numbers.push(if units && (name != "round" || at != 1) {
                self.comparable(value, &values[0])?
            } else if value.is_plain() {
                value.value()
            } else {
                return None;
            });
        }
        let result = math::evaluate(name, &numbers)?;
        Some(if units { Amount::new(result, values.swap_remove(0).of) } else { Amount::plain(result) })
    }

    /// `value` in the unit of `to`.
    fn comparable(&mut self, value: &Amount, to: &Amount) -> Option<f64> {
        if value.truth || to.truth {
            return None;
        }
        match (&to.of, &value.of) {
            (Of::Plain, Of::Plain) => Some(value.value()),
            (Of::Unit(to), Of::Unit(from)) if to.fits(from) => self.measured(value.value(), from, to),
            (Of::Money(to), Of::Money(from)) => from.convert(value.value(), *to),
            _ => self.fail("Cannot compare values with different dimensions."),
        }
    }

    /// What is in brackets or an argument, up to `end`. It is converted on its own:
    /// `(20 sgd to usd) * 30`.
    fn scope(&mut self, end: usize) -> Option<Amount> {
        let target = conversion_target(&self.tokens[..end], self.at);
        let value = self.scoped(target.as_ref().map_or(end, |target| target.0))?;
        self.at = end;
        let Some((_, name)) = target else { return Some(value) };
        self.operations += 1;
        self.converted(&value, &name)
    }

    /// A unit alone is one of it.
    fn scoped(&mut self, end: usize) -> Option<Amount> {
        let tokens = self.tokens.get(self.at..end)?;
        let one = match tokens {
            [Token::Word(name)] if is_named(name) => named(name),
            [Token::Word(_), ..] => units::whole(tokens).map(Of::Unit),
            _ => None,
        };
        if let Some(of) = one {
            self.at = end;
            self.units += 1;
            return Some(Amount::new(1.0, of));
        }
        self.expression(0).filter(|_| self.at == end)
    }

    /// Where the bracket closes that opens here.
    fn closing(&self) -> Option<usize> {
        self.end_at_depth(self.at + 1, false)
    }

    fn argument_end(&self) -> Option<usize> {
        self.end_at_depth(self.at, true)
    }

    fn end_at_depth(&self, from: usize, commas: bool) -> Option<usize> {
        let mut depth = 0;
        for (at, token) in self.tokens.iter().enumerate().skip(from) {
            match token {
                Token::Op(Op::Open) => depth += 1,
                Token::Op(Op::Close) if depth == 0 => return Some(at),
                Token::Op(Op::Close) => depth -= 1,
                Token::Comma if commas && depth == 0 => return Some(at),
                _ => {}
            }
        }
        None
    }

    pub fn converted(&mut self, value: &Amount, target: &str) -> Option<Amount> {
        let n = value.value();
        let refused = "Cannot convert %@ to %@.";
        match &value.of {
            Of::Plain => None,
            Of::Unit(from) => {
                let to = Unit::named(target).or_else(|| {
                    if target.contains(' ') { units::whole(&tokens(target)?) } else { None }
                });
                let Some(to) = to else {
                    Money::named(target)?;
                    return self.fail_with(refused, from.kind.name(), words::t("Currency"));
                };
                let n = if from.fits(&to) {
                    self.measured(n, from, &to)?
                } else if from.is_reciprocal(&to, value.fuel) {
                    from.reciprocal(n, &to)?
                } else if let Some(n) = from.arc(n, &to) {
                    n
                } else {
                    return self.fail_with(refused, from.kind.name(), to.kind.name());
                };
                n.is_finite().then(|| Amount::new(n, Of::Unit(to)))
            }
            Of::Money(from) => {
                if let Some(to) = Money::named(target) {
                    let n = from.convert(value.n, to)?;
                    return Some(Amount::new(n, Of::Money(to)));
                }
                let to = Unit::named(target)?;
                self.fail_with(refused, words::t("Currency"), to.kind.name())
            }
        }
    }

    /// Between units that fit, which may have money in them.
    fn measured(&mut self, mut n: f64, from: &Unit, to: &Unit) -> Option<f64> {
        if let (Some(source), Some(target)) = (from.money, to.money)
            && source != target
        {
            n *= source.convert(1.0, target)?.powf(from.powers?[6]);
        }
        Some(from.convert(n, to))
    }
}
