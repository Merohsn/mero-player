//! The Sound page: presets, the ten bands, tone, balance and the normaliser.
//! The same rows drive the settings search index and the modified filter.
use super::*;
use crate::player::audio_effects::PRESETS;

impl PlayerView {
    fn sound_preset_button(
        &self,
        name: &str,
        label: gpui::SharedString,
        cx: &Context<Self>,
    ) -> Stateful<Div> {
        let active = self.audio_effects().preset == name;
        let name = name.to_owned();
        text_button(item_id("sound-preset", &name), label, self.palette, active)
            .cursor_pointer()
            .tab_stop(true)
            .on_click(cx.listener(move |v, _, _, cx| {
                let mut next = v.audio_effects();
                next.apply_curve(&name);
                v.change_audio_effects(next, cx);
            }))
    }

    pub(super) fn sound_settings(
        &self,
        entries: &[entries::Entry],
        narrow: bool,
        cx: &Context<Self>,
    ) -> Div {
        let ui = &self.ui;
        let pal = self.palette;
        let current = self.audio_effects();
        let saved: Vec<String> = current.saved.keys().cloned().collect();
        div()
            .flex()
            .flex_col()
            .gap_3()
            .child(
                div()
                    .flex()
                    .flex_wrap()
                    .gap_2()
                    .items_center()
                    .justify_between()
                    .child(heading(ui.label("settings.nav.sound"), pal)),
            )
            .child(
                div()
                    .text_size(px(12.))
                    .text_color(pal.muted)
                    .child(ui.label("settings.sound.description")),
            )
            .child(
                div()
                    .flex()
                    .flex_wrap()
                    .items_center()
                    .gap_1()
                    .children(PRESETS.iter().map(|name| {
                        self.sound_preset_button(
                            name,
                            ui.label(&format!("settings.sound.preset.{name}")),
                            cx,
                        )
                    }))
                    .child(
                        text_button(
                            "sound-save",
                            ui.label("settings.sound.save"),
                            pal,
                            false,
                        )
                        .cursor_pointer()
                        .tab_stop(true)
                        .on_click(cx.listener(|v, _, _, cx| {
                            let mut next = v.audio_effects();
                            next.save_current();
                            v.change_audio_effects(next, cx);
                        })),
                    ),
            )
            .when(!saved.is_empty(), |d| {
                d.child(
                    div()
                        .flex()
                        .flex_wrap()
                        .items_center()
                        .gap_1()
                        .children(saved.into_iter().map(|name| {
                            let remove = name.clone();
                            div()
                                .flex()
                                .items_center()
                                .gap_1()
                                .child(self.sound_preset_button(
                                    &name,
                                    name.clone().into(),
                                    cx,
                                ))
                                .child(
                                    text_button(
                                        item_id("sound-delete", &name),
                                        ui.label("settings.sound.remove"),
                                        pal,
                                        false,
                                    )
                                    .cursor_pointer()
                                    .tab_stop(true)
                                    .on_click(cx.listener(move |v, _, _, cx| {
                                        let mut next = v.audio_effects();
                                        next.delete_saved(&remove);
                                        v.change_audio_effects(next, cx);
                                    })),
                                )
                        })),
                )
            })
            .child(
                div()
                    .flex()
                    .flex_col()
                    .children(
                        entries
                            .iter()
                            .filter(|r| r.section == Section::Sound && r.owner.is_none())
                            .map(|r| self.preference_row(r, narrow, cx)),
                    ),
            )
    }
}
