//! Ten-band equaliser, tone, balance and a live normaliser, driven through the
//! engine's audio filter chain. Every value here is what the settings page and
//! the in-player panel show; the chain is rebuilt from it on each change.
use anyhow::Result;
use openplayer_backend_mpv::Mpv;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

/// ISO third-octave centres, the ten bands every graphic equaliser shows.
pub(super) const BANDS: [f64; 10] = [
    31., 62., 125., 250., 500., 1000., 2000., 4000., 8000., 16000.,
];
/// Slider keys, in band order. The settings rows send these names as commands.
pub(super) const BAND_KEYS: [&str; 10] = [
    "eq31", "eq62", "eq125", "eq250", "eq500", "eq1k", "eq2k", "eq4k", "eq8k", "eq16k",
];
/// How far a band or a tone control reaches, in dB.
pub(super) const GAIN: i16 = 12;
pub(super) const TONE: i16 = 15;
/// Built-in curves, in the order the panel shows them.
pub(super) const PRESETS: [&str; 6] = ["flat", "rock", "pop", "bass", "vocal", "classical"];

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize, Serialize)]
#[serde(default, rename_all = "camelCase")]
pub(super) struct Curve {
    pub bands: [i16; 10],
    pub bass: i16,
    pub treble: i16,
    pub balance: i16,
    pub normalise: bool,
}

#[derive(Clone, Debug, PartialEq, Deserialize, Serialize)]
#[serde(default, rename_all = "camelCase")]
pub(super) struct AudioEffects {
    pub enabled: bool,
    pub bands: [i16; 10],
    pub bass: i16,
    pub treble: i16,
    pub balance: i16,
    pub normalise: bool,
    /// Name of the curve last applied: one of `PRESETS`, `custom`, or a saved name.
    pub preset: String,
    pub saved: BTreeMap<String, Curve>,
}

impl Default for AudioEffects {
    fn default() -> Self {
        Self {
            enabled: false,
            bands: [0; 10],
            bass: 0,
            treble: 0,
            balance: 0,
            normalise: false,
            preset: "flat".into(),
            saved: BTreeMap::new(),
        }
    }
}

impl AudioEffects {
    pub fn restore(value: Option<&String>) -> Self {
        let mut effects: Self = value
            .and_then(|s| serde_json::from_str(s).ok())
            .unwrap_or_default();
        for band in &mut effects.bands {
            *band = (*band).clamp(-GAIN, GAIN);
        }
        effects.bass = effects.bass.clamp(0, TONE);
        effects.treble = effects.treble.clamp(0, TONE);
        effects.balance = effects.balance.clamp(-100, 100);
        for curve in effects.saved.values_mut() {
            for band in &mut curve.bands {
                *band = (*band).clamp(-GAIN, GAIN);
            }
            curve.bass = curve.bass.clamp(0, TONE);
            curve.treble = curve.treble.clamp(0, TONE);
            curve.balance = curve.balance.clamp(-100, 100);
        }
        if effects.preset.is_empty() {
            effects.preset = "flat".into();
        }
        effects
    }

    pub fn curve(&self) -> Curve {
        Curve {
            bands: self.bands,
            bass: self.bass,
            treble: self.treble,
            balance: self.balance,
            normalise: self.normalise,
        }
    }

    /// The built-in curves, and nothing else. Saved curves are looked up separately.
    pub fn built_in(name: &str) -> Option<Curve> {
        let bands = match name {
            "flat" => [0; 10],
            "rock" => [5, 4, 2, -1, -2, -1, 1, 3, 4, 5],
            "pop" => [-1, 1, 3, 4, 3, 0, -1, -1, 1, 2],
            "bass" => [7, 6, 5, 3, 1, 0, 0, 0, 0, 0],
            "vocal" => [-2, -1, 0, 1, 3, 5, 5, 3, 1, -1],
            "classical" => [4, 3, 2, 1, 0, 0, 0, 1, 2, 3],
            _ => return None,
        };
        Some(Curve {
            bands,
            ..Curve::default()
        })
    }

    /// A curve by name: built-in first, then a saved one.
    pub fn curve_named(&self, name: &str) -> Option<Curve> {
        Self::built_in(name).or_else(|| self.saved.get(name).copied())
    }

    pub fn apply_curve(&mut self, name: &str) {
        if let Some(curve) = self.curve_named(name) {
            self.bands = curve.bands;
            self.bass = curve.bass;
            self.treble = curve.treble;
            self.balance = curve.balance;
            self.normalise = curve.normalise;
            self.preset = name.into();
        }
    }

    /// Manual edits leave the curve unnamed until it matches one again.
    pub fn touch(&mut self) {
        self.preset = if let Some(name) = self.matching_preset() {
            name
        } else {
            "custom".into()
        };
    }

    fn matching_preset(&self) -> Option<String> {
        let curve = self.curve();
        PRESETS
            .iter()
            .find(|name| Self::built_in(name) == Some(curve))
            .map(|name| (*name).to_owned())
            .or_else(|| {
                self.saved
                    .iter()
                    .find(|(_, saved)| **saved == curve)
                    .map(|(name, _)| name.clone())
            })
    }

