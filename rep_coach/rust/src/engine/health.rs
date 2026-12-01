//! Wearable and health maths: Bluetooth heart-rate decoding, heart-rate
//! zones, training load, calorie estimates and a daily readiness score.

use super::i18n::{tr_s, trf};
use crate::api::types::{
    CalorieInput, HeartRateReading, HeartRateStats, Readiness, ReadinessInput, ReadinessLevel, Sex,
};

/// Decodes a Heart Rate Measurement notification (Bluetooth GATT
/// characteristic 0x2A37), as sent by chest straps, arm bands and watches
/// that broadcast heart rate.
pub fn parse_hr_measurement(data: &[u8]) -> Option<HeartRateReading> {
    let (&flags, rest) = data.split_first()?;
    let wide = flags & 0x01 != 0;
    let contact_supported = flags & 0x04 != 0;
    let contact_detected = flags & 0x02 != 0;
    let has_energy = flags & 0x08 != 0;
    let has_rr = flags & 0x10 != 0;

    let mut i = 0usize;
    let u16_at =
        |i: usize| -> Option<u16> { Some(u16::from_le_bytes([*rest.get(i)?, *rest.get(i + 1)?])) };
    let bpm = if wide {
        let v = u16_at(i)?;
        i += 2;
        v
    } else {
        let v = *rest.get(i)? as u16;
        i += 1;
        v
    };
    let energy_kj = if has_energy {
        let v = u16_at(i)?;
        i += 2;
        Some(v)
    } else {
        None
    };
    let mut rr_intervals_ms = Vec::new();
    if has_rr {
        while let Some(v) = u16_at(i) {
            // Units of 1/1024 s.
            rr_intervals_ms.push(v as f32 * 1000.0 / 1024.0);
            i += 2;
        }
    }
    Some(HeartRateReading {
        bpm,
        contact: contact_supported.then_some(contact_detected),
        energy_kj,
        rr_intervals_ms,
    })
}

/// Age-predicted maximum heart rate (Tanaka et al., 2001).
pub fn max_heart_rate(age: u32) -> u16 {
    (208.0 - 0.7 * age.min(110) as f32).round() as u16
}

/// Heart-rate zone 1..=5 by percentage of maximum heart rate
/// (<60, 60-70, 70-80, 80-90, ≥90 %).
pub fn hr_zone(bpm: u16, max_hr: u16) -> u8 {
    if max_hr == 0 {
        return 1;
    }
    let pct = bpm as f32 / max_hr as f32;
    match pct {
        p if p < 0.6 => 1,
        p if p < 0.7 => 2,
        p if p < 0.8 => 3,
        p if p < 0.9 => 4,
        _ => 5,
    }
}

/// Summarises timestamped heart-rate samples `(ms, bpm)`. Gaps longer than
/// 5 s (sensor dropouts) are not counted as time in zone.
pub fn analyze_heart_rate(samples: &[(i64, u16)], max_hr: u16) -> HeartRateStats {
    let mut zone_ms = vec![0u32; 5];
    let valid: Vec<(i64, u16)> = samples
        .iter()
        .copied()
        .filter(|s| s.1 > 25 && s.1 < 250)
        .collect();
    if valid.is_empty() {
        return HeartRateStats {
            average_bpm: 0.0,
            max_bpm: 0,
            min_bpm: 0,
            zone_ms,
            training_load: 0.0,
            samples: 0,
        };
    }
    let mut weighted = 0.0f64;
    let mut total = 0i64;
    for w in valid.windows(2) {
        let dt = (w[1].0 - w[0].0).clamp(0, 5000);
        if dt == 0 {
            continue;
        }
        weighted += w[0].1 as f64 * dt as f64;
        total += dt;
        zone_ms[(hr_zone(w[0].1, max_hr) - 1) as usize] += dt as u32;
    }
    let average_bpm = if total > 0 {
        (weighted / total as f64) as f32
    } else {
        valid.iter().map(|s| s.1 as f32).sum::<f32>() / valid.len() as f32
    };
    let training_load = zone_ms
        .iter()
        .enumerate()
        .map(|(z, ms)| (z as f32 + 1.0) * *ms as f32 / 60_000.0)
        .sum();
    HeartRateStats {
        average_bpm,
        max_bpm: valid.iter().map(|s| s.1).max().unwrap_or(0),
        min_bpm: valid.iter().map(|s| s.1).min().unwrap_or(0),
        zone_ms,
        training_load,
        samples: valid.len() as u32,
    }
}

