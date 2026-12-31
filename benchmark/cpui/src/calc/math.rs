//! Functions, constants and arithmetic on whole numbers.

use std::f64::consts::{E, PI, TAU};

use super::token::Op;
use super::write::EXACT;

pub fn constant(name: &str) -> Option<f64> {
    Some(match name {
        "pi" | "π" => PI,
        "e" => E,
        "tau" | "τ" => TAU,
        "phi" => (1.0 + 5f64.sqrt()) / 2.0,
        "half" => 0.5,
        _ => return None,
    })
}

/// A function of one number.
pub fn function(name: &str) -> Option<fn(f64) -> f64> {
    Some(match name {
        "sqrt" => f64::sqrt,
        "cbrt" => f64::cbrt,
        "log" => f64::log10,
        "log2" => f64::log2,
        "ln" => f64::ln,
        "exp" => f64::exp,
        "sin" => f64::sin,
        "cos" => f64::cos,
        "tan" => f64::tan,
        "cot" => |x| 1.0 / x.tan(),
        "sec" => |x| 1.0 / x.cos(),
        "csc" => |x| 1.0 / x.sin(),
        "asin" | "arcsin" => f64::asin,
        "acos" | "arccos" => f64::acos,
        "atan" | "arctan" => f64::atan,
        "sinh" => f64::sinh,
        "cosh" => f64::cosh,
        "tanh" => f64::tanh,
        "asinh" => f64::asinh,
        "acosh" => f64::acosh,
        "atanh" => f64::atanh,
        "abs" => f64::abs,
        "floor" => f64::floor,
        "ceil" => f64::ceil,
        "round" => f64::round,
        "trunc" => f64::trunc,
        "sign" => |x| if x == 0.0 { 0.0 } else { x.signum() },
        _ => return None,
    })
}

/// Those that take several, and whether they may be amounts of a unit.
pub fn takes_several(name: &str) -> Option<bool> {
    match name {
        "hypot" | "round" | "min" | "max" | "sum" | "avg" | "mean" | "average" | "median" | "stddev"
        | "stdev" => Some(true),
        "log" | "gcd" | "lcm" | "atan2" | "pow" | "root" | "fmod" | "count" => Some(false),
        _ => None,
    }
}

pub fn known(name: &str) -> bool {
    function(name).is_some() || takes_several(name).is_some()
}

/// Up to 170, whose factorial is the last there is a number for.
pub fn factorial(n: f64) -> Option<f64> {
    (n >= 0.0 && n.round() == n && n <= 170.0).then(|| (2..=n as u32).map(f64::from).product())
}

fn mean(values: &[f64]) -> f64 {
    values.iter().fold(0.0, |sum, value| sum + value / values.len() as f64)
}

pub fn evaluate(name: &str, values: &[f64]) -> Option<f64> {
    if values.is_empty() || !values.iter().all(|value| value.is_finite()) {
        return None;
    }
    let fold = |with: fn(f64, f64) -> f64, from| values.iter().copied().fold(from, with);
    let result = match (name, values) {
        ("min", _) => fold(f64::min, values[0]),
        ("max", _) => fold(f64::max, values[0]),
        ("sum", _) => fold(|a, b| a + b, 0.0),
        ("hypot", _) => fold(f64::hypot, 0.0),
        ("avg" | "mean" | "average", _) => mean(values),
        ("count", _) => values.len() as f64,
        ("median", _) => {
            let mut sorted = values.to_vec();
            sorted.sort_by(f64::total_cmp);
            let half = sorted.len() / 2;
            if sorted.len() % 2 == 1 { sorted[half] } else { (sorted[half - 1] + sorted[half]) / 2.0 }
        }
        // Of a sample, as in spreadsheets.
        ("stddev" | "stdev", [_, _, ..]) => {
            let mean = mean(values);
            let squares: f64 = values.iter().map(|value| (value - mean) * (value - mean)).sum();
            (squares / (values.len() - 1) as f64).sqrt()
        }
        ("gcd", _) => values.iter().try_fold(0, |all, &value| Some(divisor(all, whole(value)?)))? as f64,
        ("lcm", _) => {
            let common = values.iter().try_fold(1i64, |all, &value| {
                let value = whole(value)?.abs();
                match divisor(all, value) {
                    0 => Some(0),
                    divisor => (all / divisor).checked_mul(value),
                }
            });
            exact(common?)?
        }
        (_, &[value]) => function(name)?(value),
        ("round", &[value, digits]) => {
            if digits.trunc() != digits || digits.abs() > 308.0 {
                return None;
            }
            let factor = 10f64.powf(digits);
            let scaled = value * factor;
            if scaled.is_finite() { scaled.round() / factor } else { value }
        }
        ("log", &[value, base]) if value > 0.0 && base > 0.0 && base != 1.0 => value.ln() / base.ln(),
        ("atan2", &[a, b]) => a.atan2(b),
        ("pow", &[a, b]) => a.powf(b),
        ("root", &[value, degree]) if degree != 0.0 => {
            if value < 0.0 && degree % 2.0 != 0.0 && degree.round() == degree {
                -(-value).powf(1.0 / degree)
            } else {
                value.powf(1.0 / degree)
            }
        }
        ("fmod", &[a, b]) => a % b,
        _ => return None,
    };
    result.is_finite().then_some(result)
}

fn divisor(mut a: i64, b: i64) -> i64 {
    let mut b = b.abs();
    while b != 0 {
        (a, b) = (b, a % b);
    }
    a
}

/// A whole number that a float has exactly.
fn whole(value: f64) -> Option<i64> {
    (value.abs() < EXACT && value.trunc() == value).then_some(value as i64)
}

fn exact(value: i64) -> Option<f64> {
    let value = value as f64;
    (value.abs() < EXACT).then_some(value)
}

/// `&`, `|`, `xor`, `~` (of `left`) and the shifts.
pub fn bitwise(op: Op, left: f64, right: f64) -> Option<f64> {
    let (a, b) = (whole(left)?, whole(right)?);
    exact(match op {
        Op::And => a & b,
        Op::Or => a | b,
        Op::Xor => a ^ b,
        Op::Not => !a,
        Op::Left if (0..64).contains(&b) => {
            let shifted = a << b;
            if shifted >> b != a {
                return None;
            }
            shifted
        }
        Op::Right if (0..64).contains(&b) => a >> b,
        _ => return None,
    })
}
