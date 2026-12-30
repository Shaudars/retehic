//! retehic (Windows edition): a thin native shell around the web UI in `../src`.
//!
//! Provides native open/save dialogs, browser link opening, non-blocking `.osint.json` I/O,
//! and a zero-terminal GitHub Release self-updater supporting both NSIS-installed and portable builds.

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::fs;
use std::io::{Read, Write};
use std::path::PathBuf;
use std::process::Command;
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tauri::Emitter;

#[cfg(windows)]
use std::os::windows::process::CommandExt;

const GITHUB_REPO: &str = "Shaudars/retehic";
#[cfg(windows)]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

#[derive(Deserialize)]
struct LatestAsset {
    url: String,
    sha256: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct LatestManifest {
    version: String,
    #[serde(default)]
    tag: String,
    published_at: Option<String>,
    commit: Option<String>,
    notes: Option<String>,
    html_url: Option<String>,
    windows_installer: Option<LatestAsset>,
    windows_portable: Option<LatestAsset>,
}

#[derive(Deserialize)]
struct GitHubAsset {
    name: String,
    browser_download_url: String,
}

#[derive(Deserialize)]
struct GitHubRelease {
    tag_name: String,
    name: Option<String>,
    body: Option<String>,
    html_url: Option<String>,
    published_at: Option<String>,
    draft: Option<bool>,
    assets: Option<Vec<GitHubAsset>>,
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct UpdateCheckResult {
    current_version: String,
    install_mode: String,
    available: bool,
    version: Option<String>,
    tag: Option<String>,
    notes: Option<String>,
    published_at: Option<String>,
    commit: Option<String>,
    release_page_url: Option<String>,
    download_url: Option<String>,
    sha256: Option<String>,
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct UpdateProgressPayload {
    percent: u8,
    stage: &'static str,
}

fn pending_session_path() -> PathBuf {
    std::env::temp_dir().join("retehic-pending-update-session.osint.json")
}

fn detect_is_installed() -> bool {
    std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(|d| d.join("uninstall.exe").exists()))
        .unwrap_or(false)
}

fn parse_semver_parts(raw: &str) -> Vec<u64> {
    let trimmed = raw.trim();
    let no_v = trimmed
        .strip_prefix('v')
        .or_else(|| trimmed.strip_prefix('V'))
        .unwrap_or(trimmed);
    let core = no_v.split('-').next().unwrap_or(no_v);
    core.split('.')
        .map(|s| s.parse::<u64>().unwrap_or(0))
        .collect()
}

fn is_newer_version(remote: &str, local: &str) -> bool {
    let r = parse_semver_parts(remote);
    let l = parse_semver_parts(local);
    let len = r.len().max(l.len()).max(3);
    for i in 0..len {
        let rv = r.get(i).copied().unwrap_or(0);
        let lv = l.get(i).copied().unwrap_or(0);
        if rv != lv {
            return rv > lv;
        }
    }
    false
}

fn summarize_notes(raw: &str) -> String {
    for line in raw.lines() {
        let t = line.trim();
        if t.is_empty()
            || t.starts_with('>')
            || t.starts_with("**macOS")
            || t.starts_with("**Windows")
        {
            continue;
        }
        let clean = t.replace("**", "").replace('`', "");
        let mut chars = clean.chars();
        let taken: String = chars.by_ref().take(160).collect();
        return if chars.next().is_some() {
            format!("{taken}…")
        } else {
            taken
        };
    }
    "New release available on GitHub.".to_string()
}

fn http_client(timeout_secs: u64) -> Result<reqwest::blocking::Client, String> {
    reqwest::blocking::Client::builder()
        .user_agent("retehic-windows-updater/1.0")
        .timeout(Duration::from_secs(timeout_secs))
        .build()
        .map_err(|e| format!("HTTP client error: {e}"))
}

/// Reads a UTF-8 text file chosen by the user through the native "open" dialog
/// on Tauri's blocking worker pool so large `.osint.json` files never stall the UI thread.
#[tauri::command]
async fn read_text_file(path: String) -> Result<String, String> {
    tauri::async_runtime::spawn_blocking(move || {
        fs::read_to_string(&path).map_err(|e| format!("{path}: {e}"))
    })
    .await
    .map_err(|e| e.to_string())
    .and_then(|r| r)
}

/// Writes a UTF-8 text file to a path chosen by the user through the native "save" dialog
/// on Tauri's blocking worker pool so large `.osint.json` exports never stall the UI thread.
#[tauri::command]
async fn write_text_file(path: String, contents: String) -> Result<(), String> {
    tauri::async_runtime::spawn_blocking(move || {
        fs::write(&path, contents).map_err(|e| format!("{path}: {e}"))
    })
    .await
    .map_err(|e| e.to_string())
    .and_then(|r| r)
}

/// Returns and clears any workspace snapshot saved immediately prior to an in-app self-update.
#[tauri::command]
async fn consume_pending_update_session() -> Result<Option<String>, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let p = pending_session_path();
        if !p.exists() {
            return Ok(None);
        }
        let data = fs::read_to_string(&p).ok();
        let _ = fs::remove_file(&p);
        Ok(data)
    })
    .await
    .map_err(|e| e.to_string())
    .and_then(|r| r)
}