/// Estimated active calories (kcal). Uses the heart-rate formula of Keytel
/// et al. (2005) when an average heart rate is known, otherwise MET × weight
/// × time.
pub fn estimate_calories(input: &CalorieInput) -> f32 {
    let minutes = input.active_ms as f32 / 60_000.0;
    let weight = input.weight_kg.clamp(25.0, 300.0);
    let age = input.age.clamp(10, 100) as f32;
    let by_met = input.met.max(1.0) * weight * minutes / 60.0;
    let by_hr = input.average_bpm.filter(|hr| *hr >= 90.0).map(|hr| {
        let per_min = match input.sex {
            Sex::Male => (-55.0969 + 0.6309 * hr + 0.1988 * weight + 0.2017 * age) / 4.184,
            Sex::Female => (-20.4022 + 0.4472 * hr - 0.1263 * weight + 0.074 * age) / 4.184,
            Sex::Unspecified => {
                let m = (-55.0969 + 0.6309 * hr + 0.1988 * weight + 0.2017 * age) / 4.184;
                let f = (-20.4022 + 0.4472 * hr - 0.1263 * weight + 0.074 * age) / 4.184;
                (m + f) / 2.0
            }
        };
        per_min.max(0.0) * minutes
    });
    by_hr.unwrap_or(by_met).max(0.0)
}

