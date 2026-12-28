//! Colors in a copied text, in the notations of CSS.

/// Red, green, blue and alpha, 0 to 1.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Color([f64; 4]);

fn unit(v: f64) -> f64 {
    if v.is_finite() { v.clamp(0.0, 1.0) } else { 0.0 }
}

impl Color {
    fn new(r: f64, g: f64, b: f64, a: f64) -> Color {
        Color([r, g, b, a].map(unit))
    }

    /// 0xAARRGGBB.
    pub fn argb(self) -> u32 {
        let [r, g, b, a] = self.0.map(|v| (v * 255.0).round() as u8);
        u32::from_be_bytes([a, r, g, b])
    }

    fn hsl(h: f64, s: f64, l: f64, a: f64) -> Color {
        let (s, l) = (unit(s), unit(l));
        let chroma = (1.0 - (2.0 * l - 1.0).abs()) * s;
        let sector = h / 60.0;
        let second = chroma * (1.0 - (sector % 2.0 - 1.0).abs());
        let base = l - chroma / 2.0;
        let (r, g, b) = match sector {
            ..1.0 => (chroma, second, 0.0),
            ..2.0 => (second, chroma, 0.0),
            ..3.0 => (0.0, chroma, second),
            ..4.0 => (0.0, second, chroma),
            ..5.0 => (second, 0.0, chroma),
            _ => (chroma, 0.0, second),
        };
        Color::new(r + base, g + base, b + base, a)
    }

    fn oklch(l: f64, c: f64, h: f64, alpha: f64) -> Color {
        let gamma = |v: f64| {
            if v <= 0.003_130_8 { v * 12.92 } else { 1.055 * v.powf(1.0 / 2.4) - 0.055 }
        };
        let (sin, cos) = h.to_radians().sin_cos();
        let (a, b) = (c * cos, c * sin);
        let x = (l + 0.396_337_777_4 * a + 0.215_803_757_3 * b).powi(3);
        let y = (l - 0.105_561_345_8 * a - 0.063_854_172_8 * b).powi(3);
        let z = (l - 0.089_484_177_5 * a - 1.291_485_548_0 * b).powi(3);
        Color::new(
            gamma(4.076_741_662_1 * x - 3.307_711_591_3 * y + 0.230_969_929_2 * z),
            gamma(-1.268_438_004_6 * x + 2.609_757_401_1 * y - 0.341_319_396_5 * z),
            gamma(-0.004_196_086_3 * x - 0.703_418_614_7 * y + 1.707_614_701_0 * z),
            alpha,
        )
    }

    pub fn parse(text: &str) -> Option<Color> {
        /// The longest of them is shorter.
        const LONGEST: usize = 64;
        let text = text.trim_matches(|c: char| c == ' ' || ('\t'..='\r').contains(&c));
        if text.is_empty() || text.len() > LONGEST || !text.is_ascii() {
            return None;
        }
        if let Some(call) = text.strip_suffix(')')
            && call.starts_with(|c: char| c.is_ascii_alphabetic())
        {
            let (name, inside) = call.split_once('(')?;
            return called(&name.to_ascii_lowercase(), inside);
        }
        match text.strip_prefix('#') {
            Some(digits) => hex(digits),
            // Six digits without a letter are a number.
            None if text.len() == 6 && text.contains(|c: char| c.is_ascii_alphabetic()) => hex(text),
            None => None,
        }
    }
}

fn hex(digits: &str) -> Option<Color> {
    let digits: Vec<u32> = digits.chars().map(|c| c.to_digit(16)).collect::<Option<_>>()?;
    let values: Vec<f64> = match digits.len() {
        // `#0f0` is `#00ff00`.
        3 | 4 => digits.iter().map(|&d| f64::from(d * 17) / 255.0).collect(),
        6 | 8 => digits.chunks_exact(2).map(|d| f64::from(d[0] * 16 + d[1]) / 255.0).collect(),
        _ => return None,
    };
    Some(Color::new(values[0], values[1], values[2], values.get(3).copied().unwrap_or(1.0)))
}

fn called(name: &str, inside: &str) -> Option<Color> {
    let parts = parts(inside)?;
    let alpha = match parts.get(3) {
        Some(alpha) => channel(alpha, 1.0)?,
        None => 1.0,
    };
    match name {
        "rgb" | "rgba" => {
            let [r, g, b] = [0, 1, 2].map(|i| channel(parts[i], 255.0));
            Some(Color::new(r?, g?, b?, alpha))
        }
        // Both are always written as percentages.
        "hsl" | "hsla" if parts[1].ends_with('%') && parts[2].ends_with('%') => {
            let (s, l) = (channel(parts[1], 1.0)?, channel(parts[2], 1.0)?);
            Some(Color::hsl(angle(parts[0])?, s, l, alpha))
        }
        "oklch" => {
            // A percentage is one of 0.4, the bound CSS gives.
            let most = if parts[1].ends_with('%') { 0.4 } else { 1.0 };
            let (l, c) = (channel(parts[0], 1.0)?, channel(parts[1], 1.0)? * most);
            Some(Color::oklch(l, c, angle(parts[2])?, alpha))
        }
        _ => None,
    }
}

/// Three or four values: with commas, or with spaces and a slash before the alpha.
fn parts(inside: &str) -> Option<Vec<&str>> {
    let parts: Vec<&str> = if inside.contains(',') {
        if inside.contains('/') {
            return None;
        }
        inside.split(',').map(str::trim).collect()
    } else {
        let (values, alpha) = match inside.split_once('/') {
            Some((values, alpha)) => (values, Some(alpha.trim())),
            None => (inside, None),
        };
        let values: Vec<&str> = values.split_whitespace().collect();
        if values.len() != 3 || alpha.is_some_and(|a| a.contains(|c: char| c == '/' || c == ' ')) {
            return None;
        }
        values.into_iter().chain(alpha).collect()
    };
    let whole = (3..=4).contains(&parts.len()) && parts.iter().all(|part| !part.is_empty());
    whole.then_some(parts)
}

/// A value as a share of `scale`, or one with a percent sign of the whole.
fn channel(text: &str, scale: f64) -> Option<f64> {
    let (number, scale) = match text.strip_suffix('%') {
        Some(number) => (number, 100.0),
        None => (text, scale),
    };
    // Rust reads more as a number than CSS writes.
    if !number.bytes().all(|b| b.is_ascii_digit() || b == b'.' || b == b'-') {
        return None;
    }
    number.parse::<f64>().ok().map(|v| v / scale)
}

fn angle(text: &str) -> Option<f64> {
    let digits = text.len().checked_sub(3).and_then(|at| text.split_at_checked(at));
    let number = match digits {
        Some((number, unit)) if unit.eq_ignore_ascii_case("deg") => number,
        _ => text,
    };
    let degrees: f64 = number.parse().ok()?;
    degrees.is_finite().then(|| degrees % 360.0 + if degrees < 0.0 { 360.0 } else { 0.0 })
}