/// Checks GitHub Releases (`latest.json` first, falling back to the GitHub REST API) for a newer version.
#[tauri::command]
async fn check_for_updates(app: tauri::AppHandle) -> Result<UpdateCheckResult, String> {
    let current_version = app.package_info().version.to_string();
    tauri::async_runtime::spawn_blocking(move || {
        let is_installed = detect_is_installed();
        let install_mode = if is_installed { "installer" } else { "portable" }.to_string();
        let client = http_client(14)?;

        let unix_secs = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_secs())
            .unwrap_or(0);
        let manifest_url = format!(
            "https://github.com/{GITHUB_REPO}/releases/latest/download/latest.json?t={unix_secs}"
        );

        if let Ok(resp) = client
            .get(&manifest_url)
            .header("Accept", "application/json")
            .send()
        {
            if resp.status().is_success() {
                if let Ok(manifest) = resp.json::<LatestManifest>() {
                    if !is_newer_version(&manifest.version, &current_version) {
                        return Ok(UpdateCheckResult {
                            current_version,
                            install_mode,
                            available: false,
                            version: None,
                            tag: None,
                            notes: None,
                            published_at: None,
                            commit: None,
                            release_page_url: None,
                            download_url: None,
                            sha256: None,
                        });
                    }

                    let chosen = if is_installed {
                        manifest
                            .windows_installer
                            .as_ref()
                            .or(manifest.windows_portable.as_ref())
                    } else {
                        manifest
                            .windows_portable
                            .as_ref()
                            .or(manifest.windows_installer.as_ref())
                    };

                    if let Some(asset) = chosen {
                        if !asset.url.is_empty() {
                            let tag = if manifest.tag.is_empty() {
                                format!("v{}", manifest.version)
                            } else {
                                manifest.tag
                            };
                            let html = manifest.html_url.unwrap_or_else(|| {
                                format!("https://github.com/{GITHUB_REPO}/releases/latest")
                            });
                            return Ok(UpdateCheckResult {
                                current_version,
                                install_mode,
                                available: true,
                                version: Some(manifest.version),
                                tag: Some(tag),
                                notes: Some(manifest.notes.unwrap_or_default().trim().to_string()),
                                published_at: manifest.published_at,
                                commit: manifest.commit,
                                release_page_url: Some(html),
                                download_url: Some(asset.url.clone()),
                                sha256: asset.sha256.clone(),
                            });
                        }
                    }
                }
            }
        }

        // Fallback to GitHub Releases REST API (supports manual GitHub releases without latest.json)
        let api_url = format!("https://api.github.com/repos/{GITHUB_REPO}/releases/latest");
        let resp = client
            .get(&api_url)
            .header("Accept", "application/vnd.github+json")
            .send()
            .map_err(|e| format!("Could not reach GitHub Releases: {e}"))?;

        if resp.status().as_u16() == 404 {
            return Ok(UpdateCheckResult {
                current_version,
                install_mode,
                available: false,
                version: None,
                tag: None,
                notes: None,
                published_at: None,
                commit: None,
                release_page_url: None,
                download_url: None,
                sha256: None,
            });
        }
        if !resp.status().is_success() {
            return Err(format!("GitHub update check returned HTTP {}", resp.status()));
        }

        let release = resp
            .json::<GitHubRelease>()
            .map_err(|e| format!("Invalid GitHub release payload: {e}"))?;

        if release.draft.unwrap_or(false) {
            return Ok(UpdateCheckResult {
                current_version,
                install_mode,
                available: false,
                version: None,
                tag: None,
                notes: None,
                published_at: None,
                commit: None,
                release_page_url: None,
                download_url: None,
                sha256: None,
            });
        }

        let remote_ver = release
            .tag_name
            .strip_prefix('v')
            .or_else(|| release.tag_name.strip_prefix('V'))
            .unwrap_or(&release.tag_name)
            .to_string();

        if !is_newer_version(&remote_ver, &current_version) {
            return Ok(UpdateCheckResult {
                current_version,
                install_mode,
                available: false,
                version: None,
                tag: None,
                notes: None,
                published_at: None,
                commit: None,
                release_page_url: None,
                download_url: None,
                sha256: None,
            });
        }

        let assets = release.assets.unwrap_or_default();
        let wanted_needle = if is_installed { "setup" } else { "portable" };
        let picked = assets
            .iter()
            .find(|a| {
                let n = a.name.to_ascii_lowercase();
                n.ends_with(".exe") && n.contains(wanted_needle)
            })
            .or_else(|| {
                assets
                    .iter()
                    .find(|a| a.name.to_ascii_lowercase().ends_with(".exe"))
            });

        let Some(asset) = picked else {
            return Ok(UpdateCheckResult {
                current_version,
                install_mode,
                available: false,
                version: None,
                tag: None,
                notes: None,
                published_at: None,
                commit: None,
                release_page_url: None,
                download_url: None,
                sha256: None,
            });
        };

        let raw_notes = release
            .body
            .as_deref()
            .or(release.name.as_deref())
            .unwrap_or("");
        let html = release
            .html_url
            .unwrap_or_else(|| format!("https://github.com/{GITHUB_REPO}/releases/latest"));

        Ok(UpdateCheckResult {
            current_version,
            install_mode,
            available: true,
            version: Some(remote_ver),
            tag: Some(release.tag_name),
            notes: Some(summarize_notes(raw_notes)),
            published_at: release.published_at,
            commit: None,
            release_page_url: Some(html),
            download_url: Some(asset.browser_download_url.clone()),
            sha256: None,
        })
    })
    .await
    .map_err(|e| e.to_string())
    .and_then(|r| r)
}