/// Daily readiness from wearable data: sleep, resting heart rate and HRV
/// compared with your own baseline, plus recent training load.
pub fn readiness(input: &ReadinessInput) -> Readiness {
    let mut score: i32 = 70;
    let mut factors = Vec::new();
    let mut data_points = 0;

    if let Some(sleep) = input.sleep_hours.filter(|h| *h > 0.0) {
        data_points += 1;
        let (delta, text) = match sleep {
            h if h >= 7.5 => (12, trf("Great sleep ({0} h)", &[format!("{h:.1}")])),
            h if h >= 6.5 => (5, trf("Decent sleep ({0} h)", &[format!("{h:.1}")])),
            h if h >= 5.5 => (-8, trf("Short sleep ({0} h)", &[format!("{h:.1}")])),
            h => (-18, trf("Very little sleep ({0} h)", &[format!("{h:.1}")])),
        };
        score += delta;
        factors.push(text);
    }
    if let (Some(rhr), Some(base)) = (input.resting_hr, input.resting_hr_baseline) {
        data_points += 1;
        let diff = rhr - base;
        let (delta, text) = match diff {
            d if d <= -2.0 => (
                6,
                trf(
                    "Resting heart rate {0} bpm, below your usual",
                    &[format!("{rhr:.0}")],
                ),
            ),
            d if d <= 2.0 => (
                0,
                trf(
                    "Resting heart rate {0} bpm, normal for you",
                    &[format!("{rhr:.0}")],
                ),
            ),
            d if d <= 5.0 => (
                -8,
                trf(
                    "Resting heart rate {0} bpm, slightly elevated",
                    &[format!("{rhr:.0}")],
                ),
            ),
            _ => (
                -15,
                trf(
                    "Resting heart rate {0} bpm, well above your usual",
                    &[format!("{rhr:.0}")],
                ),
            ),
        };
        score += delta;
        factors.push(text);
    }
    if let (Some(hrv), Some(base)) = (input.hrv_ms, input.hrv_baseline_ms.filter(|b| *b > 0.0)) {
        data_points += 1;
        let ratio = hrv / base;
        let (delta, text) = match ratio {
            r if r >= 1.05 => (
                10,
                trf("HRV {0} ms, above your baseline", &[format!("{hrv:.0}")]),
            ),
            r if r >= 0.95 => (
                3,
                trf("HRV {0} ms, at your baseline", &[format!("{hrv:.0}")]),
            ),
            r if r >= 0.85 => (-8, trf("HRV {0} ms, a little low", &[format!("{hrv:.0}")])),
            _ => (
                -15,
                trf(
                    "HRV {0} ms, well below your baseline",
                    &[format!("{hrv:.0}")],
                ),
            ),
        };
        score += delta;
        factors.push(text);
    }
    if input.load_28d_weekly_avg > 0.0 {
        let acwr = input.load_7d / input.load_28d_weekly_avg;
        let (delta, text) = match acwr {
            r if r > 1.5 => (-12, tr_s("Training load spiked this week")),
            r if r > 1.3 => (-5, tr_s("Training load is climbing fast")),
            r if r >= 0.8 => (3, tr_s("Training load is in the sweet spot")),
            _ => (0, tr_s("Lighter training week")),
        };
        score += delta;
        factors.push(text);
    }

    if data_points == 0 {
        return Readiness {
            score: 0,
            level: ReadinessLevel::Unknown,
            headline: tr_s("Connect a wearable"),
            advice: tr_s("Link Apple Health or Health Connect to get a daily readiness score from your sleep, resting heart rate and HRV."),
            factors,
        };
    }

    let score = score.clamp(5, 100) as u8;
    let (level, headline, advice) = match score {
        s if s >= 75 => (
            ReadinessLevel::Push,
            "Ready to push",
            "You're well recovered. Go for a PR or add an extra set today.",
        ),
        s if s >= 50 => (
            ReadinessLevel::Steady,
            "Train normally",
            "Solid day for your usual workout. Focus on clean reps.",
        ),
        _ => (
            ReadinessLevel::Recover,
            "Take it easy",
            "Your body is still recovering. Try mobility, a plank or a short, light session.",
        ),
    };
    Readiness {
        score,
        level,
        headline: tr_s(headline),
        advice: tr_s(advice),
        factors,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_8bit_heart_rate() {
        let r = parse_hr_measurement(&[0x00, 72]).unwrap();
        assert_eq!(r.bpm, 72);
        assert_eq!(r.contact, None);
        assert!(r.rr_intervals_ms.is_empty());
    }

    #[test]
    fn parses_16bit_with_contact_energy_and_rr() {
        // flags: 16-bit HR | contact supported+detected | energy | RR
        let data = [0x1F, 0x2C, 0x01, 0x10, 0x00, 0x00, 0x04, 0x00, 0x02];
        let r = parse_hr_measurement(&data).unwrap();
        assert_eq!(r.bpm, 300);
        assert_eq!(r.contact, Some(true));
        assert_eq!(r.energy_kj, Some(16));
        assert_eq!(r.rr_intervals_ms, vec![1000.0, 500.0]);
    }

    #[test]
    fn rejects_truncated_packets() {
        assert!(parse_hr_measurement(&[]).is_none());
        assert!(parse_hr_measurement(&[0x01, 0x50]).is_none());
        assert!(parse_hr_measurement(&[0x08, 0x50, 0x01]).is_none());
    }

    #[test]
    fn zones_and_max_hr() {
        assert_eq!(max_heart_rate(30), 187);
        assert_eq!(hr_zone(100, 200), 1);
        assert_eq!(hr_zone(130, 200), 2);
        assert_eq!(hr_zone(150, 200), 3);
        assert_eq!(hr_zone(170, 200), 4);
        assert_eq!(hr_zone(190, 200), 5);
    }

    #[test]
    fn heart_rate_stats() {
        // 2 minutes at 150 bpm (zone 3 of 200), sampled every second.
        let samples: Vec<(i64, u16)> = (0..=120).map(|s| (s * 1000, 150)).collect();
        let s = analyze_heart_rate(&samples, 200);
        assert!((s.average_bpm - 150.0).abs() < 0.01);
        assert_eq!(s.zone_ms[2], 120_000);
        assert!((s.training_load - 6.0).abs() < 0.01);
        // A long sensor dropout isn't counted.
        let gappy = [(0, 120), (60_000, 120)];
        assert_eq!(
            analyze_heart_rate(&gappy, 200).zone_ms.iter().sum::<u32>(),
            5000
        );
        assert_eq!(analyze_heart_rate(&[], 200).samples, 0);
    }

    #[test]
    fn calories_met_and_heart_rate() {
        let base = CalorieInput {
            met: 8.0,
            active_ms: 30 * 60_000,
            weight_kg: 70.0,
            age: 30,
            sex: Sex::Male,
            average_bpm: None,
        };
        // 8 MET × 70 kg × 0.5 h = 280 kcal.
        assert!((estimate_calories(&base) - 280.0).abs() < 0.5);
        let with_hr = CalorieInput {
            average_bpm: Some(150.0),
            ..base.clone()
        };
        let kcal = estimate_calories(&with_hr);
        assert!(kcal > 300.0 && kcal < 450.0, "{kcal}");
        // Low heart rate falls back to METs.
        let low = CalorieInput {
            average_bpm: Some(70.0),
            ..base
        };
        assert!((estimate_calories(&low) - 280.0).abs() < 0.5);
    }

    #[test]
    fn readiness_levels() {
        let empty = ReadinessInput {
            resting_hr: None,
            resting_hr_baseline: None,
            hrv_ms: None,
            hrv_baseline_ms: None,
            sleep_hours: None,
            load_7d: 0.0,
            load_28d_weekly_avg: 0.0,
        };
        assert_eq!(readiness(&empty).level, ReadinessLevel::Unknown);

        let fresh = ReadinessInput {
            resting_hr: Some(52.0),
            resting_hr_baseline: Some(56.0),
            hrv_ms: Some(75.0),
            hrv_baseline_ms: Some(65.0),
            sleep_hours: Some(8.2),
            ..empty.clone()
        };
        let r = readiness(&fresh);
        assert_eq!(r.level, ReadinessLevel::Push, "{r:?}");
        assert_eq!(r.factors.len(), 3);

        let wrecked = ReadinessInput {
            resting_hr: Some(64.0),
            resting_hr_baseline: Some(56.0),
            hrv_ms: Some(40.0),
            hrv_baseline_ms: Some(65.0),
            sleep_hours: Some(4.5),
            load_7d: 300.0,
            load_28d_weekly_avg: 150.0,
        };
        let r = readiness(&wrecked);
        assert_eq!(r.level, ReadinessLevel::Recover, "{r:?}");
        assert!(r.score < 50);
    }
}
