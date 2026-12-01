use flutter_rust_bridge::frb;

use crate::api::types::*;
use crate::engine::health;

/// Decodes a Bluetooth Heart Rate Measurement notification (0x2A37).
#[frb(sync)]
pub fn parse_heart_rate_measurement(data: Vec<u8>) -> Option<HeartRateReading> {
    health::parse_hr_measurement(&data)
}

/// Age-predicted maximum heart rate.
#[frb(sync)]
pub fn max_heart_rate(age: u32) -> u16 {
    health::max_heart_rate(age)
}

/// Heart-rate zone 1..=5.
#[frb(sync)]
pub fn heart_rate_zone(bpm: u16, max_hr: u16) -> u8 {
    health::hr_zone(bpm, max_hr)
}

/// Statistics for timestamped samples. `timestamps_ms` and `bpm` must have
/// the same length.
#[frb(sync)]
pub fn analyze_heart_rate(timestamps_ms: Vec<i64>, bpm: Vec<u16>, max_hr: u16) -> HeartRateStats {
    let samples: Vec<(i64, u16)> = timestamps_ms.into_iter().zip(bpm).collect();
    health::analyze_heart_rate(&samples, max_hr)
}

#[frb(sync)]
pub fn estimate_calories(input: CalorieInput) -> f32 {
    health::estimate_calories(&input)
}

#[frb(sync)]
pub fn compute_readiness(input: ReadinessInput) -> Readiness {
    health::readiness(&input)
}
