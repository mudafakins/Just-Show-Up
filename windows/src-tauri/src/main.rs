// Just Show Up! for Windows: a tray icon with a small panel, plus a see-through
// window for drawings over a shared screen. All calling logic lives in the web code
// (src/*.ts); this file only manages windows and the tray.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::sync::Mutex;
use std::time::{Duration, Instant};
use tauri::menu::{Menu, MenuItem};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{
    AppHandle, Emitter, LogicalSize, Manager, PhysicalPosition, PhysicalSize, WebviewUrl,
    WebviewWindow, WebviewWindowBuilder, WindowEvent,
};

const PANEL_WIDTH: f64 = 320.0;

/// Every webview on Windows shares one WebView2 environment, so they must all use the
/// same browser arguments. These let ringtones and teammates' voices play without a
/// click first, and keep audio and timers running while the panel is hidden.
#[cfg(windows)]
const BROWSER_ARGS: &str = "--disable-features=msWebOOUI,msPdfOOUI,msSmartScreenProtection \
    --autoplay-policy=no-user-gesture-required \
    --disable-background-timer-throttling --disable-renderer-backgrounding \
    --disable-backgrounding-occluded-windows";

#[derive(Default)]
struct AppState {
    /// A file picker is open, so losing focus must not hide the panel.
    picking: Mutex<bool>,
    /// The main window is showing a teammate's screen rather than the panel.
    viewer: Mutex<bool>,
    /// When the panel last hid because it lost focus (clicking the tray icon does that
    /// first, and the click must not then reopen it).
    hidden_at: Mutex<Option<Instant>>,
    /// The tray icon's last known position, in physical pixels: x, y, width, height.
    tray: Mutex<Option<(f64, f64, f64, f64)>>,
    panel_height: Mutex<f64>,
    /// Window style (chosen in Settings): a normal window on the taskbar instead of
    /// the small panel by the tray icon.
    window_style: Mutex<bool>,
}

fn builder<'a>(app: &'a AppHandle, label: &'a str, page: &str) -> WebviewWindowBuilder<'a, tauri::Wry, AppHandle> {
    let b = WebviewWindowBuilder::new(app, label, WebviewUrl::App(page.into()));
    #[cfg(windows)]
    let b = b.additional_browser_args(BROWSER_ARGS);
    b
}

fn main_window(app: &AppHandle) -> Option<WebviewWindow> {
    app.get_webview_window("main")
}

/// Puts the panel next to the tray icon: above it when the taskbar is at the bottom
/// (Windows), below it when the menu bar is at the top (macOS, for testing).
fn place_panel(app: &AppHandle, window: &WebviewWindow) {
    let state = app.state::<AppState>();
    let scale = window.scale_factor().unwrap_or(1.0);
    let height = *state.panel_height.lock().unwrap();
    let (w, h) = (PANEL_WIDTH * scale, height.max(200.0) * scale);
    let _ = window.set_size(LogicalSize::new(PANEL_WIDTH, height.max(200.0)));

    let tray = *state.tray.lock().unwrap();
    let monitor = window.primary_monitor().ok().flatten();
    let (x, y) = match (tray, &monitor) {
        (Some((tx, ty, tw, th)), Some(m)) => {
            let screen = m.size();
            let mut x = tx + tw / 2.0 - w / 2.0;
            x = x.clamp(8.0, screen.width as f64 - w - 8.0);
            let y = if ty > screen.height as f64 / 2.0 { ty - h - 8.0 } else { ty + th + 8.0 };
            (x, y)
        }
        (_, Some(m)) => {
            // No tray position yet: bottom-right, above the taskbar.
            let area = m.work_area();
            (
                area.position.x as f64 + area.size.width as f64 - w - 12.0,
                area.position.y as f64 + area.size.height as f64 - h - 12.0,
            )
        }
        _ => (100.0, 100.0),
    };
    let _ = window.set_position(PhysicalPosition::new(x.round() as i32, y.round() as i32));
}

fn is_window_style(app: &AppHandle) -> bool {
    *app.state::<AppState>().window_style.lock().unwrap()
}

/// Where the window was last left, in physical pixels (window style only).
fn position_file(app: &AppHandle) -> Option<std::path::PathBuf> {
    app.path().app_config_dir().ok().map(|d| d.join("window-position.txt"))
}