/// Downloads, SHA-256-verifies, and applies the Windows update (silent NSIS upgrade or portable binary swap),
/// preserving the user's open investigation across automatic relaunch.
#[tauri::command]
async fn install_update(
    app: tauri::AppHandle,
    download_url: String,
    expected_sha256: Option<String>,
    session_json: Option<String>,
) -> Result<(), String> {
    let allowed_prefix = format!("https://github.com/{GITHUB_REPO}/releases/download/");
    if !download_url.starts_with(&allowed_prefix) {
        return Err("Refusing update download from untrusted origin.".to_string());
    }

    let app_for_progress = app.clone();
    tauri::async_runtime::spawn_blocking(move || {
        let current_exe =
            std::env::current_exe().map_err(|e| format!("Cannot locate running executable: {e}"))?;
        let is_installed = detect_is_installed() || download_url.to_ascii_lowercase().contains("setup.exe");
        let pid = std::process::id();

        let stage_dir = std::env::temp_dir().join(format!("retehic-win-update-{pid}"));
        let _ = fs::remove_dir_all(&stage_dir);
        fs::create_dir_all(&stage_dir)
            .map_err(|e| format!("Cannot create staging folder: {e}"))?;

        let pkg_filename = if is_installed {
            "retehic-windows-setup.exe"
        } else {
            "retehic-windows-portable.exe"
        };
        let pkg_path = stage_dir.join(pkg_filename);

        let _ = app_for_progress.emit(
            "retehic://update-progress",
            UpdateProgressPayload {
                percent: 0,
                stage: "downloading",
            },
        );

        let client = http_client(300)?;
        let mut resp = client
            .get(&download_url)
            .send()
            .map_err(|e| format!("Download failed: {e}"))?;

        if !resp.status().is_success() {
            let _ = fs::remove_dir_all(&stage_dir);
            return Err(format!("Download failed with HTTP {}", resp.status()));
        }

        let total = resp.content_length().unwrap_or(0);
        let mut out_file =
            fs::File::create(&pkg_path).map_err(|e| format!("Cannot write update file: {e}"))?;
        let mut hasher = Sha256::new();
        let mut downloaded: u64 = 0;
        let mut last_pct: u8 = 0;
        let mut header_bytes: Vec<u8> = Vec::with_capacity(2);
        let mut buf = [0u8; 32 * 1024];

        loop {
            let n = resp
                .read(&mut buf)
                .map_err(|e| format!("Network stream interrupted: {e}"))?;
            if n == 0 {
                break;
            }
            if header_bytes.len() < 2 {
                let need = (2 - header_bytes.len()).min(n);
                header_bytes.extend_from_slice(&buf[..need]);
            }
            out_file
                .write_all(&buf[..n])
                .map_err(|e| format!("Disk write error: {e}"))?;
            hasher.update(&buf[..n]);
            downloaded += n as u64;

            if total > 0 {
                let pct = ((downloaded.saturating_mul(100)) / total).min(100) as u8;
                if pct != last_pct {
                    last_pct = pct;
                    let _ = app_for_progress.emit(
                        "retehic://update-progress",
                        UpdateProgressPayload {
                            percent: pct,
                            stage: "downloading",
                        },
                    );
                }
            }
        }

        out_file.flush().map_err(|e| e.to_string())?;
        drop(out_file);

        if header_bytes.as_slice() != b"MZ" {
            let _ = fs::remove_dir_all(&stage_dir);
            return Err("Downloaded file is not a valid Windows executable.".to_string());
        }

        let _ = app_for_progress.emit(
            "retehic://update-progress",
            UpdateProgressPayload {
                percent: 100,
                stage: "verifying",
            },
        );

        if let Some(expected) = expected_sha256 {
            let exp_clean = expected.trim();
            if !exp_clean.is_empty() {
                let actual_hex: String = hasher
                    .finalize()
                    .iter()
                    .map(|b| format!("{b:02x}"))
                    .collect();
                if !actual_hex.eq_ignore_ascii_case(exp_clean) {
                    let _ = fs::remove_dir_all(&stage_dir);
                    return Err("SHA-256 checksum mismatch for downloaded Windows update.".to_string());
                }
            }
        }

        if let Some(json) = session_json {
            if !json.is_empty() {
                let _ = fs::write(pending_session_path(), json);
            }
        }

        let _ = app_for_progress.emit(
            "retehic://update-progress",
            UpdateProgressPayload {
                percent: 100,
                stage: "installing",
            },
        );

        let ps_script = r#"$ErrorActionPreference = 'SilentlyContinue'
$targetPid = [int]$env:RETEHIC_PID
for ($i = 0; $i -lt 150; $i++) {
  if (-not (Get-Process -Id $targetPid -ErrorAction SilentlyContinue)) { break }
  Start-Sleep -Milliseconds 100
}
Start-Sleep -Milliseconds 250

if ($env:RETEHIC_MODE -eq 'installer') {
  Start-Process -FilePath $env:RETEHIC_PKG_EXE -ArgumentList '/S' -Wait
  if (Test-Path -LiteralPath $env:RETEHIC_CUR_EXE) {
    Start-Process -FilePath $env:RETEHIC_CUR_EXE
  }
} else {
  $bak = "$($env:RETEHIC_CUR_EXE).old"
  Remove-Item -LiteralPath $bak -Force
  Move-Item -LiteralPath $env:RETEHIC_CUR_EXE -Destination $bak -Force
  Copy-Item -LiteralPath $env:RETEHIC_PKG_EXE -Destination $env:RETEHIC_CUR_EXE -Force
  if (Test-Path -LiteralPath $env:RETEHIC_CUR_EXE) {
    Remove-Item -LiteralPath $bak -Force
    Start-Process -FilePath $env:RETEHIC_CUR_EXE
  } elseif (Test-Path -LiteralPath $bak) {
    Move-Item -LiteralPath $bak -Destination $env:RETEHIC_CUR_EXE -Force
    Start-Process -FilePath $env:RETEHIC_CUR_EXE
  }
}
Start-Sleep -Seconds 2
Remove-Item -LiteralPath $env:RETEHIC_STAGE_DIR -Recurse -Force
"#;

        let script_path = stage_dir.join("apply-update.ps1");
        fs::write(&script_path, ps_script)
            .map_err(|e| format!("Cannot write update helper script: {e}"))?;

        let mut cmd = Command::new("powershell.exe");
        cmd.args([
            "-NoProfile",
            "-NonInteractive",
            "-ExecutionPolicy",
            "Bypass",
            "-WindowStyle",
            "Hidden",
            "-File",
        ])
        .arg(&script_path)
        .env("RETEHIC_PID", pid.to_string())
        .env("RETEHIC_CUR_EXE", &current_exe)
        .env("RETEHIC_PKG_EXE", &pkg_path)
        .env("RETEHIC_STAGE_DIR", &stage_dir)
        .env(
            "RETEHIC_MODE",
            if is_installed { "installer" } else { "portable" },
        );

        #[cfg(windows)]
        cmd.creation_flags(CREATE_NO_WINDOW);

        cmd.spawn()
            .map_err(|e| format!("Failed to launch update helper: {e}"))?;

        let app_for_exit = app_for_progress.clone();
        std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(120));
            app_for_exit.exit(0);
        });

        Ok(())
    })
    .await
    .map_err(|e| e.to_string())
    .and_then(|r| r)
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .invoke_handler(tauri::generate_handler![
            read_text_file,
            write_text_file,
            consume_pending_update_session,
            check_for_updates,
            install_update
        ])
        .run(tauri::generate_context!())
        .expect("error while running retehic");
}
