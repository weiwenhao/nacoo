//! Units of measure: what they measure, how they go together and what one is in another.

use std::borrow::Cow;

use super::money::Money;
use super::table::UNITS;
use super::token::{Op, Token};
use super::write;
use crate::words;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Length,
    Weight,
    Temperature,
    Time,
    Area,
    Volume,
    Storage,
    Angle,
    Speed,
    Pressure,
    DataRate,
    Acceleration,
    Force,
    Energy,
    Power,
    Frequency,
    Current,
    Voltage,
    Resistance,
    Charge,
    Flow,
    Capacitance,
    Inductance,
    Conductance,
    Flux,
    FluxDensity,
    Torque,
    Substance,
    FuelEconomy,
    FuelConsumption,
    Pixels,
    PixelArea,
    PixelDensity,
    Compound,
}

/// The powers of length, mass, time, data, current, pixels, money and substance in a unit.
pub type Powers = [f64; 8];

pub const PLAIN: Powers = [0.0; 8];
pub const MONEY: Powers = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0];

/// Its name in the tables, its name, the unit that arithmetic ends in, and the powers.
type About = (Kind, &'static str, &'static str, &'static str, Option<[i8; 8]>);

/// Of what has only length, mass, time and current.
const fn of(length: i8, mass: i8, time: i8, current: i8) -> Option<[i8; 8]> {
    Some([length, mass, time, 0, current, 0, 0, 0])
}

const KINDS: [About; 34] = [
    (Kind::Length, "length", "Length", "m", of(1, 0, 0, 0)),
    (Kind::Weight, "weight", "Weight", "kg", of(0, 1, 0, 0)),
    (Kind::Temperature, "temperature", "Temperature", "", None),
    (Kind::Time, "time", "unit-category-time", "s", of(0, 0, 1, 0)),
    (Kind::Area, "area", "Area", "m2", of(2, 0, 0, 0)),
    (Kind::Volume, "volume", "Volume", "m3", of(3, 0, 0, 0)),
    (Kind::Storage, "digitalStorage", "Digital Storage", "b", Some([0, 0, 0, 1, 0, 0, 0, 0])),
    (Kind::Angle, "angle", "Angle", "", None),
    (Kind::Speed, "speed", "Speed", "m/s", of(1, 0, -1, 0)),
    (Kind::Pressure, "pressure", "Pressure", "pa", of(-1, 1, -2, 0)),
    (Kind::DataRate, "dataRate", "Data Transfer Rate", "bps", Some([0, 0, -1, 1, 0, 0, 0, 0])),
    (Kind::Acceleration, "acceleration", "Acceleration", "m/s2", of(1, 0, -2, 0)),
    (Kind::Force, "force", "Force", "n", of(1, 1, -2, 0)),
    (Kind::Energy, "energy", "Energy", "j", of(2, 1, -2, 0)),
    (Kind::Power, "power", "Power", "w", of(2, 1, -3, 0)),
    (Kind::Frequency, "frequency", "Frequency", "hz", of(0, 0, -1, 0)),
    (Kind::Current, "electricCurrent", "Electric Current", "a", of(0, 0, 0, 1)),
    (Kind::Voltage, "voltage", "Voltage", "v", of(2, 1, -3, -1)),
    (Kind::Resistance, "resistance", "Resistance", "ohm", of(2, 1, -3, -2)),
    (Kind::Charge, "electricCharge", "Electric Charge", "as", of(0, 0, 1, 1)),
    (Kind::Flow, "volumeFlow", "Volume Flow Rate", "m3/s", of(3, 0, -1, 0)),
    (Kind::Capacitance, "capacitance", "Capacitance", "farad", of(-2, -1, 4, 2)),
    (Kind::Inductance, "inductance", "Inductance", "henry", of(2, 1, -2, -2)),
    (Kind::Conductance, "conductance", "Conductance", "siemens", of(-2, -1, 3, 2)),
    (Kind::Flux, "magneticFlux", "Magnetic Flux", "wb", of(2, 1, -2, -1)),
    (Kind::FluxDensity, "magneticFluxDensity", "Magnetic Flux Density", "tesla", of(0, 1, -2, -1)),
    (Kind::Torque, "torque", "Torque", "", of(2, 1, -2, 0)),
    (Kind::Substance, "substance", "Amount of Substance", "mol", Some([0, 0, 0, 0, 0, 0, 0, 1])),
    (Kind::FuelEconomy, "fuelEconomy", "Fuel Economy", "", of(-2, 0, 0, 0)),
    (Kind::FuelConsumption, "fuelConsumption", "Fuel Consumption", "", of(2, 0, 0, 0)),
    (Kind::Pixels, "pixels", "Pixels", "px", Some([0, 0, 0, 0, 0, 1, 0, 0])),
    (Kind::PixelArea, "pixelArea", "Pixel Area", "px2", Some([0, 0, 0, 0, 0, 2, 0, 0])),
    (Kind::PixelDensity, "pixelDensity", "Pixel Density", "ppi", Some([-1, 0, 0, 0, 0, 1, 0, 0])),
    (Kind::Compound, "compound", "Compound Units", "", None),
];

impl Kind {
    pub fn name(self) -> &'static str {
        words::t(KINDS[self as usize].2)
    }
}