fn save_position(app: &AppHandle, x: i32, y: i32) {
    if let Some(path) = position_file(app) {
        let _ = std::fs::create_dir_all(path.parent().unwrap());
        let _ = std::fs::write(path, format!("{x} {y}"));
    }
}

/// Puts the window back where it was left, if that spot is still on a screen.
fn restore_position(app: &AppHandle, window: &WebviewWindow) {
    let saved = position_file(app)
        .and_then(|p| std::fs::read_to_string(p).ok())
        .and_then(|t| {
            let mut parts = t.split_whitespace().map(|n| n.parse::<i32>().ok());
            Some((parts.next()??, parts.next()??))
        });
    let on_screen = |x: i32, y: i32| {
        window.available_monitors().unwrap_or_default().iter().any(|m| {
            let (p, s) = (m.position(), m.size());
            x >= p.x - 50 && y >= p.y - 10 && x < p.x + s.width as i32 - 100 && y < p.y + s.height as i32 - 100
        })
    };
    match saved {
        Some((x, y)) if on_screen(x, y) => {
            let _ = window.set_position(PhysicalPosition::new(x, y));
        }
        _ => {
            let _ = window.center();
        }
    }
}

/// Dresses the main window as the small tray panel or as a normal window.
fn apply_panel_look(app: &AppHandle, window: &WebviewWindow) {
    let windowed = is_window_style(app);
    let _ = window.set_title("Just Show Up!");
    let _ = window.set_decorations(windowed);
    let _ = window.set_resizable(false);
    let _ = window.set_skip_taskbar(!windowed);
    let _ = window.set_always_on_top(!windowed);
    if windowed {
        let height = *app.state::<AppState>().panel_height.lock().unwrap();
        let _ = window.set_size(LogicalSize::new(PANEL_WIDTH, height.max(200.0)));
    }
}

fn show_panel_window(app: &AppHandle) {
    let Some(window) = main_window(app) else { return };
    if *app.state::<AppState>().viewer.lock().unwrap() || is_window_style(app) {
        let _ = window.show();
        let _ = window.set_focus();
        return;
    }
    place_panel(app, &window);
    let _ = window.show();
    let _ = window.set_focus();
    let _ = app.emit("panel-shown", ());
}

fn toggle_panel(app: &AppHandle) {
    let Some(window) = main_window(app) else { return };
    let state = app.state::<AppState>();
    if window.is_visible().unwrap_or(false) && !*state.viewer.lock().unwrap() {
        let _ = window.hide();
        return;
    }
    // This click is what just hid the panel (by taking focus away): leave it hidden.
    if let Some(at) = *state.hidden_at.lock().unwrap() {
        if at.elapsed() < Duration::from_millis(300) {
            return;
        }
    }
    show_panel_window(app);
}

#[tauri::command]
fn show_panel(app: AppHandle) {
    show_panel_window(&app);
}

#[tauri::command]
fn hide_panel(app: AppHandle) {
    if let Some(window) = main_window(&app) {
        let _ = window.hide();
    }
}

/// The panel tells us how tall its content is, so the window fits it exactly.
#[tauri::command]
fn set_panel_height(app: AppHandle, height: f64) {
    let state = app.state::<AppState>();
    *state.panel_height.lock().unwrap() = height.clamp(160.0, 900.0);
    if *state.viewer.lock().unwrap() {
        return;
    }
    if let Some(window) = main_window(&app) {
        if is_window_style(&app) {
            // A normal window keeps its place and only changes height.
            let _ = window.set_size(LogicalSize::new(PANEL_WIDTH, height.clamp(160.0, 900.0)));
        } else if window.is_visible().unwrap_or(false) {
            place_panel(&app, &window);
        }
    }
}

/// Switches between the tray panel and a normal window (Settings → App Style).
#[tauri::command]
fn set_app_style(app: AppHandle, window_style: bool, show: bool) {
    let state = app.state::<AppState>();
    let changed = *state.window_style.lock().unwrap() != window_style;
    *state.window_style.lock().unwrap() = window_style;
    if *state.viewer.lock().unwrap() {
        return; // applied when the screen viewer closes
    }
    let Some(window) = main_window(&app) else { return };
    apply_panel_look(&app, &window);
    if window_style && (changed || show) {
        restore_position(&app, &window);
    }
    if show {
        show_panel_window(&app);
    } else if changed && !window_style {
        let _ = window.hide();
    }
}

