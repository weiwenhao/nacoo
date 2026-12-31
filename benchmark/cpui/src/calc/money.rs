//! Money. There are no exchange rates: each stays what it is.

use super::table::{MONEY, Part, rows};

/// A row of the table.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Money(u16);

/// The code for `€`.
pub fn sign(c: char) -> Option<&'static str> {
    if c.is_ascii() && c != '$' {
        return None;
    }
    rows(Part::Signs).find_map(|row| row.strip_prefix(c)?.strip_prefix('\t'))
}

impl Money {
    pub fn named(name: &str) -> Option<Money> {
        MONEY.find(name).map(Money)
    }

    fn field(self, at: usize) -> &'static str {
        MONEY.row(self.0).split('\t').nth(at).unwrap_or_default()
    }

    pub fn code(self) -> &'static str {
        self.field(0)
    }

    pub fn name(self) -> &'static str {
        self.field(1)
    }

    /// So much of it in other money: only a bitcoin is always as many satoshis.
    pub fn convert(self, amount: f64, to: Money) -> Option<f64> {
        let value = match (self.code(), to.code()) {
            (from, to) if from == to => amount,
            ("BTC", "SATS") => amount * 100_000_000.0,
            ("SATS", "BTC") => amount * 0.000_000_01,
            _ => return None,
        };
        value.is_finite().then_some(value)
    }
}
