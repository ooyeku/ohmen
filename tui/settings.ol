//! settings: changing config.toml from inside ohmen. The file is read,
//! the lines that change are replaced and the rest (comments, blanks,
//! other settings) kept; a text that would not read back is not written.

use heddle { task }
use core.config { DEFAULT_CONFIG_TEXT, config_from_text }
use tui.model { Boot }

/// The write of `change` (the file's text to the new text), answered as
/// `config.saved`; nothing when there is no file to keep settings in.
share fn settings_effect(boot: Boot, change: (String) -> String) -> [Map] =
    if boot.config_path == () => [] else => [task("config.saved", () => change_settings(boot.config_path, change))]

fn change_settings(path: String, change: (String) -> String) -> Result<(), String> = {
    let is_there = fs.exists(path)
    let text = if is_there => fs.read_file(path)? else => DEFAULT_CONFIG_TEXT
    let changed = change(text)
    if is_there && changed == text => return Ok(())
    config_from_text(changed)?
    if !is_there => { fs.create_dir_all(fs.dirname(path))? }
    fs.write_file(path, changed)
}