/// Someone is calling me: bring the panel up, and in window style also flash the
/// taskbar button until I come to the app.
#[tauri::command]
fn alert_ring(app: AppHandle) {
    show_panel_window(&app);
    if is_window_style(&app) {
        if let Some(window) = main_window(&app) {
            let _ = window.request_user_attention(Some(tauri::UserAttentionType::Critical));
        }
    }
}

/// Turns the main window into a normal, resizable window showing a teammate's screen.
#[tauri::command]
fn enter_viewer(app: AppHandle, title: String) {
    let Some(window) = main_window(&app) else { return };
    *app.state::<AppState>().viewer.lock().unwrap() = true;
    let _ = window.set_title(&title);
    let _ = window.set_decorations(true);
    let _ = window.set_resizable(true);
    let _ = window.set_skip_taskbar(false);
    let _ = window.set_always_on_top(false);
    let _ = window.set_size(LogicalSize::new(1100.0, 700.0));
    let _ = window.center();
    let _ = window.show();
    let _ = window.set_focus();
}

/// Back to the small panel by the tray icon (hidden until the icon is clicked).
#[tauri::command]
fn enter_panel(app: AppHandle, show: bool) {
    let Some(window) = main_window(&app) else { return };
    *app.state::<AppState>().viewer.lock().unwrap() = false;
    apply_panel_look(&app, &window);
    if is_window_style(&app) {
        // Back to my normal window, where I left it.
        restore_position(&app, &window);
        show_panel_window(&app);
    } else if show {
        show_panel_window(&app);
    } else {
        let _ = window.hide();
    }
}

/// Opens the see-through drawing layer over the monitor whose shape matches what I'm sharing.
///
/// This must be `async`. A plain command runs on the main thread, inside WebView2's
/// message callback, and on Windows creating a webview there never finishes (see the
/// "Known issues" on `WebviewWindowBuilder::build`): the overlay stayed an empty,
/// invisible window, so teammates' cursors and drawings never showed while sharing.
/// macOS doesn't have this problem, which is why the Mac app was fine.
#[tauri::command]
async fn open_overlay(app: AppHandle, aspect: f64) -> Result<(), String> {
    // Off the main thread, destroying is queued, so wait until the old one is gone
    // before reusing its label.
    close_overlay(app.clone());
    for _ in 0..50 {
        if app.get_webview_window("overlay").is_none() {
            break;
        }
        std::thread::sleep(Duration::from_millis(20));
    }
    let main = main_window(&app).ok_or("no main window")?;
    let monitors = main.available_monitors().map_err(|e| e.to_string())?;
    let primary = main.primary_monitor().ok().flatten();
    let ratio = |m: &tauri::Monitor| m.size().width as f64 / m.size().height.max(1) as f64;
    let is_primary = |m: &tauri::Monitor| primary.as_ref().is_some_and(|p| p.position() == m.position());
    let mut best = primary.clone();
    if monitors.len() > 1 && aspect > 0.0 {
        // Closest shape wins; when screens are the same shape (a laptop and a 16:9
        // monitor at the same ratio), prefer the main display.
        best = monitors
            .into_iter()
            .min_by(|a, b| {
                let da = (ratio(a) - aspect).abs();
                let db = (ratio(b) - aspect).abs();
                if (da - db).abs() < 0.01 {
                    is_primary(b).cmp(&is_primary(a))
                } else {
                    da.total_cmp(&db)
                }
            })
            .or(primary);
    }
    let monitor = best.ok_or("no monitor")?;

    let overlay = builder(&app, "overlay", "overlay.html")
        .title("Just Show Up! drawings")
        .decorations(false)
        .transparent(true)
        .shadow(false)
        .always_on_top(true)
        .skip_taskbar(true)
        .resizable(false)
        .focused(false)
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?;
    let _ = overlay.set_position(*monitor.position());
    let _ = overlay.set_size(PhysicalSize::new(monitor.size().width, monitor.size().height));
    set_click_through(&overlay, true, true);
    Ok(())
}

