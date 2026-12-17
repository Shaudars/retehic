//! retehic (Windows edition): a thin native shell around the web UI in `../src`.
//!
//! The UI is plain HTML/JS. Rust only provides what a webview cannot do on its own:
//! native open/save dialogs (plugin), opening links in the default browser (plugin),
//! and reading/writing the investigation `.json` file the user picked.

use std::fs;

/// Reads a UTF-8 text file chosen by the user through the native "open" dialog.
#[tauri::command]
fn read_text_file(path: String) -> Result<String, String> {
    fs::read_to_string(&path).map_err(|e| format!("{path}: {e}"))
}

/// Writes a UTF-8 text file to a path chosen by the user through the native "save" dialog.
#[tauri::command]
fn write_text_file(path: String, contents: String) -> Result<(), String> {
    fs::write(&path, contents).map_err(|e| format!("{path}: {e}"))
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .invoke_handler(tauri::generate_handler![read_text_file, write_text_file])
        .run(tauri::generate_context!())
        .expect("error while running retehic");
}