/// `value * factor + offset` is the value in the base of its kind.
#[derive(Clone, Debug)]
pub struct Unit {
    pub symbol: Cow<'static, str>,
    pub name: &'static str,
    pub kind: Kind,
    pub factor: f64,
    pub offset: f64,
    pub powers: Option<Powers>,
    /// Of `USD/kg`.
    pub money: Option<Money>,
}

impl Unit {
    pub fn known(name: &str) -> bool {
        UNITS.find(name).is_some()
    }

    pub fn named(name: &str) -> Option<Unit> {
        let mut fields = UNITS.row(UNITS.find(name)?).split('\t');
        let mut next = || fields.next().unwrap_or_default();
        let (symbol, name, kind) = (next(), next(), next());
        let &(kind, .., powers) = KINDS.iter().find(|about| about.1 == kind)?;
        Some(Unit {
            symbol: symbol.into(),
            name,
            kind,
            factor: next().parse().ok()?,
            offset: next().parse().ok()?,
            powers: powers.map(|powers| powers.map(f64::from)),
            money: None,
        })
    }

    /// A unit, or money as one that others go together with.
    pub fn or_money(name: &str) -> Option<Unit> {
        Unit::named(name).or_else(|| Some(Unit::of_money(Money::named(name)?)))
    }

    pub fn of_money(money: Money) -> Unit {
        Unit {
            symbol: money.code().into(),
            name: money.name(),
            kind: Kind::Compound,
            factor: 1.0,
            offset: 0.0,
            powers: Some(MONEY),
            money: Some(money),
        }
    }

    fn compound(symbol: String, factor: f64, powers: Powers, money: Option<Money>) -> Option<Unit> {
        (factor.is_finite() && factor > 0.0).then(|| Unit {
            symbol: symbol.into(),
            name: Kind::Compound.name(),
            kind: Kind::Compound,
            factor,
            offset: 0.0,
            powers: Some(powers),
            money: money.filter(|_| powers[6] != 0.0),
        })
    }

    /// The one that arithmetic gives for these powers.
    pub fn base(powers: &Powers) -> Option<Unit> {
        let same = |of: &[i8; 8]| of.iter().zip(powers).all(|(&a, &b)| f64::from(a) == b);
        let about = KINDS.iter().find(|k| !k.3.is_empty() && k.4.as_ref().is_some_and(same));
        about.and_then(|about| Unit::named(about.3))
    }

    pub fn fits(&self, other: &Unit) -> bool {
        self.kind != Kind::Compound && self.kind == other.kind
            || self.powers.is_some() && self.powers == other.powers
    }

    pub fn convert(&self, amount: f64, to: &Unit) -> f64 {
        (amount * self.factor + self.offset - to.offset) / to.factor
    }

    fn is_compound(&self) -> bool {
        self.symbol.contains(['/', '·'])
    }

    pub fn combine(&self, right: &Unit, dividing: bool) -> Option<Unit> {
        if self.money.is_some() && right.money.is_some() && self.money != right.money {
            return None;
        }
        let powers = plus(&self.powers?, &right.powers?, if dividing { -1.0 } else { 1.0 });
        if powers[6].abs() > 1.0 {
            return None;
        }
        let (left, sign) = (&self.symbol, if dividing { '/' } else { '·' });
        let symbol = if dividing && right.is_compound() {
            format!("{left}{sign}({})", right.symbol)
        } else {
            format!("{left}{sign}{}", right.symbol)
        };
        let factor = if dividing { self.factor / right.factor } else { self.factor * right.factor };
        Unit::compound(symbol, factor, powers, self.money.or(right.money))
    }

    pub fn power(&self, exponent: f64) -> Option<Unit> {
        let powers = self.powers?.map(|power| power * exponent);
        if powers[6].abs() > 1.0 || powers[6].round() != powers[6] {
            return None;
        }
        let mut symbol = self.symbol.to_string();
        if self.is_compound() {
            symbol = format!("({symbol})");
        }
        symbol += &match exponent {
            2.0 => "²".to_owned(),
            3.0 => "³".to_owned(),
            _ => format!("^{}", write::plain(exponent)),
        };
        Unit::compound(symbol, self.factor.powf(exponent), powers, self.money)
    }