/// Lets clicks pass through the overlay (or not, in draw mode), then optionally shows it.
///
/// On Windows, click-through makes the window "layered", and Windows doesn't draw a
/// layered window until it has been given its opacity, which tao never does. So give
/// it full opacity; the page's own transparency still shows the screen underneath.
///
/// The steps must happen in this order. From any thread but the main one, tao only
/// queues the style change, so the opacity call would land first, on a window that
/// isn't layered yet, and be ignored. So do all of it on the main thread, where each
/// call takes effect straight away.
fn set_click_through(overlay: &WebviewWindow, on: bool, show: bool) {
    let window = overlay.clone();
    let _ = overlay.run_on_main_thread(move || {
        let _ = window.set_ignore_cursor_events(on);
        #[cfg(windows)]
        if on {
            if let Ok(hwnd) = window.hwnd() {
                use windows_sys::Win32::UI::WindowsAndMessaging::{SetLayeredWindowAttributes, LWA_ALPHA};
                unsafe {
                    SetLayeredWindowAttributes(hwnd.0 as _, 0, 255, LWA_ALPHA);
                }
            }
        }
        if show {
            let _ = window.show();
        }
    });
}

#[tauri::command]
fn close_overlay(app: AppHandle) {
    if let Some(overlay) = app.get_webview_window("overlay") {
        let _ = overlay.destroy();
    }
}

/// Draw mode: the overlay takes the mouse so I can draw on my own screen.
#[tauri::command]
fn set_overlay_interactive(app: AppHandle, on: bool) {
    if let Some(overlay) = app.get_webview_window("overlay") {
        set_click_through(&overlay, !on, false);
        if on {
            let _ = overlay.set_focus();
        }
    }
}

/// Opens the Games window (coin flip, ping pong, tennis), or brings it back.
/// `focus` is false when a teammate's coin flip opens it: show it, don't steal focus.
/// Async for the same reason as `open_overlay`: creating a webview on the main thread
/// never finishes on Windows.
/// The office needs a bigger window than the other games: resizes it, no larger than
/// the screen, keeping the top middle where it is.
#[tauri::command]
async fn fit_games(app: AppHandle, office: bool, island: bool) -> Result<(), String> {
    let Some(window) = app.get_webview_window("games") else {
        return Ok(());
    };
    if window.is_maximized().unwrap_or(false) {
        return Ok(());
    }
    let error = |e: tauri::Error| e.to_string();
    let scale = window.scale_factor().map_err(error)?;
    let (mut width, mut height) = if island { (960.0, 780.0) } else if office { (900.0, 700.0) } else { (580.0, 600.0) };
    let old = window.outer_size().map_err(error)?.to_logical::<f64>(scale);
    let at = window.outer_position().map_err(error)?.to_logical::<f64>(scale);
    let (mut x, mut y) = (at.x + (old.width - width) / 2.0, at.y);
    if let Some(monitor) = window.current_monitor().map_err(error)? {
        let size = monitor.size().to_logical::<f64>(scale);
        let origin = monitor.position().to_logical::<f64>(scale);
        // Leave room for the taskbar and the title bar.
        width = f64::min(width, size.width - 40.0);
        height = f64::min(height, size.height - 110.0);
        x = x.min(origin.x + size.width - width - 20.0).max(origin.x + 20.0);
        y = y.min(origin.y + size.height - height - 90.0).max(origin.y + 10.0);
    }
    window.set_size(tauri::LogicalSize::new(width, height)).map_err(error)?;
    window.set_position(tauri::LogicalPosition::new(x, y)).map_err(error)
}

#[tauri::command]
async fn open_games(app: AppHandle, focus: bool) -> Result<(), String> {
    if let Some(window) = app.get_webview_window("games") {
        let _ = window.show();
        if focus {
            let _ = window.unminimize();
            let _ = window.set_focus();
        }
        return Ok(());
    }
    builder(&app, "games", "games.html")
        .title("Games")
        .inner_size(580.0, 600.0)
        .min_inner_size(520.0, 560.0)
        .theme(Some(tauri::Theme::Dark))
        .focused(focus)
        .center()
        .build()
        .map_err(|e| e.to_string())?;
    Ok(())
}

