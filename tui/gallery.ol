//! gallery: picking how ohmen looks. `g c` or `:theme` lists the themes
//! (the built-ins, ohmen's palettes, and yours from
//! ~/.config/ohmen/themes) with a miniature of the one selected beside
//! the list, and the whole screen takes it on as the selection moves
//! (Heddle reads the theme from the model before each frame). Enter keeps
//! it, written into config.toml as `theme = "…"`; Esc puts back the one
//! there was.

use heddle { task, focus }
use core.config { config_text_with_value }
use tui.model { Model, Boot, panel_key }
use tui.theme { Palette, PALETTES, BUILT_IN_THEMES, look_of, is_theme }

/// A theme the gallery lists: its setting's name, its title and what it
/// looks like.
share type ThemeEntry = { name: String, title: String, words: String }

/// Every theme there is, the built-ins first, then ohmen's palettes,
/// then `customs`.
share fn theme_entries(customs: [Palette]) -> [ThemeEntry] =
    BUILT_IN_THEMES + map(PALETTES + customs, (palette) => { name: palette.name, title: palette.title, words: palette.words })

/// The gallery opened on the theme in use.
share fn open_gallery(model: Model) -> (Model, [Map]) = {
    let entries = theme_entries(model.custom_themes)
    let at = first(filter(0..len(entries), (index) => entries[index].name == model.theme_name)) ?? 0
    ({ ...model, gallery: { at: at, count: len(entries) } }, [focus("gallery:list")])
}

/// The selection moved `step`: the screen shows that theme now.
share fn move_in_gallery(model: Model, step: Int) -> (Model, [Map]) = {
    if model.gallery == () => return (model, [])
    let at = clamp(model.gallery.at + step, 0, model.gallery.count - 1)
    (previewing({ ...model, gallery: { ...model.gallery, at: at } }), [])
}

// The model drawn in the gallery's selected theme.
fn previewing(model: Model) -> Model = {
    let entry = theme_entries(model.custom_themes)[model.gallery.at]
    if entry.name == model.look.name => model else => { ...model, look: look_of(entry.name, model.custom_themes) }
}

/// Enter, or a click on line `index`: that theme kept, in the model and
/// in config.toml. A click on another line first only previews it.
share fn choose_theme(boot: Boot, model: Model, index: Any) -> (Model, [Map]) = {
    if model.gallery == () => return (model, [])
    if typeof(index) == "Int" && index != model.gallery.at => return (previewing({ ...model, gallery: { ...model.gallery, at: index } }), [])
    let entry = theme_entries(model.custom_themes)[model.gallery.at]
    set_theme(boot, { ...model, gallery: () }, entry.name)
}

/// Esc: the gallery closed, the theme there was put back.
share fn close_gallery(model: Model) -> (Model, [Map]) =
    ({ ...model, gallery: (), look: look_of(model.theme_name, model.custom_themes) }, [focus(home_of(model))])

/// `:theme NAME`: the theme set straight away, or why not.
share fn set_theme(boot: Boot, model: Model, name: String) -> (Model, [Map]) = {
    if !is_theme(name, model.custom_themes) => return ({ ...model, notice: `${name}? the themes are ` + str.join(map(theme_entries(model.custom_themes), (entry) => entry.name), ", ") }, [])
    let chosen = { ...model, theme_name: name, look: look_of(name, model.custom_themes), notice: "Theme: " + name }
    let written = if boot.config_path == () => [] else => [task("config.saved", () => write_theme_setting(boot.config_path, name))]
    (chosen, [focus(home_of(model))] + written)
}

fn write_theme_setting(path: String, name: String) -> Result<(), String> = {
    let text = fs.read_file(path)?
    let changed = config_text_with_value(text, "theme", name)
    if changed == text => Ok(()) else => fs.write_file(path, changed)
}

fn home_of(model: Model) -> String = if model.mode == "system" => "system:page" else if model.mode == "reader" => "reader" else if model.mode == "detail" => "detail" else => panel_key(model.focus)