    fn is_fuel(&self) -> bool {
        matches!(self.kind, Kind::FuelEconomy | Kind::FuelConsumption)
    }

    /// Whether one is the other turned over: `30 mpg to l/100km`, `10 km/h to min/km`. An area has
    /// the powers of a consumption, so what is one has to be told.
    pub fn is_reciprocal(&self, to: &Unit, fuel: bool) -> bool {
        let (Some(a), Some(b)) = (&self.powers, &to.powers) else { return false };
        if to.is_fuel() && (self.is_fuel() || fuel) {
            return plus(a, b, 1.0) == PLAIN;
        }
        let mut speed = PLAIN;
        (speed[0], speed[2]) = (1.0, -1.0);
        let pace = speed.map(|power| -power);
        *a == speed && *b == pace || *a == pace && *b == speed
    }

    pub fn reciprocal(&self, amount: f64, to: &Unit) -> Option<f64> {
        let base = amount * self.factor;
        let value = 1.0 / base / to.factor;
        (base != 0.0 && value.is_finite()).then_some(value)
    }

    /// A nautical mile is a minute of latitude: `4° in nmi`.
    pub fn arc(&self, amount: f64, to: &Unit) -> Option<f64> {
        const RADIAN: f64 = 1852.0 * 10800.0 / std::f64::consts::PI;
        if self.kind == Kind::Angle && to.symbol == "nmi" {
            return Some(amount * self.factor * RADIAN / to.factor);
        }
        (self.symbol == "nmi" && to.kind == Kind::Angle)
            .then_some(amount * self.factor / RADIAN / to.factor)
    }

    /// What a rate or a power comes to over a time: miles, watt hours, ampere hours.
    pub fn product(&self, other: &Unit) -> Option<Unit> {
        let (measure, time) = if self.kind == Kind::Time { (other, self) } else { (self, other) };
        if time.kind != Kind::Time {
            return None;
        }
        measure.accrued().or_else(|| {
            let name = match measure.kind {
                _ if time.factor < 60.0 => return None,
                Kind::Power if measure.factor >= 1000.0 => "kwh",
                Kind::Power => "wh",
                Kind::Current if measure.factor <= 0.001 => "mah",
                Kind::Current => "ah",
                _ => return None,
            };
            Unit::named(name)
        })
    }

    /// What a rate counts: the miles of `60 mph * 2 h`.
    fn accrued(&self) -> Option<Unit> {
        let symbol = self.symbol.replace('²', "2").replace('³', "3");
        let counted = match &*symbol {
            "mph" => "mi",
            "kn" => "nmi",
            _ => symbol.split_once('/')?.0,
        };
        let unit = Unit::named(counted).or_else(|| Unit::named(&counted.to_lowercase()))?;
        let mut powers = self.powers?;
        powers[2] += 1.0;
        (unit.powers? == powers).then_some(unit)
    }
}

pub fn plus(a: &Powers, b: &Powers, times: f64) -> Powers {
    std::array::from_fn(|i| a[i] + b[i] * times)
}

// --- units that are written together ----------------------------------------------------------

/// `kg*m/s^2`, all of it.
pub fn whole(tokens: &[Token]) -> Option<Unit> {
    let (unit, end) = expression(tokens, 0)?;
    (end == tokens.len()).then_some(unit)
}

/// The unit that starts at `at`, and where it ends.
pub fn expression(tokens: &[Token], at: usize) -> Option<(Unit, usize)> {
    let (mut left, mut at) = factor(tokens, at)?;
    while let Some(Token::Op(op @ (Op::Multiply | Op::Divide))) = tokens.get(at)
        && let Some((right, end)) = factor(tokens, at + 1)
        && let Some(both) = left.combine(&right, *op == Op::Divide)
    {
        (left, at) = (both, end);
    }
    Some((left, at))
}

pub fn factor(tokens: &[Token], at: usize) -> Option<(Unit, usize)> {
    let is = |at: usize, op| tokens.get(at) == Some(&Token::Op(op));
    let (unit, mut at) = if is(at, Op::Open) {
        let (unit, end) = expression(tokens, at + 1)?;
        if !is(end, Op::Close) {
            return None;
        }
        (unit, end + 1)
    } else {
        (Unit::or_money(tokens.get(at)?.as_word()?)?, at + 1)
    };
    if !is(at, Op::Power) {
        return Some((unit, at));
    }
    at += 1;
    let negative = is(at, Op::Subtract);
    at += usize::from(negative);
    match tokens.get(at) {
        Some(&Token::Number(n)) if n <= 16.0 => {
            Some((unit.power(if negative { -n } else { n })?, at + 1))
        }
        _ => None,
    }
}