/// Keeps the panel open while a file picker (e.g. for a profile photo) is showing.
#[tauri::command]
fn set_picking(app: AppHandle, on: bool) {
    *app.state::<AppState>().picking.lock().unwrap() = on;
}

#[tauri::command]
fn quit(app: AppHandle) {
    app.exit(0);
}

fn main() {
    tauri::Builder::default()
        .plugin(tauri_plugin_updater::Builder::new().build())
        .plugin(tauri_plugin_process::init())
        .manage(AppState {
            panel_height: Mutex::new(420.0),
            ..Default::default()
        })
        .invoke_handler(tauri::generate_handler![
            show_panel,
            hide_panel,
            set_panel_height,
            set_app_style,
            alert_ring,
            enter_viewer,
            enter_panel,
            open_overlay,
            close_overlay,
            set_overlay_interactive,
            set_picking,
            open_games,
            fit_games,
            quit
        ])
        .setup(|app| {
            let handle = app.handle().clone();

            #[cfg(target_os = "macos")]
            app.set_activation_policy(tauri::ActivationPolicy::Accessory);

            builder(&handle, "main", "index.html")
                .title("Just Show Up!")
                .inner_size(PANEL_WIDTH, 420.0)
                .decorations(false)
                .resizable(false)
                .skip_taskbar(true)
                .always_on_top(true)
                .visible(false)
                .theme(Some(tauri::Theme::Dark))
                .build()?;

            let quit_item = MenuItem::with_id(app, "quit", "Quit Just Show Up!", true, None::<&str>)?;
            let menu = Menu::with_items(app, &[&quit_item])?;
            let mut tray = TrayIconBuilder::with_id("tray")
                .tooltip("Just Show Up!")
                .menu(&menu)
                .show_menu_on_left_click(false)
                .on_menu_event(|app, event| {
                    if event.id() == "quit" {
                        app.exit(0);
                    }
                })
                .on_tray_icon_event(|tray, event| {
                    if let TrayIconEvent::Click {
                        button: MouseButton::Left,
                        button_state: MouseButtonState::Up,
                        rect,
                        ..
                    } = event
                    {
                        let app = tray.app_handle();
                        let scale = main_window(app).and_then(|w| w.scale_factor().ok()).unwrap_or(1.0);
                        let p = rect.position.to_physical::<f64>(scale);
                        let s = rect.size.to_physical::<f64>(scale);
                        *app.state::<AppState>().tray.lock().unwrap() = Some((p.x, p.y, s.width, s.height));
                        toggle_panel(app);
                    }
                });
            if let Some(icon) = app.default_window_icon() {
                tray = tray.icon(icon.clone());
            }
            tray.build(app)?;
            Ok(())
        })
        .on_window_event(|window, event| {
            // Closing the Games window hides it, so a game in progress keeps its place.
            if window.label() == "games" {
                if let WindowEvent::CloseRequested { api, .. } = event {
                    api.prevent_close();
                    let _ = window.hide();
                }
                return;
            }
            if window.label() != "main" {
                return;
            }
            let app = window.app_handle();
            let state = app.state::<AppState>();
            match event {
                // Like a menu: the panel goes away when you click elsewhere.
                WindowEvent::Focused(false) => {
                    if !*state.viewer.lock().unwrap()
                        && !*state.picking.lock().unwrap()
                        && !*state.window_style.lock().unwrap()
                    {
                        *state.hidden_at.lock().unwrap() = Some(Instant::now());
                        let _ = window.hide();
                    }
                }
                // Closing the screen viewer returns to the panel instead of quitting;
                // closing the normal window hides it (calls still ring; the tray icon
                // brings it back).
                WindowEvent::CloseRequested { api, .. } => {
                    api.prevent_close();
                    if *state.viewer.lock().unwrap() {
                        let _ = app.emit("viewer-closed", ());
                    } else {
                        let _ = window.hide();
                    }
                }
                WindowEvent::Moved(position) => {
                    if *state.window_style.lock().unwrap()
                        && !*state.viewer.lock().unwrap()
                        && window.is_visible().unwrap_or(false)
                    {
                        save_position(app, position.x, position.y);
                    }
                }
                _ => {}
            }
        })
        .run(tauri::generate_context!())
        .expect("error while running Just Show Up!");
}