    /// Store the current curve under a free "My preset N" name.
    pub fn save_current(&mut self) -> String {
        let mut index = 1;
        let name = loop {
            let candidate = format!("My preset {index}");
            if !self.saved.contains_key(&candidate) {
                break candidate;
            }
            index += 1;
        };
        self.saved.insert(name.clone(), self.curve());
        self.preset = name.clone();
        name
    }

    pub fn delete_saved(&mut self, name: &str) {
        if self.saved.remove(name).is_some() && self.preset == name {
            self.preset = "custom".into();
        }
    }

    fn neutral(&self) -> bool {
        self.bands == [0; 10] && self.bass == 0 && self.treble == 0 && self.balance == 0 && !self.normalise
    }

    /// The engine filter chain, or `None` when it would change nothing.
    pub fn chain(&self) -> Option<String> {
        if !self.enabled || self.neutral() {
            return None;
        }
        let mut filters: Vec<String> = Vec::new();
        for (index, band) in self.bands.iter().enumerate() {
            if *band != 0 {
                filters.push(format!(
                    "equalizer=f={}:width_type=o:width=1:g={band}",
                    BANDS[index]
                ));
            }
        }
        if self.bass != 0 {
            filters.push(format!(
                "bass=g={}:f=100:width_type=o:width=1",
                self.bass
            ));
        }
        if self.treble != 0 {
            filters.push(format!(
                "treble=g={}:f=8000:width_type=o:width=1",
                self.treble
            ));
        }
        if self.balance != 0 {
            // Attenuate one side; never cross-feed, so the stereo image holds.
            let left = if self.balance < 0 {
                (100 + self.balance) as f64 / 100.
            } else {
                1.
            };
            let right = if self.balance > 0 {
                (100 - self.balance) as f64 / 100.
            } else {
                1.
            };
            filters.push("aformat=channel_layouts=stereo".into());
            filters.push(format!("pan=stereo|c0={left:.2}*c0|c1={right:.2}*c1"));
        }
        if self.normalise {
            filters.push("dynaudnorm=f=250:g=15".into());
        }
        (!filters.is_empty()).then(|| format!("lavfi=[{}]", filters.join(",")))
    }

    fn apply(&self, mpv: &Mpv, prev: &Self) -> Result<()> {
        let next = self.chain();
        if next != prev.chain() {
            mpv.set_property("af", next.unwrap_or_default().as_str())?;
        }
        Ok(())
    }

    pub fn apply_changes(&self, mpv: &Mpv, prev: &Self) -> Result<()> {
        if let Err(error) = self.apply(mpv, prev) {
            let _ = prev.apply(mpv, self);
            return Err(error);
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn presets_and_saved_curves_round_trip() -> Result<()> {
        let mut effects = AudioEffects::restore(Some(
            &r#"{"enabled":true,"bands":[99,-99,0,0,0,0,0,0,0,0],"bass":40,"balance":-400}"#
                .to_string(),
        ));
        assert_eq!(effects.bands[0], GAIN);
        assert_eq!(effects.bands[1], -GAIN);
        assert_eq!(effects.bass, TONE);
        assert_eq!(effects.balance, -100);
        effects.apply_curve("rock");
        assert_eq!(effects.preset, "rock");
        assert_eq!(effects.bands[0], 5);
        assert_eq!(effects, AudioEffects::restore(Some(&serde_json::to_string(&effects)?)));
        let name = effects.save_current();
        assert_eq!(name, "My preset 1");
        effects.bands[0] = 1;
        effects.touch();
        assert_eq!(effects.preset, "custom");
        effects.apply_curve(&name);
        assert_eq!(effects.bands[0], 5);
        effects.delete_saved(&name);
        assert!(effects.saved.is_empty());
        Ok(())
    }

    #[test]
    fn the_chain_is_empty_until_something_is_asked_for() {
        let mut effects = AudioEffects::default();
        assert!(effects.chain().is_none());
        effects.enabled = true;
        assert!(effects.chain().is_none());
        effects.bands[0] = 6;
        let chain = effects.chain().unwrap();
        assert_eq!(chain, "lavfi=[equalizer=f=31:width_type=o:width=1:g=6]");
        effects.balance = -40;
        let chain = effects.chain().unwrap();
        assert!(chain.contains("pan=stereo|c0=0.60*c0|c1=1.00*c1"), "{chain}");
        assert!(chain.contains("aformat=channel_layouts=stereo"));
        effects.enabled = false;
        assert!(effects.chain().is_none());
    }

    #[test]
    fn the_engine_accepts_the_chain_and_clears_it() -> Result<()> {
        let mpv = openplayer_backend_mpv::create_player()?;
        let mut effects = AudioEffects {
            enabled: true,
            ..AudioEffects::default()
        };
        effects.apply_curve("bass");
        effects.normalise = true;
        effects.balance = 25;
        effects.apply_changes(&mpv, &AudioEffects::default())?;
        let chain = mpv.get_property::<String>("af")?;
        assert!(chain.contains("equalizer"), "{chain}");
        assert!(chain.contains("dynaudnorm"), "{chain}");
        assert!(chain.contains("pan"), "{chain}");
        AudioEffects::default().apply_changes(&mpv, &effects)?;
        assert_eq!(mpv.get_property::<String>("af")?, "");
        Ok(())
    }
}