// --- one amount in two units ------------------------------------------------------------------

/// The larger and the smaller of `feet and inches`.
pub fn pair(target: &str) -> Option<(Unit, Unit)> {
    let mut names = target.split(' ').filter(|name| !matches!(*name, "" | "and" | "&"));
    let (Some(a), Some(b), None) = (names.next(), names.next(), names.next()) else { return None };
    let unit = |name: &str| Unit::named(name).or_else(|| Unit::named(&name.to_lowercase()));
    let (a, b) = (unit(a)?, unit(b)?);
    if a.kind != b.kind || a.factor == b.factor || a.kind == Kind::Temperature {
        return None;
    }
    Some(if a.factor > b.factor { (a, b) } else { (b, a) })
}

/// `1.75 m` as `5 ft 8.897637795 in`; times are whole.
pub fn mixed(amount: f64, unit: &Unit, (larger, smaller): &(Unit, Unit)) -> Option<String> {
    let ratio = larger.factor / smaller.factor;
    let mut total = amount.abs() * unit.factor / smaller.factor;
    if !total.is_finite() {
        return None;
    }
    if unit.kind == Kind::Time {
        total = total.round();
    }
    let mut whole = (total / ratio).floor();
    let mut rest = total - whole * ratio;
    if rest < ratio * 1e-10 {
        rest = 0.0;
    }
    // 11.9999999999 inches are written as 12, which is a foot.
    if write::plain(rest).parse().is_ok_and(|shown: f64| shown >= ratio) {
        (whole, rest) = (whole + 1.0, 0.0);
    }
    let mut parts = Vec::new();
    if whole > 0.0 {
        parts.push(format!("{} {}", write::grouped(whole), larger.symbol));
    }
    if rest > 0.0 || parts.is_empty() {
        parts.push(format!("{} {}", write::grouped(rest), smaller.symbol));
    }
    Some(format!("{}{}", if amount < 0.0 { "-" } else { "" }, parts.join(" ")))
}

// --- the unit nobody asked for ----------------------------------------------------------------

/// What an amount alone is told in: `10 km` in miles.
const COUNTERPARTS: &str = "mm>in|cm>in|m>ft|km>mi|dm>cm|in>cm|ft>m|yd>m|mi>km|mg>g|g>oz|kg>lb|oz>g|\
    lb>kg|°C>f|°F>c|K>c|ms>s|s>ms|min>s|hr>min|day>hr|week>day|mo>day|yr>day|workdays>hr|mm²>in2|\
    cm²>in2|m²>ft2|km²>mi2|in²>cm2|ft²>m2|yd²>m2|mi²>km2|acre>m2|ha>acre|dm²>cm2|mL>floz|L>gal|\
    cup>ml|tbsp>ml|tsp>ml|gal>l|qt>l|pt>ml|fl oz>ml|cL>ml|dL>ml|mm³>ml|cm³>ml|dm³>l|m³>l|in³>ml|\
    ft³>l|yd³>l|L/s>l/min|L/min>l/h|L/h>l/min|m³/s>l/s|m³/h>l/min|gal/min>l/min|mpg>km/l|km/L>mpg|\
    bit>b|B>bit|kB>kib|MB>mib|GB>gib|TB>tib|PB>tb|KiB>kb|MiB>mb|GiB>gb|TiB>tb|deg>rad|rad>deg|\
    grad>deg|turn>deg|arcmin>deg|arcsec>deg|km/h>mph|mph>kmh|m/s>kmh|kn>kmh|ft/s>mph|bar>psi|\
    psi>bar|atm>psi|mbar>psi|kPa>psi|hPa>psi|mmHg>psi|Torr>psi|Mbps>kbps|Gbps>mbps|Kbps>bps|\
    bps>kbps|Tbps>gbps|Bps>bps|kBps>kbps|MBps>mbps|GBps>gbps|TBps>tbps|Wh>kwh|mWh>wh|kWh>wh|\
    MWh>kwh|W>kw|mW>w|kW>w|MW>kw|A>ma|mA>a|µA>ma|MA>a|V>mv|mV>v|kV>v|MV>kv|Ω>kohm|mΩ>ohm|kΩ>ohm|\
    MΩ>kohm|As>ah|Ah>mah|mAh>ah|MAh>ah|px>rem|rem>px|em>px|ppi>px/cm|px/cm>ppi|px/mm>ppi|px/m>ppi";

pub fn counterpart(of: &Unit) -> Option<Unit> {
    let pairs = COUNTERPARTS.split('|').filter_map(|pair| pair.split_once('>'));
    Unit::named(pairs.into_iter().find(|&(symbol, _)| symbol == of.symbol)?.1)
}
